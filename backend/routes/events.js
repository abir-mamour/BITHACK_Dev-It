const express = require('express');
const supabase = require('../database');
const authenticate = require('../auth');
const { authorize } = require('../auth');

const router = express.Router();

function handleError(res, error) {
    console.error(error.message);

    if (error.code === 'P0001') {
        return res.status(400).json({
            message: error.message
        });
    }

    if (['22P02', '22007', '23502', '23514'].includes(error.code)) {
        return res.status(400).json({
            message: 'Données invalides ou incomplètes.'
        });
    }

    return res.status(500).json({
        message: 'Erreur serveur.'
    });
}

// Public events
router.get('/public', async (req, res) => {
    const { data, error } = await supabase
        .from('public_events')
        .select('*')
        .order('start_date');

    if (error) return handleError(res, error);

    res.json(data);
});

// Public event details
router.get('/public/:slug', async (req, res) => {
    const { data, error } = await supabase
        .from('public_events')
        .select('*')
        .eq('slug', req.params.slug)
        .maybeSingle();

    if (error) return handleError(res, error);

    if (!data) {
        return res.status(404).json({
            message: 'Manifestation introuvable.'
        });
    }

    res.json(data);
});

// All following routes require authentication
router.use(authenticate);

// Private dashboard
router.get('/', async (req, res) => {
    const { data, error } = await req.supabase
        .rpc('get_my_events');

    if (error) return handleError(res, error);

    res.json(data);
});

// Create draft
router.post(
    '/',
    authorize('organizer', 'lab_director'),
    async (req, res) => {
        const { data, error } = await req.supabase
            .rpc('save_event_draft', {
                p_data: req.body
            });

        if (error) return handleError(res, error);

        res.status(201).json({
            message: 'Brouillon enregistré.',
            id: data
        });
    }
);

// Edit draft
router.put(
    '/:id',
    authorize('organizer', 'lab_director'),
    async (req, res) => {
        const { data, error } = await req.supabase
            .rpc('save_event_draft', {
                p_data: req.body,
                p_event_id: req.params.id
            });

        if (error) return handleError(res, error);

        res.json({
            message: 'Manifestation modifiée.',
            id: data
        });
    }
);

// Submit for N2 validation
router.post(
    '/:id/submit',
    authorize('organizer', 'lab_director'),
    async (req, res) => {
        const { data, error } = await req.supabase
            .rpc('submit_event', {
                p_event_id: req.params.id
            });

        if (error) return handleError(res, error);

        res.json({
            message: 'Dossier transmis pour validation N2.',
            id: data,
            status: 'pending_N2'
        });
    }
);

// N2 / N3 decision
router.post(
    '/:id/validate',
    authorize('dean', 'rectorat'),
    async (req, res) => {
        const {
            decision,
            opinion,
            resources_allocated,
            budget_code
        } = req.body || {};

        const { data, error } = await req.supabase
            .rpc('validate_event', {
                p_event_id: req.params.id,
                p_decision: decision,
                p_opinion: opinion ?? null,
                p_resources: resources_allocated ?? null,
                p_budget_code: budget_code ?? null
            });

        if (error) return handleError(res, error);

        res.json({
            message: 'Décision enregistrée.',
            status: data
        });
    }
);

// Private event dossier
router.get('/:id', async (req, res) => {
    const { data, error } = await req.supabase
        .rpc('get_event_dossier', {
            p_event_id: req.params.id
        });

    if (error) return handleError(res, error);

    res.json(data);
});

module.exports = router;