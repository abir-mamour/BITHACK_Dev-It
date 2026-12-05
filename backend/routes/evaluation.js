const express = require('express');
const { createHmac, timingSafeEqual } = require('node:crypto');
const { createClient } = require('@supabase/supabase-js');
const authenticate = require('../auth');
const copyReviewPages = require('../review-pdf');

const router = express.Router();

const UUID_PATTERN =
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function isUUID(value) {
    return typeof value === 'string' &&
        UUID_PATTERN.test(value);
}

function handleError(res, error) {
    console.error('Evaluation:', error.message);

    if (
        error.code === '42501' ||
        error.message === 'Accès non autorisé.'
    ) {
        return res.status(403).json({
            message: 'Accès non autorisé.'
        });
    }

    if (error.code === 'P0001') {
        return res.status(400).json({
            message: error.message
        });
    }

    if (error.code === '23505') {
        return res.status(409).json({
            message: 'Cette opération a déjà été effectuée.'
        });
    }

    if (['22P02', '23514', '23502'].includes(error.code)) {
        return res.status(400).json({
            message: 'Données invalides.'
        });
    }

    return res.status(500).json({
        message: 'Erreur serveur.'
    });
}

function asyncRoute(handler) {
    return async (req, res) => {
        try {
            await handler(req, res);
        } catch (error) {
            handleError(res, error);
        }
    };
}

async function callRPC(req, name, params = {}) {
    const { data, error } = await req.supabase.rpc(
        name,
        params
    );

    if (error) throw error;

    return data;
}

function reviewDocumentClient() {
    const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
    if (!key) return null;
    return createClient(process.env.SUPABASE_URL, key, {
        auth: { persistSession: false, autoRefreshToken: false }
    });
}

function documentSignature(assignmentId, reviewerId, expires) {
    return createHmac('sha256', process.env.SUPABASE_SERVICE_ROLE_KEY)
        .update(`review-pdf:${assignmentId}:${reviewerId}:${expires}`).digest('hex');
}

router.get('/documents/:assignmentId', asyncRoute(async (req, res) => {
    const { assignmentId } = req.params;
    const { reviewer, expires, signature } = req.query;
    const client = reviewDocumentClient();
    if (!client) return res.status(503).json({ message: 'Service PDF indisponible.' });
    if (!isUUID(assignmentId) || !isUUID(reviewer) || typeof expires !== 'string' ||
        !/^\d{10}$/.test(expires) || Number(expires) <= Math.floor(Date.now() / 1000) ||
        typeof signature !== 'string' || !/^[\da-f]{64}$/.test(signature) ||
        !timingSafeEqual(Buffer.from(signature), Buffer.from(documentSignature(assignmentId, reviewer, expires)))) {
        return res.status(403).json({ message: 'Lien de téléchargement invalide ou expiré.' });
    }

    const { data: path, error } = await client.rpc('reviewer_document_path', {
        p_assignment_id: assignmentId, p_reviewer_id: reviewer
    });
    if (error) throw error;
    if (!path) return res.status(404).json({ message: 'Document indisponible.' });
    const { data, error: storageError } = await client.storage.from('submissions').download(path);
    if (storageError) throw storageError;
    const pdf = await copyReviewPages(await data.arrayBuffer());
    res.set('Cache-Control', 'private, no-store');
    res.set('Referrer-Policy', 'no-referrer');
    return res.attachment('communication.pdf').type('application/pdf').send(Buffer.from(pdf));
}));

router.use(authenticate);

router.get('/assignments/:id/document-link', asyncRoute(async (req, res) => {
    if (!isUUID(req.params.id)) return res.status(400).json({ message: 'Identifiant invalide.' });
    const client = reviewDocumentClient();
    if (!client) return res.status(503).json({ message: 'Service PDF indisponible.' });
    const { data, error } = await client.rpc('reviewer_document_path', {
        p_assignment_id: req.params.id, p_reviewer_id: req.user.id
    });
    if (error) throw error;
    if (!data) return res.status(404).json({ message: 'Document indisponible.' });

    const expires = String(Math.floor(Date.now() / 1000) + 120);
    const query = new URLSearchParams({
        reviewer: req.user.id,
        expires,
        signature: documentSignature(req.params.id, req.user.id, expires)
    });
    res.set('Cache-Control', 'private, no-store');
    return res.json({ url: `/api/evaluation/documents/${req.params.id}?${query}` });
}));

// Committee invitations
router.get('/invitations', asyncRoute(async (req, res) => {
    const data = await callRPC(
        req,
        'my_committee_invitations'
    );

    res.json(data || []);
}));

router.patch('/invitations/:id', asyncRoute(async (req, res) => {
    const { response } = req.body || {};

    if (
        !isUUID(req.params.id) ||
        !['accepted', 'rejected'].includes(response)
    ) {
        return res.status(400).json({
            message: 'Réponse invalide.'
        });
    }

    await callRPC(req, 'respond_committee_invitation', {
        p_member_id: req.params.id,
        p_response: response
    });

    res.json({
        message: 'Réponse enregistrée.'
    });
}));

// Reviewer dashboard
router.get('/assignments', asyncRoute(async (req, res) => {
    const data = await callRPC(
        req,
        'my_review_assignments'
    );

    res.json(data || []);
}));

// Accept or decline an assignment
router.patch('/assignments/:id', asyncRoute(async (req, res) => {
    const { response } = req.body || {};

    if (
        !isUUID(req.params.id) ||
        !['accepted', 'declined'].includes(response)
    ) {
        return res.status(400).json({
            message: 'Réponse invalide.'
        });
    }

    await callRPC(req, 'respond_review_assignment', {
        p_assignment_id: req.params.id,
        p_response: response
    });

    res.json({
        message: 'Attribution mise à jour.'
    });
}));

// Anonymous paper and evaluation criteria
router.get('/assignments/:id', asyncRoute(async (req, res) => {
    if (!isUUID(req.params.id)) {
        return res.status(400).json({
            message: 'Identifiant invalide.'
        });
    }

    const data = await callRPC(req, 'get_review_details', {
        p_assignment_id: req.params.id
    });

    res.json(data);
}));

// Submit an evaluation
router.post('/assignments/:id/review', asyncRoute(async (req, res) => {
    const {
        criteria_scores,
        recommendation,
        comments_to_author = '',
        confidential_comments = ''
    } = req.body || {};

    if (
        !isUUID(req.params.id) ||
        !criteria_scores ||
        typeof criteria_scores !== 'object' ||
        Array.isArray(criteria_scores) ||
        Object.keys(criteria_scores).length === 0 ||
        !['accept', 'reject', 'revision'].includes(recommendation) ||
        typeof comments_to_author !== 'string' ||
        typeof confidential_comments !== 'string' ||
        comments_to_author.length > 3000 ||
        confidential_comments.length > 2000
    ) {
        return res.status(400).json({
            message: 'Évaluation invalide.'
        });
    }

    const validScores = Object.entries(criteria_scores).every(
        ([id, score]) =>
            isUUID(id) &&
            typeof score === 'number' &&
            Number.isFinite(score) &&
            score >= 0
    );

    if (!validScores) {
        return res.status(400).json({
            message: 'Notes invalides.'
        });
    }

    const totalScore = await callRPC(req, 'submit_review', {
        p_assignment_id: req.params.id,
        p_scores: criteria_scores,
        p_recommendation: recommendation,
        p_author_comment: comments_to_author.trim(),
        p_confidential_comment: confidential_comments.trim()
    });

    res.status(201).json({
        message: 'Évaluation enregistrée.',
        total_score: totalScore
    });
}));

// President dashboard
router.get('/president/submissions', asyncRoute(async (req, res) => {
    const data = await callRPC(
        req,
        'president_submissions'
    );

    res.json(data || []);
}));

// Assign eligible reviewers
router.post(
    '/president/submissions/:id/assign',
    asyncRoute(async (req, res) => {
        if (!isUUID(req.params.id)) {
            return res.status(400).json({
                message: 'Identifiant invalide.'
            });
        }

        const count = await callRPC(req, 'assign_reviewers', {
            p_submission_id: req.params.id
        });

        res.json({
            message: count > 0
                ? 'Évaluateurs attribués.'
                : 'Aucune nouvelle attribution.',
            assigned_count: count
        });
    })
);

// Final scientific decision
router.post('/president/submissions/:id/remind', asyncRoute(async (req, res) => {
    if (!isUUID(req.params.id)) return res.status(400).json({ message: 'Identifiant invalide.' });
    const count = await callRPC(req, 'remind_submission_reviewers', { p_submission_id: req.params.id });
    return res.json({ count });
}));

router.post(
    '/president/submissions/:id/decision',
    asyncRoute(async (req, res) => {
        const {
            decision,
            comment = '',
            accepted_format
        } = req.body || {};

        if (
            !isUUID(req.params.id) ||
            !['accept', 'reject', 'revision'].includes(decision) ||
            (accepted_format !== undefined &&
                (decision !== 'accept' || !['oral', 'poster'].includes(accepted_format))) ||
            typeof comment !== 'string' ||
            comment.length > 3000
        ) {
            return res.status(400).json({
                message: 'Décision invalide.'
            });
        }

        if (
            ['reject', 'revision'].includes(decision) &&
            !comment.trim()
        ) {
            return res.status(400).json({
                message: 'Un commentaire est obligatoire.'
            });
        }

        await callRPC(req, 'decide_submission', {
            p_submission_id: req.params.id,
            p_decision: decision,
            p_comment: comment.trim(),
            p_accepted_format: accepted_format ?? null
        });

        res.json({
            message: 'Décision enregistrée.'
        });
    })
);

module.exports = router;
