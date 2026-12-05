const express = require('express');
const authenticate = require('../auth');
const { authorize } = require('../auth');

const router = express.Router();

router.use(authenticate);
const manageCommittee = authorize('organizer', 'lab_director');

function handleError(res, error) {
    console.error('Committee:', error.message);

    if (error.code === '42501') return res.status(403).json({ message: 'Accès non autorisé.' });

    if (error.code === 'P0001') {
        return res.status(
            error.message === 'Accès non autorisé.' ? 403 : 400
        ).json({
            message: error.message
        });
    }

    if (error.code === '23505') {
        return res.status(409).json({
            message: 'Ce membre existe déjà.'
        });
    }

    if (error.code === '22P02') {
        return res.status(400).json({
            message: 'Identifiant invalide.'
        });
    }

    return res.status(500).json({
        message: 'Erreur serveur.'
    });
}

// List committee members.
router.get('/:eventId', authorize('organizer', 'lab_director', 'dean'), async (req, res) => {
    const { data, error } = await req.supabase.rpc(
        req.role === 'dean' ? 'get_dean_event_committee' : 'get_event_committee',
        {
            p_event_id: req.params.eventId
        }
    );

    if (error) return handleError(res, error);

    res.json(data);
});

// Add a committee member.
router.post('/:eventId', manageCommittee, async (req, res) => {
    const {
        member_name,
        member_email,
        affiliation,
        role,
        is_external
    } = req.body || {};

    if (
        typeof member_name !== 'string' ||
        typeof member_email !== 'string' ||
        typeof affiliation !== 'string' ||
        !member_name.trim() ||
        !member_email.trim() ||
        !affiliation.trim() ||
        !['president', 'reviewer'].includes(role) ||
        typeof is_external !== 'boolean'
    ) {
        return res.status(400).json({
            message: 'Informations du membre invalides.'
        });
    }

    const { data, error } = await req.supabase.rpc(
        'add_committee_member',
        {
            p_event_id: req.params.eventId,
            p_name: member_name,
            p_email: member_email,
            p_affiliation: affiliation,
            p_role: role,
            p_external: is_external
        }
    );

    if (error) return handleError(res, error);

    res.status(201).json({
        id: data,
        message: 'Membre ajouté au comité.'
    });
});

// Remove a committee member.
router.delete('/:eventId/:memberId', manageCommittee, async (req, res) => {
    const { error } = await req.supabase.rpc(
        'remove_committee_member',
        {
            p_event_id: req.params.eventId,
            p_member_id: req.params.memberId
        }
    );

    if (error) return handleError(res, error);

    res.json({
        message: 'Membre retiré du comité.'
    });
});

module.exports = router;
