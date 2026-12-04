const express = require('express');
const supabase = require('../database');
const authenticate = require('../auth');
const { authorize } = require('../auth');

const router = express.Router();

const organizerRoles = [
    'organizer',
    'department',
    'lab_director',
    'dean',
    'rectorat'
];

const validatorRoles = [
    'department',
    'lab_director',
    'dean',
    'rectorat'
];

function handleError(res, error) {
    console.error(error.message);

    if (error.code === '42501') {
        return res.status(403).json({
            message: 'Accès non autorisé.'
        });
    }

    if (error.code === 'P0001') {
        return res.status(400).json({
            message: error.message
        });
    }

    if ([
        '22P02',
        '22007',
        '23502',
        '23503',
        '23514'
    ].includes(error.code)) {
        return res.status(400).json({
            message: 'Données invalides ou incomplètes.'
        });
    }

    return res.status(500).json({
        message: 'Erreur serveur.'
    });
}


// ========================================
// PUBLIC EVENTS
// ========================================

router.get('/public', async (req, res) => {
    const { data, error } = await supabase
        .from('public_events')
        .select('*')
        .order('start_date');

    if (error) return handleError(res, error);

    res.json(data);
});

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


// ========================================
// AUTHENTICATED ROUTES
// ========================================

router.use(authenticate);


// Retrieve authorized events.

router.get('/', async (req, res) => {
    const { data, error } = await req.supabase
        .rpc('get_my_events');

    if (error) return handleError(res, error);

    res.json(data);
});


// Create an event draft.

router.post(
    '/',
    authorize(...organizerRoles),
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


// Edit an event draft.

router.put(
    '/:id',
    authorize(...organizerRoles),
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


// Submit an event for validation.

router.post(
    '/:id/submit',
    authorize(...organizerRoles),
    async (req, res) => {
        const { data, error } = await req.supabase
            .rpc('submit_event', {
                p_event_id: req.params.id
            });

        if (error) return handleError(res, error);

        const {
            data: dossier,
            error: dossierError
        } = await req.supabase.rpc(
            'get_event_dossier',
            {
                p_event_id: req.params.id
            }
        );

        if (dossierError) {
            console.error(dossierError.message);
        }

        const status = dossier?.event?.status ?? null;

        const level = status?.startsWith('pending_')
            ? status.replace('pending_', '')
            : null;

        res.json({
            message: level
                ? `Dossier transmis pour validation ${level}.`
                : 'Dossier transmis pour validation.',
            id: data,
            status
        });
    }
);


// Approve or reject an event.

router.post(
    '/:id/validate',
    authorize(...validatorRoles),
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
            message: data === 'published'
                ? 'Manifestation publiée avec succès.'
                : 'Décision enregistrée.',
            status: data
        });
    }
);


// Retrieve an event dossier.

router.get('/:id', async (req, res) => {
    const { data, error } = await req.supabase
        .rpc('get_event_dossier', {
            p_event_id: req.params.id
        });

    if (error) return handleError(res, error);

    res.json(data);
});

module.exports = router;