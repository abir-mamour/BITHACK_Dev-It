const express = require('express');

const { authenticate } = require('../auth');
const { createUserClient } = require('../database');

const router = express.Router();


// =====================================================
// HELPERS
// =====================================================

function isUUID(value) {

    return typeof value === 'string' &&
        /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
            .test(value);

}


function invalid(res, message) {

    return res.status(400).json({ message });

}


function handleError(res, error) {

    console.error('Participation error:', error);

    if (error.code === '42501') {

        return res.status(403).json({
            message: error.message
        });

    }

    if (error.code === '23505') {

        return res.status(409).json({
            message: 'Cet enregistrement existe déjà.'
        });

    }

    if ([
        'P0001',
        '22P02',
        '22003',
        '23502',
        '23503',
        '23514'
    ].includes(error.code)) {

        return res.status(400).json({
            message: error.message
        });

    }

    return res.status(500).json({
        message: 'Une erreur interne est survenue.'
    });

}


function endpoint(handler) {

    return async (req, res) => {

        try {

            await handler(req, res);

        } catch (error) {

            return handleError(res, error);

        }

    };

}


async function rpc(
    res,
    client,
    name,
    parameters = {},
    status = 200
) {

    const { data, error } = await client.rpc(
        name,
        parameters
    );

    if (error) {
        return handleError(res, error);
    }

    return res.status(status).json(data);

}


// =====================================================
// 1. PUBLIC REGISTRATION CATEGORIES
// =====================================================

router.get(
    '/events/:eventId/categories',
    endpoint(async (req, res) => {

        const { eventId } = req.params;

        if (!isUUID(eventId)) {

            return invalid(
                res,
                'Identifiant de manifestation invalide.'
            );

        }

        return rpc(
            res,
            createUserClient(),
            'get_registration_categories',
            {
                p_event_id: eventId
            }
        );

    })
);


// =====================================================
// 2. CREATE REGISTRATION
// =====================================================

router.post(
    '/registrations',
    authenticate,
    endpoint(async (req, res) => {

        const {
            event_id,
            category_id,
            consent
        } = req.body || {};

        if (!isUUID(event_id) || !isUUID(category_id)) {

            return invalid(
                res,
                'Manifestation ou catégorie invalide.'
            );

        }

        if (consent !== true) {

            return invalid(
                res,
                'Le consentement est obligatoire.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'create_registration',
            {
                p_event_id: event_id,
                p_category_id: category_id,
                p_consent: consent
            },
            201
        );

    })
);


// =====================================================
// 3. MY REGISTRATIONS
// =====================================================

router.get(
    '/registrations/mine',
    authenticate,
    endpoint(async (req, res) => {

        return rpc(
            res,
            req.supabase,
            'my_registrations'
        );

    })
);


// =====================================================
// 4. REGISTRATION DETAILS
// =====================================================

router.get(
    '/registrations/:id',
    authenticate,
    endpoint(async (req, res) => {

        const { id } = req.params;

        if (!isUUID(id)) {

            return invalid(
                res,
                'Identifiant d’inscription invalide.'
            );

        }

        const { data, error } =
            await req.supabase.rpc('my_registrations');

        if (error) {

            return handleError(res, error);

        }

        const registration = (data || []).find(
            item => item.id === id.toLowerCase()
        );

        if (!registration) {

            return res.status(404).json({
                message: 'Inscription introuvable.'
            });

        }

        return res.json(registration);

    })
);


// =====================================================
// 5. SIMULATED CIB PAYMENT
// =====================================================

router.post(
    '/registrations/:id/payment',
    authenticate,
    endpoint(async (req, res) => {

        const { id } = req.params;
        const { success } = req.body || {};

        if (!isUUID(id)) {

            return invalid(
                res,
                'Identifiant d’inscription invalide.'
            );

        }

        if (typeof success !== 'boolean') {

            return invalid(
                res,
                'Résultat de simulation invalide.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'simulate_cib_payment',
            {
                p_registration_id: id,
                p_success: success
            }
        );

    })
);


// =====================================================
// 6. ORGANIZER - GET EVENT TARIFFS
// =====================================================

router.get(
    '/events/:eventId/tariffs',
    authenticate,
    endpoint(async (req, res) => {

        const { eventId } = req.params;

        if (!isUUID(eventId)) {

            return invalid(
                res,
                'Manifestation invalide.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'get_event_tariffs',
            {
                p_event_id: eventId
            }
        );

    })
);


// =====================================================
// 7. ORGANIZER - SAVE TARIFF
// =====================================================

router.put(
    '/events/:eventId/tariffs',
    authenticate,
    endpoint(async (req, res) => {

        const { eventId } = req.params;

        const {
            category,
            participation_mode,
            price,
            reason
        } = req.body || {};

        if (!isUUID(eventId)) {

            return invalid(
                res,
                'Manifestation invalide.'
            );

        }

        if (![
            'presenter',
            'listener',
            'student',
            'invited',
            'volunteer'
        ].includes(category)) {

            return invalid(
                res,
                'Catégorie invalide.'
            );

        }

        if (![
            'in_person',
            'online'
        ].includes(participation_mode)) {

            return invalid(
                res,
                'Mode de participation invalide.'
            );

        }

        if (
            typeof price !== 'number' ||
            !Number.isFinite(price) ||
            price < 0 ||
            price > 1000000
        ) {

            return invalid(
                res,
                'Tarif invalide.'
            );

        }

        if (
            typeof reason !== 'string' ||
            !reason.trim() ||
            reason.length > 1000
        ) {

            return invalid(
                res,
                'Motif de modification invalide.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'save_registration_tariff',
            {
                p_event_id: eventId,
                p_category: category,
                p_mode: participation_mode,
                p_price: price,
                p_reason: reason.trim()
            }
        );

    })
);


// =====================================================
// 8. ORGANIZER - ASSIGN ATS STAFF
// =====================================================

router.post(
    '/events/:eventId/attendance-staff',
    authenticate,
    endpoint(async (req, res) => {

        const { eventId } = req.params;
        const { email } = req.body || {};

        if (!isUUID(eventId)) {

            return invalid(
                res,
                'Manifestation invalide.'
            );

        }

        if (
            typeof email !== 'string' ||
            email.length > 254 ||
            !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())
        ) {

            return invalid(
                res,
                'Adresse email invalide.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'assign_attendance_staff',
            {
                p_event_id: eventId,
                p_email: email.trim().toLowerCase()
            }
        );

    })
);


// =====================================================
// 9. MY ATTENDANCE EVENTS
// =====================================================

router.get(
    '/attendance/events',
    authenticate,
    endpoint(async (req, res) => {

        return rpc(
            res,
            req.supabase,
            'my_attendance_events'
        );

    })
);


// =====================================================
// 10. EVENT PARTICIPANTS
// =====================================================

router.get(
    '/events/:eventId/participants',
    authenticate,
    endpoint(async (req, res) => {

        const { eventId } = req.params;

        if (!isUUID(eventId)) {

            return invalid(
                res,
                'Manifestation invalide.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'get_attendance_participants',
            {
                p_event_id: eventId
            }
        );

    })
);


// =====================================================
// 11. PERSONAL PARTICIPANT BADGE
// =====================================================

router.get(
    '/registrations/:id/badge',
    authenticate,
    endpoint(async (req, res) => {

        const { id } = req.params;

        if (!isUUID(id)) {

            return invalid(
                res,
                'Inscription invalide.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'get_registration_badge',
            {
                p_registration_id: id
            }
        );

    })
);


// =====================================================
// 12. IN-PERSON CHECK-IN
// =====================================================

router.post(
    '/attendance/check-in',
    authenticate,
    endpoint(async (req, res) => {

        const {
            event_id,
            registration_code
        } = req.body || {};

        if (
            !isUUID(event_id) ||
            !isUUID(registration_code)
        ) {

            return invalid(
                res,
                'Manifestation ou code QR invalide.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'check_in_participant',
            {
                p_event_id: event_id,
                p_registration_code: registration_code
            }
        );

    })
);


// =====================================================
// 13. ONLINE CONNECTION
// =====================================================

router.post(
    '/attendance/online',
    authenticate,
    endpoint(async (req, res) => {

        const {
            registration_code
        } = req.body || {};

        if (!isUUID(registration_code)) {

            return invalid(
                res,
                'Lien personnel invalide.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'record_online_connection',
            {
                p_registration_code: registration_code
            }
        );

    })
);


// =====================================================
// 14. GENERATE DOCUMENT
// =====================================================

router.post(
    '/registrations/:id/documents',
    authenticate,
    endpoint(async (req, res) => {

        const { id } = req.params;
        const { type } = req.body || {};

        if (!isUUID(id)) {

            return invalid(
                res,
                'Inscription invalide.'
            );

        }

        if (![
            'receipt',
            'badge',
            'attestation'
        ].includes(type)) {

            return invalid(
                res,
                'Type de document indisponible.'
            );

        }

        return rpc(
            res,
            req.supabase,
            'generate_participation_document',
            {
                p_registration_id: id,
                p_type: type
            }
        );

    })
);


// =====================================================
// 15. MY DOCUMENTS
// =====================================================

router.get(
    '/documents/mine',
    authenticate,
    endpoint(async (req, res) => {

        return rpc(
            res,
            req.supabase,
            'my_participation_documents'
        );

    })
);


// =====================================================
// 16. PUBLIC DOCUMENT VERIFICATION
// =====================================================

router.get(
    '/documents/verify/:code',
    endpoint(async (req, res) => {

        const { code } = req.params;

        res.setHeader('Cache-Control', 'no-store');

        if (
            typeof code !== 'string' ||
            !code.trim() ||
            code.length > 200
        ) {

            return invalid(
                res,
                'Code de vérification invalide.'
            );

        }

        return rpc(
            res,
            createUserClient(),
            'verify_participation_document',
            {
                p_code: code.trim()
            }
        );

    })
);


// =====================================================
// EXPORT ROUTER
// =====================================================

module.exports = router;