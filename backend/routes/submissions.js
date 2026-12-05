const express = require('express');
const multer = require('multer');
const { randomUUID } = require('crypto');
const authenticate = require('../auth');

const router = express.Router();

const upload = multer({
    storage: multer.memoryStorage(),
    limits: {
        fileSize: 10 * 1024 * 1024,
        files: 1
    },
    fileFilter(req, file, callback) {
        if (file.mimetype !== 'application/pdf') {
            return callback(new Error('Seuls les PDF sont autorisés.'));
        }

        callback(null, true);
    }
});

router.use(authenticate);

function handleError(res, error) {
    console.error('Submissions:', error.message);

    if (error.code === '42501') {
        return res.status(403).json({
            message: 'Accès non autorisé.'
        });
    }

    if (error.code === '23505') {
        return res.status(409).json({
            message: 'Données en double.'
        });
    }

    if (error.code === 'P0001') {
        return res.status(400).json({
            message: error.message
        });
    }

    if (['22P02', '23514', '23502'].includes(error.code)) {
        return res.status(400).json({
            message: 'Données invalides.'
        });
    }

    return res.status(500).json({
        message: 'Erreur serveur.'
    });
}

// Retrieve the author's submissions.
router.get('/mine', async (req, res) => {
    try {
        const { data, error } = await req.supabase.rpc(
            'my_submissions'
        );

        if (error) throw error;

        res.json(data || []);

    } catch (error) {
        handleError(res, error);
    }
});

// Submit a scientific paper.
router.get('/:id/report', async (req, res) => {
    try {
        if (!/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(req.params.id)) {
            return res.status(400).json({ message: 'Identifiant invalide.' });
        }
        const { data, error } = await req.supabase.rpc('get_author_decision_report', {
            p_submission_id: req.params.id
        });
        if (error) throw error;
        if (!data) return res.status(404).json({ message: 'Rapport indisponible.' });
        return res.json(data);
    } catch (error) {
        return handleError(res, error);
    }
});

router.post('/', upload.single('file'), async (req, res) => {
    try {
        const {
            event_id,
            theme_id,
            title,
            abstract,
            language,
            presentation_format
        } = req.body;

        let keywords;
        let authors;

        try {
            keywords = JSON.parse(req.body.keywords);
            authors = JSON.parse(req.body.authors);
        } catch {
            return res.status(400).json({
                message: 'Mots-clés ou auteurs invalides.'
            });
        }

        const uuidPattern =
            /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

        if (
            !uuidPattern.test(event_id || '') ||
            (theme_id && !uuidPattern.test(theme_id)) ||
            typeof title !== 'string' ||
            !title.trim() ||
            title.length > 300 ||
            typeof abstract !== 'string' ||
            !abstract.trim() ||
            abstract.length > 10000 ||
            abstract.trim().split(/\s+/u).length > 300 ||
            (language !== undefined && !['ar', 'fr', 'en'].includes(language)) ||
            (presentation_format !== undefined && !['oral', 'poster'].includes(presentation_format)) ||
            !Array.isArray(keywords) ||
            keywords.length < 1 ||
            keywords.length > 10 ||
            !keywords.every(k =>
                typeof k === 'string' &&
                k.trim().length > 0 &&
                k.trim().length <= 100
            ) ||
            !Array.isArray(authors) ||
            authors.length < 1 ||
            authors.length > 20 ||
            !authors.every(a =>
                a &&
                typeof a.author_name === 'string' &&
                typeof a.email === 'string' &&
                typeof a.affiliation === 'string' &&
                a.author_name.trim() &&
                a.email.trim() &&
                a.affiliation.trim()
            )
        ) {
            return res.status(400).json({
                message: 'Informations de soumission invalides.'
            });
        }

        if (
            !req.file ||
            req.file.buffer.subarray(0, 5).toString() !== '%PDF-'
        ) {
            return res.status(400).json({
                message: 'Document PDF invalide.'
            });
        }

        const filePath =
            `${req.user.id}/${randomUUID()}.pdf`;

        const { error: uploadError } =
            await req.supabase.storage
                .from('submissions')
                .upload(filePath, req.file.buffer, {
                    contentType: 'application/pdf',
                    upsert: false
                });

        if (uploadError) throw uploadError;

        const { data, error } = await req.supabase.rpc(
            'create_submission',
            {
                p_event_id: event_id,
                p_theme_id: theme_id || null,
                p_title: title.trim(),
                p_abstract: abstract.trim(),
                p_keywords: keywords.map(k => k.trim()),
                p_file_path: filePath,
                p_authors: authors,
                p_language: language ?? null,
                p_presentation_format: presentation_format ?? null
            }
        );

        if (error) {
            console.error('Unlinked PDF:', filePath);
            throw error;
        }

        res.status(201).json(data);

    } catch (error) {
        handleError(res, error);
    }
});

// Upload errors.
router.use((error, req, res, next) => {
    if (error.code === 'LIMIT_FILE_SIZE') {
        return res.status(400).json({
            message: 'Le PDF ne doit pas dépasser 10 Mo.'
        });
    }

    res.status(400).json({
        message: 'Téléversement invalide. PDF uniquement.'
    });
});

module.exports = router;
