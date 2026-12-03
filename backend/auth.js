const supabase = require('./database');

async function authenticate(req, res, next) {
    try {
        const token = req.headers.authorization?.split(' ')[1];

        if (!token) {
            return res.status(401).json({
                message: 'Authentification requise'
            });
        }

        const { data, error } = await supabase.auth.getUser(token);

        if (error || !data.user) {
            return res.status(401).json({
                message: 'Session invalide'
            });
        }

        req.user = data.user;
        next();

    } catch (error) {
        res.status(500).json({
            message: 'Erreur serveur'
        });
    }
}

module.exports = authenticate;