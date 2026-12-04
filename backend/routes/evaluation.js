const express = require('express');
const authenticate = require('../auth');

const router = express.Router();

router.use(authenticate);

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
router.post(
    '/president/submissions/:id/decision',
    asyncRoute(async (req, res) => {
        const {
            decision,
            comment = ''
        } = req.body || {};

        if (
            !isUUID(req.params.id) ||
            !['accept', 'reject', 'revision'].includes(decision) ||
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
            p_comment: comment.trim()
        });

        res.json({
            message: 'Décision enregistrée.'
        });
    })
);

module.exports = router;