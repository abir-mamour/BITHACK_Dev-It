const express = require('express');
const QRCode = require('qrcode');

const { authenticate } = require('../auth');
const { createUserClient } = require('../database');
const createPdf = require('../pdf');
const createParticipationPdf = require('../participation-pdf');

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

const cibCallback = endpoint(async (req, res) => {

        const { id } = req.params;
        const { success, attempt_id } = req.body || {};

        if (!isUUID(id)) {

            return invalid(
                res,
                'Identifiant d’inscription invalide.'
            );

        }

        if (typeof success !== 'boolean' ||
            (attempt_id !== undefined && !isUUID(attempt_id)) ||
            (req.route.path.endsWith('/callback') && !attempt_id)) {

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
                p_success: success,
                p_attempt_id: attempt_id ?? null
            }
        );

});

router.post('/registrations/:id/payment', authenticate, cibCallback);
router.post('/registrations/:id/payment/callback', authenticate, cibCallback);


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
// Organizer participant exports
// =====================================================

router.get(
    '/events/:eventId/participants/export',
    authenticate,
    endpoint(async (req, res) => {
        const { eventId } = req.params;
        const { format, session_id } = req.query;

        if (!isUUID(eventId) || !['csv', 'pdf'].includes(format) ||
            (session_id !== undefined && !isUUID(session_id))) {
            return invalid(res, 'Manifestation ou format invalide.');
        }

        const { data, error } = await req.supabase.rpc(
            session_id ? 'export_program_attendance' : 'export_event_participants',
            session_id ? { p_event_id: eventId, p_session_id: session_id } : { p_event_id: eventId }
        );
        if (error) throw error;

        const headings = ['Nom', 'Catégorie', 'Mode', 'Paiement', session_id ? 'Pointage' : 'Présence'];
        const checkInTime = new Intl.DateTimeFormat('fr-DZ', {
            dateStyle: 'short', timeStyle: 'short', timeZone: 'Africa/Algiers'
        });
        const rows = data.map(row => [
            row.full_name, row.category, row.participation_mode,
            row.payment_status, row.checked_at ? checkInTime.format(new Date(row.checked_at)) : row.attended ? 'Présent' : 'Absent'
        ]);

        res.set('Cache-Control', 'no-store');
        res.attachment(session_id ? `emargement-${session_id}.${format}` : `participants-${eventId}.${format}`);

        if (format === 'csv') {
            const csv = [headings, ...rows].map(row => row.map(value => {
                const text = String(value ?? '');
                const escaped = /^[\s\u0000-\u001f]*[=+@-]/u.test(text) ? "'" + text : text;
                return '"' + escaped.replaceAll('"', '""') + '"';
            }).join(',')).join('\r\n');
            return res.type('text/csv; charset=utf-8').send('\uFEFF' + csv);
        }

        const pdf = createPdf({ orientation: 'landscape' });
        const columns = [12, 110, 160, 205, 252];
        const widths = [93, 45, 40, 42, 33];
        pdf.setFontSize(10);

        function writeHeader() {
            pdf.text(session_id ? 'Feuille d’émargement' : 'Liste des participants', 12, 14);
            headings.forEach((heading, index) => pdf.text(heading, columns[index], 25));
            return 33;
        }

        let y = writeHeader();
        for (const row of rows) {
            const cells = row.map((value, index) =>
                pdf.splitTextToSize(String(value ?? ''), widths[index])
            );
            const height = Math.max(...cells.map(cell => cell.length)) * 5 + 3;
            if (y + height > 198) {
                pdf.addPage();
                y = writeHeader();
            }
            cells.forEach((cell, index) => pdf.text(cell, columns[index], y));
            y += height;
        }

        return res.type('application/pdf').send(Buffer.from(pdf.output('arraybuffer')));
    })
);

// =====================================================
// 11. PERSONAL PARTICIPANT BADGE
// =====================================================

router.get('/events/:eventId/organization', authenticate, endpoint(async (req, res) => {
    const { eventId } = req.params;
    if (!isUUID(eventId)) return invalid(res, 'Manifestation invalide.');
    return rpc(res, req.supabase, 'get_event_organization', { p_event_id: eventId });
}));

router.put('/events/:eventId/organization', authenticate, endpoint(async (req, res) => {
    const { eventId } = req.params;
    const { email, role, active } = req.body || {};
    if (!isUUID(eventId) || typeof email !== 'string' || email.length > 254 ||
        typeof active !== 'boolean' || !['president', 'treasurer', 'logistics', 'communication', 'volunteer'].includes(role)) {
        return invalid(res, 'Membre ou rôle invalide.');
    }
    return rpc(res, req.supabase, 'set_event_organization_member', {
        p_event_id: eventId, p_email: email, p_role: role, p_active: active
    });
}));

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
            registration_code,
            session_id
        } = req.body || {};

        if (
            !isUUID(event_id) ||
            !isUUID(registration_code) ||
            (session_id !== undefined && !isUUID(session_id))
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
                p_registration_code: registration_code,
                p_session_id: session_id ?? null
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

router.get('/registrations/:id/online-sessions', authenticate, endpoint(async (req, res) => {
    const { id } = req.params;
    if (!isUUID(id)) return invalid(res, 'Inscription invalide.');
    res.set('Cache-Control', 'no-store');
    return rpc(res, req.supabase, 'get_online_session_links', { p_registration_id: id });
}));
router.post('/registrations/:id/online-sessions/:sessionId', authenticate, endpoint(async (req, res) => {
    const { id, sessionId } = req.params;
    if (!isUUID(id) || !isUUID(sessionId)) return invalid(res, 'Inscription ou session invalide.');
    res.set('Cache-Control', 'no-store');
    return rpc(res, req.supabase, 'join_online_session', {
        p_registration_id: id, p_session_id: sessionId
    });
}));

const participationDocumentTypes = ['receipt', 'badge', 'attestation'];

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

        if (!participationDocumentTypes.includes(type)) {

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

router.post('/registrations/:id/documents/:type/pdf', authenticate, endpoint(async (req, res) => {
    const { id, type } = req.params;
    if (!isUUID(id) || !participationDocumentTypes.includes(type)) {
        return invalid(res, 'Inscription ou type de document invalide.');
    }
    const { data, error } = await req.supabase.rpc('generate_participation_document', {
        p_registration_id: id, p_type: type
    });
    if (error) throw error;
    const origin = process.env.PUBLIC_ORIGIN || `http://localhost:${process.env.PORT || 3000}`;
    const pdf = await createParticipationPdf(data, origin);
    res.set('Cache-Control', 'no-store');
    return res.attachment(`${type}-${id}.pdf`).type('application/pdf').send(pdf);
}));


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

router.get('/certificates/eligible', authenticate, endpoint(async (req, res) => {
    return rpc(res, req.supabase, 'eligible_role_certificates');
}));

const certificateLabels = {
    communication_certificate: 'Attestation de communication',
    reviewer_certificate: 'Attestation d’évaluation',
    committee_certificate: 'Attestation de comité d’organisation',
    volunteer_certificate: 'Attestation de bénévolat'
};

router.post('/certificates/:type/:id', authenticate, endpoint(async (req, res) => {
    const { type, id } = req.params;
    if (!Object.hasOwn(certificateLabels, type) || !isUUID(id)) {
        return invalid(res, 'Attestation invalide.');
    }
    const { data, error } = await req.supabase.rpc('issue_role_certificate', {
        p_type: type, p_subject_id: id
    });
    if (error) throw error;

    const url = new URL('/participation/verify.html', process.env.PUBLIC_ORIGIN || `http://localhost:${process.env.PORT || 3000}`);
    url.searchParams.set('code', data.verification_code);
    const qr = await QRCode.toDataURL(url.href);
    const pdf = createPdf();
    pdf.setFontSize(19);
    pdf.text(certificateLabels[type], 18, 35, { maxWidth: 174 });
    pdf.setFontSize(14);
    pdf.text(data.full_name, 18, 65, { maxWidth: 174 });
    pdf.setFontSize(12);
    pdf.text(data.event_title, 18, 82, { maxWidth: 174 });
    if (type === 'communication_certificate') {
        pdf.text(data.subject_title, 18, 108, { maxWidth: 174 });
    }
    pdf.text(`${data.start_date} – ${data.end_date}`, 18, 136);
    pdf.addImage(qr, 'PNG', 18, 151, 39, 39);
    pdf.text(data.verification_code, 18, 197);
    res.set('Cache-Control', 'no-store');
    return res.attachment(`${type}.pdf`).type('application/pdf')
        .send(Buffer.from(pdf.output('arraybuffer')));
}));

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

        const client = createUserClient();
        const { data, error } = await client.rpc('verify_role_certificate', { p_code: code.trim() });
        if (error) throw error;
        if (data) return res.json(data);
        return rpc(res, client, 'verify_participation_document', { p_code: code.trim() });

    })
);


// =====================================================
// EXPORT ROUTER
// =====================================================

module.exports = router;
