require('dotenv').config();

const express = require('express');
const path = require('path');
const fs = require('fs/promises');
const { createClient } = require('@supabase/supabase-js');
const { authenticate } = require('./auth');

const app = express();
const PORT = process.env.PORT || 3000;

const PUBLIC_DIR = path.resolve(__dirname, '../public');

app.use(express.json());

app.get('/', (req, res) => res.redirect('/submissions/'));


// =========================================
// GLOBAL INTERFACE INTEGRATION
// =========================================

app.use(async (req, res, next) => {

    if (req.method !== 'GET') {
        return next();
    }

    if (
        req.path === '/api' ||
        req.path.startsWith('/api/')
    ) {
        return next();
    }

    try {

        let requestedPath = decodeURIComponent(req.path);

        if (requestedPath.endsWith('/')) {
            requestedPath += 'index.html';
        }

        if (!requestedPath.toLowerCase().endsWith('.html')) {
            return next();
        }

        const filePath = path.resolve(
            PUBLIC_DIR,
            '.' + requestedPath
        );

        if (!filePath.startsWith(PUBLIC_DIR + path.sep)) {
            return res.status(403).send('Accès interdit.');
        }

        const realPath = await fs.realpath(filePath);
        const realPublicDir = await fs.realpath(PUBLIC_DIR);

        if (!realPath.startsWith(realPublicDir + path.sep)) {
            return res.status(403).send('Accès interdit.');
        }

        let html = await fs.readFile(realPath, 'utf8');

        html = html.replace(/<meta\s+charset=["']?utf-8["']?\s*\/?>/i,
            '$&\n    <script src="/shared/appearance.js"></script>'
        );

        // Shared layout stylesheet.

        if (!html.includes('/shared/layout.css')) {

            html = html.replace(
                /<\/head>/i,
                '    <link rel="stylesheet" href="/shared/layout.css">\n</head>'
            );

        }


        // Final interface stylesheet.

        if (!html.includes('/shared/interface-final.css')) {

            html = html.replace(
                /<\/head>/i,
                '    <link rel="stylesheet" href="/shared/interface-final.css">\n</head>'
            );

        }


        // Shared layout JavaScript.

        if (!html.includes('/shared/layout.js')) {

            html = html.replace(
                /<\/body>/i,
                '    <script src="/shared/layout.js" defer></script>\n</body>'
            );

        }

        html = html.replace(/<\/head>/i,
            '    <link rel="stylesheet" href="/shared/confera.css">\n' +
            '    <link rel="stylesheet" href="/shared/theme.css">\n' +
            '    <link rel="stylesheet" href="/shared/pastel-controls.css">\n' +
            '    <link rel="stylesheet" href="/shared/design-system.css">\n</head>'
        ).replace(/<\/body>/i,
            '    <script src="/shared/confera.js" defer></script>\n</body>'
        );

        res.setHeader('Cache-Control', 'no-cache');

        return res.type('html').send(html);

    } catch (error) {

        if (
            error.code === 'ENOENT' ||
            error.code === 'ENOTDIR' ||
            error.code === 'EISDIR'
        ) {
            return next();
        }

        if (error instanceof URIError) {
            return res.status(400).send('Adresse invalide.');
        }

        return next(error);

    }

});


// =========================================
// STATIC FILES
// =========================================

app.use(express.static(PUBLIC_DIR));


// =========================================
// HEALTH CHECK
// =========================================

app.get('/api/health', (req, res) => {

    res.json({
        message: 'Serveur opérationnel'
    });

});


// =========================================
// AUTHENTICATION
// =========================================

app.post('/api/auth/signup', async (req, res) => {
    const { email, password, full_name } = req.body || {};
    if (typeof email !== 'string' || email.length > 254 ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim()) ||
        typeof password !== 'string' || password.length < 8 || password.length > 72 ||
        typeof full_name !== 'string' || !full_name.trim() || full_name.length > 150) {
        return res.status(400).json({ message: 'Vérifiez le nom, l’adresse e-mail et le mot de passe.' });
    }

    const client = createClient(process.env.SUPABASE_URL, process.env.SUPABASE_ANON_KEY, {
        auth: { persistSession: false, autoRefreshToken: false }
    });
    const { error } = await client.auth.signUp({
        email: email.trim(),
        password,
        options: { data: { full_name: full_name.trim() } }
    });

    if (error && error.code !== 'user_already_exists') {
        return res.status(error.status === 429 ? 429 : 400).json({
            message: error.status === 429
                ? 'Trop de tentatives. Réessayez dans quelques instants.'
                : 'Inscription impossible. Vérifiez l’adresse et le mot de passe.'
        });
    }
    return res.status(202).json({
        message: 'Vous pouvez maintenant vous connecter. Si une confirmation est requise, consultez votre messagerie.'
    });
});

app.post('/api/auth/login', async (req, res) => {

    try {

        const { email, password } = req.body || {};

        if (
            typeof email !== 'string' ||
            typeof password !== 'string' ||
            !email.trim() ||
            !password
        ) {

            return res.status(400).json({
                message: 'Veuillez remplir tous les champs.'
            });

        }

        const supabase = createClient(
            process.env.SUPABASE_URL,
            process.env.SUPABASE_ANON_KEY,
            {
                auth: {
                    persistSession: false,
                    autoRefreshToken: false
                }
            }
        );

        const { data, error } =
            await supabase.auth.signInWithPassword({
                email: email.trim(),
                password
            });

        if (error || !data.session || !data.user) {

            return res.status(401).json({
                message: 'Email ou mot de passe incorrect.'
            });

        }

        const { data: profile, error: profileError } =
            await supabase
                .from('profiles')
                .select('id, global_role, full_name')
                .eq('id', data.user.id)
                .maybeSingle();

        if (profileError) {

            console.error(profileError.message);

            return res.status(500).json({
                message: 'Erreur de récupération du profil.'
            });

        }

        if (!profile) {

            return res.status(403).json({
                message: 'Profil utilisateur introuvable.'
            });

        }

        return res.json({

            message: 'Connexion réussie',

            access_token: data.session.access_token,

            user: {
                id: data.user.id,
                email: data.user.email,
                full_name: profile.full_name,
                role: profile.global_role
            }

        });

    } catch (error) {

        console.error(error.message);

        return res.status(500).json({
            message: 'Erreur serveur.'
        });

    }

});


// =========================================
// CURRENT USER
// =========================================

app.get('/api/auth/me', authenticate, async (req, res) => {

    try {

        const { data: profile, error } =
            await req.supabase
                .from('profiles')
                .select('full_name, entity_id')
                .eq('id', req.user.id)
                .maybeSingle();

        if (error) {

            console.error(error.message);

            return res.status(500).json({
                message: 'Erreur de récupération du profil.'
            });

        }

        return res.json({

            id: req.user.id,
            email: req.user.email,
            full_name: profile?.full_name || null,
            entity_id: profile?.entity_id || null,
            role: req.role

        });

    } catch (error) {

        console.error(error.message);

        return res.status(500).json({
            message: 'Erreur serveur.'
        });

    }

});


// =========================================
// MODULE ROUTES
// =========================================


// M1 - Events and committees

app.use(
    '/api/events',
    require('./routes/events')
);

app.use(
    '/api/committee',
    require('./routes/committee')
);


// M2 - Submissions and evaluation

app.use(
    '/api/submissions',
    require('./routes/submissions')
);

app.use(
    '/api/evaluation',
    require('./routes/evaluation')
);


// M4 - Participation and simulated payments

app.use(
    '/api/participation',
    require('./routes/participation')
);


// Invitations

app.use(
    '/api/invitations',
    require('./routes/invitations')
);

app.use('/api/notifications', require('./routes/notifications'));
app.use('/api/program', require('./routes/program'));


// Public events

app.use(
    '/api/public-events',
    require('./routes/public-events')
);


// =========================================
// API NOT FOUND
// =========================================

app.use('/api', (req, res) => {

    res.status(404).json({
        message: 'Route API introuvable.'
    });

});


// =========================================
// GLOBAL ERROR HANDLER
// =========================================

app.use((error, req, res, next) => {

    console.error(error.message);

    if (res.headersSent) {
        return next(error);
    }

    return res.status(500).json({
        message: 'Erreur serveur.'
    });

});


// =========================================
// START SERVER
// =========================================

if (require.main === module) {
    app.listen(PORT, () => {
        console.log(`Server running on http://localhost:${PORT}`);
        require('./notification-email')();
    });
}

module.exports = app;
