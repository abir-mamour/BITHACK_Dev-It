const express = require('express');
const supabase = require('../database');

const router = express.Router();

const uuidPattern =
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Published events catalogue.
router.get('/', async (req, res) => {
    try {
        const { data, error } = await supabase
            .from('public_events')
            .select('*')
            .order('start_date', { ascending: true });

        if (error) throw error;

        res.json(data || []);

    } catch (error) {
        console.error('Public events:', error.message);

        res.status(500).json({
            message: 'Impossible de charger les manifestations.'
        });
    }
});

// Published event details.
router.get('/:id', async (req, res) => {
    try {
        const { id } = req.params;

        if (!uuidPattern.test(id)) {
            return res.status(400).json({
                message: 'Identifiant invalide.'
            });
        }

        const [event, organization, details] = await Promise.all([
            supabase.rpc('get_public_event', { p_event_id: id }),
            supabase.rpc('public_organization_members', { p_event_id: id }),
            supabase.from('public_events').select('format, scope, faculty, author_registration_deadline, call_opens_on')
                .eq('id', id).maybeSingle()
        ]);
        const { data } = event;
        const error = event.error || organization.error || details.error;

        if (error) throw error;

        if (!data) {
            return res.status(404).json({
                message: 'Manifestation introuvable.'
            });
        }

        res.json({ ...data, ...details.data, organization: organization.data });

    } catch (error) {
        console.error('Public event:', error.message);

        res.status(500).json({
            message: 'Impossible de charger la manifestation.'
        });
    }
});

module.exports = router;
