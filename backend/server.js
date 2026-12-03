
require('dotenv').config();

const express = require('express');
const path = require('path');
const { createClient } = require('@supabase/supabase-js');

const app = express();
const PORT = process.env.PORT || 3000;

// Middleware
app.use(express.json());

// Serve frontend files
app.use(express.static(path.join(__dirname, '../public')));

// Health check
app.get('/api/health', (req, res) => {
    res.json({
        message: 'Serveur opérationnel'
    });
});

// Login API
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

        // Create an independent authentication client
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

        if (error || !data.session) {
            return res.status(401).json({
                message: 'Email ou mot de passe incorrect.'
            });
        }

        // Successful authentication
        return res.status(200).json({
            message: 'Connexion réussie',
            access_token: data.session.access_token
        });

    } catch (error) {
        console.error('Login error:', error.message);

        return res.status(500).json({
            message: 'Erreur serveur.'
        });
    }
});

// Unknown API routes
app.use('/api', (req, res) => {
    res.status(404).json({
        message: 'Route API introuvable.'
    });
});

// Start server
app.listen(PORT, () => {
    console.log(`Server running on http://localhost:${PORT}`);
});
