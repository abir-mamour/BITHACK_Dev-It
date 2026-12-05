const express = require('express');
const authenticate = require('../auth');

const router = express.Router();

router.use(authenticate);

function handleError(res, error) {
    console.error('Invitations:', error.message);

    if (error.code === 'P0001') {
        return res.status(400).json({
            message: error.message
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

// List current user's invitations.
router.get('/', async (req, res) => {
    const { data, error } = await req.supabase.rpc(
        'get_my_invitations'
    );

    if (error) return handleError(res, error);

    res.json(data);
});

// Accept or decline an invitation.
router.post('/:id/respond', async (req, res) => {
    const { accept } = req.body || {};

    if (typeof accept !== 'boolean') {
        return res.status(400).json({
            message: 'Décision invalide.'
        });
    }

    const { data, error } = await req.supabase.rpc(
        'respond_to_invitation',
        {
            p_member_id: req.params.id,
            p_accept: accept
        }
    );

    if (error) return handleError(res, error);

    res.json({
        status: data,
        message: accept
            ? 'Invitation acceptée.'
            : 'Invitation refusée.'
    });
});

module.exports = router;