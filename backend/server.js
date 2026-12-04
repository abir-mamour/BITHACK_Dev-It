require('dotenv').config();

const express = require('express');
const path = require('path');
const { createClient } = require('@supabase/supabase-js');
const authenticate = require('./auth');

const app = express();
const PORT = process.env.PORT || 3000;

// ==============================
// MIDDLEWARE
// ==============================

app.use(express.json());

app.use(express.static(
    path.join(__dirname, '../public')
));

// ==============================
// HEALTH CHECK
// ==============================

app.get('/api/health', (req, res) => {
    res.json({
        message: 'Serveur opérationnel'
    });
});

// ==============================
// LOGIN
// ==============================

app.post('/api/auth/login', async (req, res) => {
    try {
        const { email, password } = req.body || {};

        // Validate inputs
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

        // Create independent Supabase client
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

        // Verify credentials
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

        // Retrieve user profile and role
        const { data: profile, error: profileError } =
            await supabase
                .from('profiles')
                .select('id, global_role')
                .eq('id', data.user.id)
                .maybeSingle();

        if (profileError) {
            console.error('Profile error:', profileError.message);

            return res.status(500).json({
                message: 'Erreur de récupération du profil'
            });
        }

        if (!profile) {
            return res.status(403).json({
                message: 'Profil utilisateur introuvable'
            });
        }

        // Successful authentication
        return res.status(200).json({
            message: 'Connexion réussie',
            access_token: data.session.access_token,
            user: {
                id: data.user.id,
                email: data.user.email,
                role: profile.global_role
            }
        });

    } catch (error) {
        console.error('Login error:', error.message);

        return res.status(500).json({
            message: 'Erreur serveur.'
        });
    }
});

// ==============================
// CURRENT AUTHENTICATED USER
// ==============================

app.get('/api/auth/me', authenticate, (req, res) => {
    res.json({
        id: req.user.id,
        email: req.user.email,
        role: req.role
    });
});

// ==============================
// MODULE ROUTES
// ==============================

// Routes will be activated when ready.

// app.use('/api/events', require('./routes/events'));
// app.use('/api/submissions', require('./routes/submissions'));
// app.use('/api/evaluation', require('./routes/evaluation'));
// app.use('/api/participation', require('./routes/participation'));

// ==============================
// UNKNOWN API ROUTES
// ==============================

app.use('/api', (req, res) => {
    res.status(404).json({
        message: 'Route API introuvable.'
    });
});

// ==============================
// START SERVER
// ==============================

app.listen(PORT, () => {
    console.log(`Server running on http://localhost:${PORT}`);
});