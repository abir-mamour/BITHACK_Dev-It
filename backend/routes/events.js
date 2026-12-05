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
        '22008',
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

function handleBudgetReviewError(res, error) {
    if (error.code === 'PGRST202') {
        return res.status(503).json({
            message: 'Appliquez la migration 43 (migration_r6_budget_review.sql) pour accéder aux budgets de validation.'
        });
    }
    return handleError(res, error);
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

router.get('/reference', async (req, res) => {
    const { data, error } = await req.supabase.rpc('get_event_reference');
    if (error) return handleError(res, error);
    return res.json(data);
});
router.put('/reference/minimum-days', authorize('rectorat'), async (req, res) => {
    const { scope, days } = req.body || {};
    if (!['local', 'national', 'international'].includes(scope) || !Number.isInteger(days)) {
        return res.status(400).json({ message: 'Portée ou délai invalide.' });
    }
    const { error } = await req.supabase.rpc('set_event_minimum_days', { p_scope: scope, p_days: days });
    if (error) return handleError(res, error);
    return res.sendStatus(204);
});

router.get('/dashboard', authorize(...organizerRoles), async (req, res) => {
    const { data, error } = await req.supabase.rpc('get_event_dashboard');
    if (error) return handleError(res, error);
    return res.json(data);
});

router.get('/rooms', authorize(...organizerRoles), async (req, res) => {
    const eventId = req.query.event_id;
    if (eventId !== undefined &&
        (typeof eventId !== 'string' || !/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(eventId))) {
        return res.status(400).json({ message: 'Manifestation invalide.' });
    }
    const { data, error } = await req.supabase.rpc('list_event_rooms', { p_event_id: eventId ?? null });
    if (error) return handleError(res, error);
    return res.json(data);
});

router.get('/suggestions', authorize(...organizerRoles), async (req, res) => {
    const { scope, format, capacity, duration, not_before, event_id } = req.query;
    const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;
    const participants = Number(capacity);
    const days = Number(duration);
    if (!['local', 'national', 'international'].includes(scope) ||
        !['in_person', 'hybrid', 'online'].includes(format) ||
        typeof duration !== 'string' || !/^\d+$/.test(duration) || days < 1 || days > 366 ||
        (format !== 'online' && (typeof capacity !== 'string' || !/^\d+$/.test(capacity) ||
            participants < 1 || participants > 2147483647)) ||
        (not_before !== undefined && (typeof not_before !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(not_before))) ||
        (event_id !== undefined && (typeof event_id !== 'string' || !uuid.test(event_id)))) {
        return res.status(400).json({ message: 'Critères de recherche de créneaux invalides.' });
    }

    const { data, error } = await req.supabase.rpc('suggest_event_slots', {
        p_scope: scope, p_format: format, p_capacity: format === 'online' ? null : participants,
        p_duration: days, p_not_before: not_before ?? null, p_event_id: event_id ?? null
    });
    if (error) return handleError(res, error);
    return res.json(data);
});

router.post('/budget-optimization', authorize('dean', 'rectorat'), async (req, res) => {
    const { event_id, budget_items } = req.body || {};
    const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;
    if (typeof event_id !== 'string' || !uuid.test(event_id)) {
        return res.status(400).json({ message: 'Dossier invalide.' });
    }

    if (budget_items !== undefined && (!Array.isArray(budget_items) || budget_items.length > 50)) {
        return res.status(400).json({ message: 'Postes budgétaires invalides.' });
    }
    const { data, error } = budget_items === undefined
        ? await req.supabase.rpc('review_event_budget', { p_event_id: event_id })
        : await req.supabase.rpc('review_event_budget_items', {
            p_event_id: event_id,
            p_budget_items: budget_items
        });
    if (error) return handleBudgetReviewError(res, error);
    return res.json(data);
});

router.get('/final-budgets', authorize(...organizerRoles), async (req, res) => {
    const { data, error } = await req.supabase.rpc('list_own_final_event_budgets');
    if (error) return handleBudgetReviewError(res, error);
    return res.json(data);
});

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
    const parameters = { p_event_id: req.params.id };
    const [dossier, warnings] = await Promise.all([
        req.supabase.rpc('get_event_dossier', parameters),
        req.supabase.rpc('event_calendar_warnings', parameters)
    ]);
    const error = warnings.error || dossier.error;
    if (error) return handleError(res, error);
    return res.json({ ...dossier.data, warnings: warnings.data });
});

module.exports = router;
