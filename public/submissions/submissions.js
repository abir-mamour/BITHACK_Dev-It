'use strict';

(() => {
    const $ = id => document.getElementById(id);
    const API = '/api/submissions';

    const statuses = {
        submitted: ['Soumise', 'evaluation'],
        under_review: ['En évaluation', 'evaluation'],
        accepted: ['Acceptée', 'accepted'],
        rejected: ['Refusée', 'rejected'],
        revision_required: ['Révision mineure', 'revision']
    };

    function element(tag, className = '', text = '') {
        const node = document.createElement(tag);
        node.className = className;
        node.textContent = text;
        return node;
    }

    function formatDate(value) {
        return value
            ? new Date(value).toLocaleString('fr-FR', {
                timeZone: 'Africa/Algiers'
            })
            : '—';
    }

    function showMessage(text, error = false) {
        let box = $('dashboardMessage') || $('submissionMessage');

        if (!box) {
            box = element('p');
            box.id = 'submissionMessage';
            box.setAttribute('role', 'status');
            $('submissionForm').prepend(box);
        }

        box.textContent = text;
        box.style.color = error ? '#b91c1c' : '#166534';
    }

    function info(label, value) {
        const box = element('div');

        box.append(
            element('span', '', label),
            element('strong', '', String(value ?? '—'))
        );

        return box;
    }

    function statusBadge(status) {
        const [label, style] = statuses[status] || [status, ''];

        return element(
            'span',
            `status-badge status-${style}`,
            label
        );
    }

    async function initSubmissionForm(user) {
        const form = $('submissionForm');
        const submit = $('submitPaperBtn');
        const params = new URLSearchParams(location.search);
        const eventId = params.get('event_id') || params.get('id');
        const uuidPattern =
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

$('submissionSuccess').style.display = 'none';
$('email').value = user.email;
$('email').readOnly = true;

        submit.disabled = true;

        if (!uuidPattern.test(eventId || '')) {
            showMessage('Veuillez sélectionner une manifestation.', true);
            return;
        }

        const response = await fetch(
            `/api/public-events/${encodeURIComponent(eventId)}`
        );

        const event = await response.json();

        if (!response.ok) {
            showMessage(event.message || 'Manifestation introuvable.', true);
            return;
        }

        function eventDate(value) {
            return value
                ? new Date(`${value}T00:00:00Z`).toLocaleDateString(
                    'fr-FR', { timeZone: 'UTC' }
                )
                : 'Non définie';
        }

        $('submissionEventTitle').textContent = event.title;
        $('sidebarEventTitle').textContent = event.title;
        $('sidebarEventLocation').textContent = event.location;

        $('sidebarEventDates').textContent =
            `${eventDate(event.start_date)} — ${eventDate(event.end_date)}`;

        $('sidebarDeadline').textContent =
            eventDate(event.call_deadline);

        $('eventHelpLink').href =
            `/submissions/event-details.html?id=${encodeURIComponent(eventId)}`;

        const themeSelect = $('themeId');

        for (const theme of event.themes) {
            const option = element('option', '', theme.title);
            option.value = theme.id;
            themeSelect.append(option);
        }

        themeSelect.required = event.themes.length > 0;

        const today = new Intl.DateTimeFormat('en-CA', {
            timeZone: 'Africa/Algiers',
            year: 'numeric',
            month: '2-digit',
            day: '2-digit'
        }).format(new Date());

        if (!event.call_deadline || event.call_deadline < today ||
            (event.call_opens_on && event.call_opens_on > today)) {
            showMessage('Les soumissions sont fermées.', true);
            return;
        }

        submit.disabled = false;

        const abstract = $('abstract');
        const authorsContainer = $('additionalAuthors');
        const fileInput = $('paperFile');

        function updateCounter() {
            $('abstractCounter').textContent =
                `${abstract.value.trim() ? abstract.value.trim().split(/\s+/u).length : 0} / 300 mots`;
            abstract.setCustomValidity(abstract.value.trim().split(/\s+/u).length > 300
                ? 'Le r?sum? ne doit pas d?passer 300 mots.'
                : '');
        }

        abstract.addEventListener('input', updateCounter);
        updateCounter();

        function authorField(label, name, type = 'text') {
            const group = element('div', 'form-group');
            const wrapper = element('label', '', label);
            const input = element('input');

            input.type = type;
            input.name = name;
            input.required = true;
            input.maxLength = 250;

            wrapper.append(input);
            group.append(wrapper);

            return group;
        }

        $('addAuthorBtn').addEventListener('click', () => {
            if (authorsContainer.children.length >= 19) {
                showMessage('Maximum 20 auteurs.', true);
                return;
            }

            const card = element('div', 'author-card');
            const header = element('div', 'author-card-header');
            const remove = element(
                'button',
                'btn btn-secondary',
                'Supprimer'
            );

            remove.type = 'button';
            remove.addEventListener('click', () => card.remove());

            header.append(element('h4', '', 'Coauteur'), remove);

            const row = element('div', 'form-row');

            row.append(
                authorField('Nom complet', 'author_name'),
                authorField('Adresse e-mail', 'email', 'email')
            );

            card.append(
                header,
                row,
                authorField('Affiliation', 'affiliation')
            );

            authorsContainer.append(card);
        });

        function validateFile(file) {
            if (!file) {
                return 'Veuillez sélectionner un PDF.';
            }

            if (
                !file.name.toLowerCase().endsWith('.pdf') ||
                (file.type && file.type !== 'application/pdf')
            ) {
                return 'Seuls les PDF sont autorisés.';
            }

            if (file.size > 10485760) {
                return 'Le PDF ne doit pas dépasser 10 Mo.';
            }

            return '';
        }

        function updateFile() {
            const file = fileInput.files[0];
            const error = validateFile(file);

            if (error) {
                fileInput.value = '';
                $('selectedFile').textContent =
                    'Aucun fichier sélectionné';

                showMessage(error, true);
                return;
            }

            $('selectedFile').textContent =
                `${file.name} — ${(file.size / 1048576).toFixed(2)} Mo`;

            showMessage('');
        }

        fileInput.addEventListener('change', updateFile);

        const uploadZone = document.querySelector('.file-upload');

        uploadZone.addEventListener('dragover', event => {
            event.preventDefault();
        });

        uploadZone.addEventListener('drop', event => {
            event.preventDefault();

            const file = event.dataTransfer.files[0];

            if (!file) return;

            const transfer = new DataTransfer();
            transfer.items.add(file);
            fileInput.files = transfer.files;

            updateFile();
        });

        form.addEventListener('submit', async event => {
            event.preventDefault();

            if (submit.disabled || !form.reportValidity()) return;

            const file = fileInput.files[0];
            const fileError = validateFile(file);

            if (fileError) {
                showMessage(fileError, true);
                return;
            }

            const keywords = $('keywords').value
                .split(',')
                .map(value => value.trim())
                .filter(Boolean);

            if (
                keywords.length < 1 ||
                keywords.length > 10 ||
                keywords.some(value => value.length > 100)
            ) {
                showMessage('Mots-clés invalides.', true);
                return;
            }

            const authors = [{
                author_name:
                    `${$('firstName').value.trim()} ${$('lastName').value.trim()}`,
                email: user.email,
                affiliation: $('affiliation').value.trim()
            }];

            for (const card of authorsContainer.children) {
                const value = name =>
                    card.querySelector(`[name="${name}"]`).value.trim();

                authors.push({
                    author_name: value('author_name'),
                    email: value('email'),
                    affiliation: value('affiliation')
                });
            }

            if (authors.some(author =>
                !author.author_name.trim() ||
                !author.email ||
                !author.affiliation
            )) {
                showMessage('Informations auteur invalides.', true);
                return;
            }

            const emails = authors.map(
                author => author.email.toLowerCase()
            );

            if (new Set(emails).size !== emails.length) {
                showMessage('Un auteur figure plusieurs fois.', true);
                return;
            }

            const payload = new FormData();

            payload.append('event_id', eventId);

            if (themeSelect.value) {
                payload.append('theme_id', themeSelect.value);
            }

            payload.append('language', $('submissionLanguage').value);
            payload.append('presentation_format', $('presentationFormat').value);

            payload.append('title', $('title').value.trim());
            payload.append('abstract', abstract.value.trim());
            payload.append('keywords', JSON.stringify(keywords));
            payload.append('authors', JSON.stringify(authors));
            payload.append('file', file);

            submit.disabled = true;
            submit.textContent = 'Envoi en cours...';

            try {
                const result = await apiFetch(API, {
                    method: 'POST',
                    body: payload
                });

                $('submissionNumber').textContent =
                    `SUB-${result.number}`;

                document.querySelector(
                    '.submission-form-section'
                ).style.display = 'none';

                $('submissionSuccess').hidden = false;
                $('submissionSuccess').style.display = 'block';

                window.scrollTo({ top: 0, behavior: 'smooth' });

            } catch (error) {
                showMessage(error.message, true);

                submit.disabled = false;
                submit.textContent = 'Soumettre la communication →';
            }
        });
    }

    async function initDashboard() {
        const submissions = await apiFetch(`${API}/mine`);

        const list = $('mySubmissionsList');
        const filter = $('statusFilter');
        const search = $('searchSubmission');
        const details = $('submissionDetails');
        const section = $('submissionsSection');

        $('totalSubmissions').textContent = submissions.length;

        $('totalUnderReview').textContent = submissions.filter(
            s => s.status === 'under_review'
        ).length;

        $('totalAccepted').textContent = submissions.filter(
            s => s.status === 'accepted'
        ).length;

        $('totalRejected').textContent = submissions.filter(
            s => s.status === 'rejected'
        ).length;

        let detailTrigger;

        function showDetails(submission, trigger) {
            const content = $('submissionDetailsContent');
            content.replaceChildren();
            detailTrigger = trigger;

            const title = element('div', 'details-title');
            const heading = element('h2', '', submission.title);
            heading.id = 'submissionDetailTitle';
            heading.tabIndex = -1;

            title.append(
                element(
                    'span',
                    'submission-number',
                    `SUB-${submission.number} · ${submission.event_title}`
                ),
                heading,
                statusBadge(submission.status)
            );

            const information = element('section', 'details-section');
            const grid = element('div', 'details-grid');

            grid.append(
                info('Événement', submission.event_title),
                info('Version', submission.version),
                info('Soumise le', formatDate(submission.submitted_at)),
                info('Décision le', formatDate(submission.decided_at))
            );

            information.append(
                element('h3', '', 'Informations de la communication'),
                grid
            );

            const tracking = element('section', 'details-section');

            tracking.append(
                element('h3', '', 'Suivi de la soumission'),
                info(
                    'Communication reçue',
                    formatDate(submission.submitted_at)
                ),
                info(
                    'Statut actuel',
                    statuses[submission.status]?.[0] || submission.status
                )
            );

            content.append(title, information, tracking);

            if (submission.decision) {
                const report = element('section', 'details-section');
                const body = element('div', '', 'Chargement…');
                report.append(element('h3', '', 'Rapport d’évaluation anonymisé'), body);
                content.append(report);
                apiFetch(`${API}/${encodeURIComponent(submission.id)}/report`).then(result => {
                    body.replaceChildren();
                    if (result.decision === 'accept' && result.accepted_format) {
                        body.append(element('p', '', 'Format accepté : ' + result.accepted_format));
                    }
                    if (result.comment) body.append(element('p', '', result.comment));
                    for (const [index, review] of result.reviews.entries()) {
                        body.append(
                            element('h4', '', 'Évaluation ' + (index + 1)),
                            element('p', '', review.comment || 'Aucun commentaire.')
                        );
                    }
                }).catch(error => { body.textContent = error.message; });
            }

            if (submission.status === 'accepted') {
                const link = element(
                    'a',
                    'btn-primary',
                    "S'inscrire comme présentateur"
                );

                link.href =
                    `/participation/registration.html?event_id=${encodeURIComponent(submission.event_id)}`;

                content.append(link);
            }

            section.hidden = true;
            details.hidden = false;
            heading.focus();
        }

        function render() {
            const query = search.value.trim().toLowerCase();

            const filtered = submissions.filter(submission => {
                const matchesStatus =
                    filter.value === 'all' ||
                    submission.status === filter.value;

                const matchesSearch =
                    `SUB-${submission.number} ${submission.title}`
                        .toLowerCase()
                        .includes(query);

                return matchesStatus && matchesSearch;
            });

            list.replaceChildren();

            $('submissionCount').textContent =
                `${filtered.length} soumission${filtered.length > 1 ? 's' : ''}`;

            if (!filtered.length) {
                list.append(
                    element('p', 'submission-empty', submissions.length
                        ? 'Aucune soumission ne correspond aux filtres.'
                        : 'Vous n’avez encore soumis aucune communication.')
                );
                return;
            }

            for (const submission of filtered) {
                const card = element('article', 'submission-card');
                const header = element('div', 'submission-card-header');
                const title = element('div');

                title.append(
                    element(
                        'span',
                        'submission-number',
                        `SUB-${submission.number}`
                    ),
                    element('h3', '', submission.title)
                );

                header.append(title, statusBadge(submission.status));

                const information = element(
                    'div',
                    'submission-information'
                );

                information.append(
                    info('Événement', submission.event_title),
                    info('Version', submission.version),
                    info('Soumise le', formatDate(submission.submitted_at))
                );

                const footer = element(
                    'div',
                    'submission-card-footer'
                );

                const button = element(
                    'button',
                    'btn-secondary view-submission',
                    'Voir les détails'
                );

                button.type = 'button';
                button.setAttribute('aria-label', 'Voir les détails de ' + submission.title);

                button.addEventListener('click', () => {
                    showDetails(submission, button);
                });

                footer.append(button);
                card.append(header, information, footer);
                list.append(card);
            }
        }

        $('backToSubmissions').addEventListener('click', () => {
            details.hidden = true;
            section.hidden = false;
            detailTrigger?.focus();
        });

        filter.addEventListener('change', render);
        search.addEventListener('input', render);

        render();
    }

    document.addEventListener('DOMContentLoaded', async () => {
        const isForm = Boolean($('submissionForm'));
        const isDashboard = Boolean($('mySubmissionsList'));

        if (!isForm && !isDashboard) return;

        const main = document.querySelector('main');

        main.style.display = 'none';

        try {
            const user = await requireAuth();

            if (!user) return;

            if (isForm) {
                await initSubmissionForm(user);
            } else {
                await initDashboard();
            }

            main.hidden = false;
            main.style.display = '';

        } catch (error) {
            main.replaceChildren(
                element('p', isForm ? 'paper-page-error' : 'submission-empty', error.message)
            );

            main.hidden = false;
            main.style.display = '';
        }
    });
})();
