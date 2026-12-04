const express = require('express');
const authenticate = require('../auth');

const router = express.Router();
router.use(authenticate);

router.get('/', async (req, res) => {
    const page = Number(req.query.page ?? 1);
    if (!Number.isSafeInteger(page) || page < 1 || page > 10000) {
        return res.status(400).json({ message: 'Page invalide.' });
    }

    const offset = (page - 1) * 25;
    const notifications = req.supabase.from('notifications');
    const [items, unread] = await Promise.all([
        notifications.select('id, event_id, title, message, is_read, created_at, target_path', { count: 'exact' })
            .eq('user_id', req.user.id)
            .order('created_at', { ascending: false })
            .order('id')
            .range(offset, offset + 24),
        notifications.select('id', { count: 'exact', head: true })
            .eq('user_id', req.user.id)
            .eq('is_read', false)
    ]);

    if (items.error || unread.error) throw items.error || unread.error;

    return res.json({
        items: items.data,
        unread: unread.count,
        hasMore: offset + 25 < items.count
    });
});

router.patch('/:id/read', async (req, res) => {
    if (!/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(req.params.id)) {
        return res.status(400).json({ message: 'Identifiant invalide.' });
    }

    const { data, error } = await req.supabase.from('notifications')
        .update({ is_read: true })
        .eq('id', req.params.id)
        .eq('user_id', req.user.id)
        .select('id')
        .maybeSingle();

    if (error) throw error;
    if (!data) return res.status(404).json({ message: 'Notification introuvable.' });
    return res.sendStatus(204);
});

module.exports = router;
