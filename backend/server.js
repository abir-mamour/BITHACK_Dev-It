require('dotenv').config();

const express = require('express');
const path = require('path');
const { createClient } = require('@supabase/supabase-js');
const authenticate = require('./auth');

const app = express();
const PORT = process.env.PORT || 3000;

app.use(express.json());

app.use(express.static(
    path.join(__dirname, '../public')
));

app.get('/api/health', (req, res) => {
    res.json({
        message: 'Serveur opérationnel'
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
                .select('id, global_role')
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
                role: profile.global_role
            }
        });

    } catch (error) {
        console.error(error.message);

        res.status(500).json({
            message: 'Erreur serveur.'
        });
    }
});

app.get('/api/auth/me', authenticate, (req, res) => {
    res.json({
        id: req.user.id,
        email: req.user.email,
        role: req.role
    });
});

// Module routes
app.use('/api/events', require('./routes/events'));
app.use('/api/committee', require('./routes/committee'));

app.use('/api/submissions', require('./routes/submissions'));
app.use('/api/evaluation', require('./routes/evaluation'));
// app.use('/api/participation', require('./routes/participation'));

app.use('/api/invitations', require('./routes/invitations'));
app.use('/api/public-events', require('./routes/public-events'));

app.use('/api', (req, res) => {
    res.status(404).json({
        message: 'Route API introuvable.'
    });
});

app.listen(PORT, () => {
    console.log(`Server running on http://localhost:${PORT}`);
});