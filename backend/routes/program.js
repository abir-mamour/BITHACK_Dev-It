const express = require('express');
const authenticate = require('../auth');
const supabase = require('../database');
const createPdf = require('../pdf');

const router = express.Router();
const uuidPattern = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;
const dateTime = new Intl.DateTimeFormat('fr-DZ', {
    dateStyle: 'short', timeStyle: 'short', timeZone: 'Africa/Algiers'
});

router.param('eventId', (req, res, next, value) => {
    if (!uuidPattern.test(value)) {
        return res.status(400).json({ message: 'Manifestation invalide.' });
    }
    return next();
});

async function getProgram(client, eventId, manage) {
    const { data, error } = await client.rpc('get_event_program', {
        p_event_id: eventId,
        p_manage: manage
    });
    if (error) throw error;
    return data;
}

router.get('/:eventId', async (req, res) => {
    const program = await getProgram(supabase, req.params.eventId, false);
    if (!program) return res.status(404).json({ message: 'Programme introuvable.' });
    return res.json(program);
});

router.get('/:eventId/manage', authenticate, async (req, res) => {
    const program = await getProgram(req.supabase, req.params.eventId, true);
    if (!program) return res.status(404).json({ message: 'Programme introuvable.' });
    return res.json(program);
});

router.put('/:eventId/sessions', authenticate, async (req, res) => {
    const { id, session, reason } = req.body || {};
    if ((id != null && !uuidPattern.test(id)) ||
        (session !== null && (!session || typeof session !== 'object' || Array.isArray(session))) ||
        typeof reason !== 'string') {
        return res.status(400).json({ message: 'Données de session invalides.' });
    }

    const { data, error } = await req.supabase.rpc('save_program_session', {
        p_event_id: req.params.eventId,
        p_session_id: id ?? null,
        p_session: session,
        p_reason: reason
    });
    if (error) throw error;
    return res.json({ id: data });
});

router.get('/:eventId/documents/:edition', async (req, res) => {
    const { edition, eventId } = req.params;
    if (!['program', 'abstracts'].includes(edition)) {
        return res.status(404).json({ message: 'Édition introuvable.' });
    }
    const program = await getProgram(supabase, eventId, false);
    if (!program) return res.status(404).json({ message: 'Programme introuvable.' });

    const pdf = createPdf();
    let y = 17;

    function write(text, size = 11) {
        pdf.setFontSize(size);
        const lineHeight = size * 0.43;
        for (const line of pdf.splitTextToSize(text, 176)) {
            if (y + lineHeight > 282) {
                pdf.addPage();
                y = 17;
            }
            pdf.text(line, 17, y);
            y += lineHeight;
        }
        y += 2;
    }

    write(edition === 'program' ? 'Programme' : 'Livre des résumés', 20);
    write(program.title, 15);
    const sessions = edition === 'program'
        ? program.sessions
        : program.sessions.filter(session => session.communications.length);

    if (!sessions.length) write('Aucune session à afficher.');
    if (edition === 'abstracts' && sessions.length) {
        write('Sommaire', 14);
        sessions.forEach((session, index) => write(`${index + 1}. ${session.title}`));
    }

    sessions.forEach((session, index) => {
        y += 4;
        write(`${index + 1}. ${session.title}`, 14);
        if (edition === 'program') {
            write(`${dateTime.format(new Date(session.starts_at))} – ${dateTime.format(new Date(session.ends_at))}`);
            write([session.room, session.has_video ? 'Visioconférence' : ''].filter(Boolean).join(' / '));
            write(`Présidence : ${session.chair}`);
            if (session.guest_name) {
                write(`${session.guest_name} (${session.guest_affiliation}) — ${session.guest_title}`);
            }
        }
        for (const communication of session.communications) {
            write(communication.title, 12);
            write(communication.authors.map(author =>
                [author.name, author.affiliation].filter(Boolean).join(' / ')
            ).join(', '));
            if (edition === 'abstracts') write(communication.abstract);
        }
    });

    return res.attachment(`${edition}-${eventId}.pdf`)
        .type('application/pdf').send(Buffer.from(pdf.output('arraybuffer')));
});

router.use((error, req, res, next) => {
    if (error.code === '42501') return res.status(403).json({ message: 'Accès non autorisé.' });
    if (error.code === 'P0001') return res.status(400).json({ message: error.message });
    if (['22P02', '22007', '22008', '23502', '23514'].includes(error.code)) {
        return res.status(400).json({ message: 'Données de session invalides.' });
    }
    return next(error);
});

module.exports = router;
