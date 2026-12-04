const supabase = require('./database');
const { createUserClient } = require('./database');


// =========================================
// AUTHENTICATION MIDDLEWARE
// =========================================

async function authenticate(req, res, next) {

    try {

        const authorization = req.headers.authorization || '';

        const match = authorization.match(/^Bearer\s+(\S+)$/i);

        if (!match) {

            return res.status(401).json({
                message: 'Authentification requise'
            });

        }

        const token = match[1];

        const { data, error } =
            await supabase.auth.getUser(token);

        if (error || !data.user) {

            return res.status(401).json({
                message: 'Session invalide'
            });

        }


        // Authenticated Supabase client

        req.supabase = createUserClient(token);
        req.user = data.user;


        // Retrieve the user's profile

        const { data: profile, error: profileError } =
            await req.supabase
                .from('profiles')
                .select('id, global_role')
                .eq('id', req.user.id)
                .maybeSingle();

        if (profileError) {

            console.error(profileError.message);

            return res.status(500).json({
                message: 'Erreur de récupération du profil'
            });

        }

        if (!profile) {

            return res.status(403).json({
                message: 'Profil utilisateur introuvable'
            });

        }

        req.profile = profile;
        req.role = profile.global_role;

        return next();

    } catch (error) {

        console.error(error.message);

        return res.status(500).json({
            message: 'Erreur serveur'
        });

    }

}


// =========================================
// ROLE AUTHORIZATION
// =========================================

function authorize(...roles) {

    return (req, res, next) => {

        if (!req.role || !roles.includes(req.role)) {

            return res.status(403).json({
                message: 'Accès non autorisé'
            });

        }

        return next();

    };

}


// =========================================
// COMPATIBLE EXPORTS
// =========================================

// Support existing direct imports.

module.exports = authenticate;

// Support named imports.

module.exports.authenticate = authenticate;
module.exports.authorize = authorize;