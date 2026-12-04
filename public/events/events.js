'use strict';

(async function () {
    const $ = id => document.getElementById(id);
    const page = document.body.dataset.page;

    let eventId = new URLSearchParams(location.search).get('id');
    let user;
    let busy = false;

    const decisionPage = ['dean', 'rector'].includes(page);

    const decisionPanel = decisionPage
        ? document.querySelector('.validation-main')
        : null;

    // Prevent empty dossiers from appearing.
    const style = document.createElement('style');

    style.textContent = `
        [hidden] {
            display: none !important;
        }

        .queue-card {
            margin-top: 16px;
        }

        .queue-card .propose-btn {
            margin-top: 0;
        }

        .queue-description {
            color: #71808d;
            margin-bottom: 20px;
            line-height: 1.6;
        }
    `;

    document.head.appendChild(style);

    if (decisionPanel) {
        decisionPanel.hidden = true;
    }

    if (decisionPage && !eventId) {
        const back = document.querySelector(
            '[data-action="showValidationPage"]'
        );

        if (back) back.hidden = true;
    }

    const types = {
        national_conference: 'Conférence nationale',
        international_conference: 'Conférence internationale',
        study_day: "Journée d'étude",
        workshop: 'Workshop',
        seminar: 'Séminaire'
    };

    const labels = {
        draft: 'Brouillon',
        pending_N2: 'En attente de validation N2',
        pending_N3: 'En attente de validation N3',
        rejected: 'Dossier refusé',
        published: 'Publié',
        completed: 'Terminé'
    };

    const roles = {
        organizer: 'Organisateur',
        lab_director: 'Directeur de laboratoire',
        dean: 'Doyen',
        rectorat: 'Rectorat'
    };

    const fields = {
        eventType: 'type',
        eventTitle: 'title',
        entity: 'entity',
        startDate: 'start_date',
        endDate: 'end_date',
        location: 'location',
        objectives: 'objectives',
        budget: 'budget_forecast',
        callDeadline: 'call_deadline',
        reviewDeadline: 'review_deadline'
    };

    function text(id, value) {
        if ($(id)) {
            $(id).textContent = value ?? '—';
        }
    }

    function message(value) {
        let el = $('pageMessage') || $('draftStatus');

        if (!el) {
            el = document.createElement('p');
            el.id = 'pageMessage';
            el.setAttribute('role', 'status');
            document.querySelector('main')?.prepend(el);
        }

        el.textContent = value;
    }

    function money(value) {
        return value == null || value === ''
            ? '—'
            : Number(value).toLocaleString('fr-DZ') + ' DA';
    }

    function date(value) {
        return value
            ? value.split('-').reverse().join('/')
            : '—';
    }

    function dates(event) {
        return date(event.start_date) + ' → ' +
            date(event.end_date);
    }

    function dashboard() {
        if (user.role === 'dean') return 'dean.html';
        if (user.role === 'rectorat') return 'rector.html';

        return 'organizer.html';
    }

    function go(file, id = null) {
        location.href = file +
            (id ? '?id=' + encodeURIComponent(id) : '');
    }

    function makeLink(file, id, label) {
        const a = document.createElement('a');

        a.href = file + '?id=' + encodeURIComponent(id);
        a.className = 'propose-btn';
        a.textContent = label;

        return a;
    }

    // AUTHENTICATION

    async function loadAuth() {
        if (typeof window.apiFetch === 'function') return;

        await new Promise((resolve, reject) => {
            const script = document.createElement('script');

            script.src = '/shared/auth.js';
            script.onload = resolve;

            script.onerror = () => reject(
                new Error(
                    'Chargement de l’authentification impossible.'
                )
            );

            document.head.appendChild(script);
        });
    }

    async function getDossier() {
        return apiFetch(
            '/api/events/' + encodeURIComponent(eventId)
        );
    }

    function updateHeader() {
        document.querySelectorAll('.demo-notice')
            .forEach(el => el.remove());

        document.querySelectorAll('.profile-name')
            .forEach(el => {
                el.textContent = user.email;
            });

        document.querySelectorAll('.profile-role')
            .forEach(el => {
                el.textContent = roles[user.role] || user.role;
            });

        const profile = document.querySelector('.profile');

        if (profile) {
            const button = document.createElement('button');

            button.type = 'button';
            button.className = 'secondary-button';
            button.textContent = 'Déconnexion';

            button.addEventListener('click', logout);

            profile.appendChild(button);
        }
    }

    // ORGANIZER DASHBOARD

    async function renderList() {
        const list = $('eventList');

        list.textContent = 'Chargement des événements...';

        const items = await apiFetch('/api/events');

        text('totalCount', items.length);

        text('approvedCount', items.filter(e =>
            ['published', 'completed'].includes(e.status)
        ).length);

        text('pendingCount', items.filter(e =>
            ['pending_N2', 'pending_N3'].includes(e.status)
        ).length);

        list.replaceChildren();

        if (!items.length) {
            list.textContent =
                'Aucun événement. Créez votre première proposition.';

            return;
        }

        for (const event of items) {
            const card = document.createElement('article');
            card.className = 'event-card';

            const info = document.createElement('div');

            const title = document.createElement('h3');
            title.className = 'event-title';
            title.textContent = event.title;

            const status = document.createElement('p');
            status.className = 'status';
            status.textContent = labels[event.status];

            const detail = document.createElement('p');
            detail.className = 'event-info';

            detail.textContent =
                dates(event) + ' · ' + event.location;

            info.append(title, status, detail);

            card.append(
                info,
                makeLink(
                    ['draft', 'rejected'].includes(event.status)
                        ? 'create-event.html'
                        : 'validation.html',
                    event.id,
                    'Ouvrir'
                )
            );

            list.appendChild(card);
        }
    }

    // DEADLINE FIELDS

    function addDeadlineFields() {
        const grid = $('endDate').closest('.form-grid');

        for (const [id, label] of [
            ['callDeadline', 'Date limite de soumission'],
            ['reviewDeadline', 'Date limite d’évaluation']
        ]) {
            if ($(id)) continue;

            const field = document.createElement('div');
            field.className = 'form-field';

            const title = document.createElement('label');
            title.htmlFor = id;
            title.textContent = label;

            const input = document.createElement('input');
            input.id = id;
            input.type = 'date';

            const feedback = document.createElement('div');
            feedback.id = id + 'Message';
            feedback.className = 'validation-message';

            field.append(title, input, feedback);
            grid.appendChild(field);
        }
    }

    // LIVE FORM VALIDATION

    function validate(field, required = field.required) {
        let error = '';

        if (required && !field.value.trim()) {
            error = 'Ce champ est obligatoire.';

        } else if (field.value && !field.checkValidity()) {
            error = 'Valeur invalide.';
        }

        if (
            field.id === 'endDate' &&
            field.value &&
            $('startDate').value &&
            field.value < $('startDate').value
        ) {
            error = 'Date de fin invalide.';
        }

        if (
            field.id === 'budget' &&
            field.value !== '' &&
            (
                !Number.isFinite(Number(field.value)) ||
                Number(field.value) < 0
            )
        ) {
            error = 'Budget invalide.';
        }

        field.classList.toggle('invalid', !!error);
        field.classList.toggle('valid', !error);

        field.setAttribute('aria-invalid', String(!!error));

        const feedback = $(field.id + 'Message');

        if (feedback) {
            feedback.textContent = error || '✓ Valide';

            feedback.className =
                'validation-message ' +
                (error ? 'error' : 'success');
        }

        return !error;
    }

    // CREATE AND EDIT EVENTS

    async function initForm() {
        const form = $('eventForm');

        addDeadlineFields();

        const typeSelect = $('eventType');

        typeSelect.replaceChildren(
            new Option('Sélectionnez un type', '')
        );

        for (const [value, label] of Object.entries(types)) {
            typeSelect.add(new Option(label, value));
        }

        $('organizer').value = user.email;
        $('organizer').readOnly = true;

        if (eventId) {
            const dossier = await getDossier();
            const event = dossier.event;

            if (
                event.organizer_id !== user.id ||
                !['draft', 'rejected'].includes(event.status)
            ) {
                throw new Error(
                    'Ce dossier ne peut pas être modifié.'
                );
            }

            for (const [id, key] of Object.entries(fields)) {
                $(id).value = event[key] ?? '';
            }
        }

        for (const id of Object.keys(fields)) {
            $(id).addEventListener('input', () => {
                validate($(id));
            });
        }

        async function persist(submit) {
            if (busy) return;

            const requiredForDraft = [
                'eventType',
                'eventTitle',
                'startDate',
                'endDate',
                'location'
            ];

            const valid = Object.keys(fields).map(id =>
                validate(
                    $(id),
                    submit
                        ? $(id).required
                        : requiredForDraft.includes(id)
                )
            ).every(Boolean);

            if (!valid) {
                message('Veuillez vérifier les champs.');
                form.querySelector('.invalid')?.focus();
                return;
            }

            const start = $('startDate').value;
            const call = $('callDeadline').value;
            const review = $('reviewDeadline').value;

            if (
                (call && call > start) ||
                (review && review > start) ||
                (call && review && review < call)
            ) {
                message('Les dates limites sont invalides.');
                return;
            }

            const payload = {};

            for (const [id, key] of Object.entries(fields)) {
                payload[key] = $(id).value.trim() || null;
            }

            if (payload.budget_forecast !== null) {
                payload.budget_forecast =
                    Number(payload.budget_forecast);
            }

            busy = true;

            const buttons = form.querySelectorAll('button');

            buttons.forEach(b => b.disabled = true);

            message('Enregistrement en cours...');

            try {
                const result = await apiFetch(
                    eventId
                        ? '/api/events/' +
                            encodeURIComponent(eventId)
                        : '/api/events',
                    {
                        method: eventId ? 'PUT' : 'POST',
                        body: JSON.stringify(payload)
                    }
                );

                eventId = result.id;

                history.replaceState(
                    null,
                    '',
                    'create-event.html?id=' +
                        encodeURIComponent(eventId)
                );

                if (submit) {
                    await apiFetch(
                        '/api/events/' + eventId + '/submit',
                        { method: 'POST' }
                    );

                    go('validation.html', eventId);

                } else {
                    message('Brouillon enregistré sur Supabase.');
                }

            } catch (error) {
                message(error.message);

            } finally {
                busy = false;
                buttons.forEach(b => b.disabled = false);
            }
        }

        document.querySelector('[data-action="saveDraft"]')
            .addEventListener('click', () => persist(false));

        form.addEventListener('submit', event => {
            event.preventDefault();
            persist(true);
        });
    }

    // DEAN AND RECTOR DASHBOARDS

    async function renderQueue() {
        if (decisionPanel) {
            decisionPanel.hidden = true;
        }

        const back = document.querySelector(
            '[data-action="showValidationPage"]'
        );

        if (back) back.hidden = true;

        const expected = page === 'dean'
            ? 'pending_N2'
            : 'pending_N3';

        const queue = document.createElement('section');

        queue.className = 'dossier-card';
        queue.id = 'validationQueue';

        const loading = document.createElement('p');

        loading.textContent = 'Chargement des dossiers...';
        loading.setAttribute('role', 'status');

        queue.appendChild(loading);

        document.querySelector('.workflow-body')
            .appendChild(queue);

        try {
            const items = await apiFetch('/api/events');

            const pending = items.filter(event =>
                event.status === expected
            );

            queue.replaceChildren();

            const heading = document.createElement('h2');

            heading.textContent =
                `Dossiers en attente (${pending.length})`;

            queue.appendChild(heading);

            const description = document.createElement('p');

            description.className = 'queue-description';

            description.textContent = page === 'dean'
                ? 'Consultez les propositions transmises pour validation par la faculté.'
                : 'Consultez les dossiers validés par la faculté et en attente de votre décision.';

            queue.appendChild(description);

            if (!pending.length) {
                const empty = document.createElement('div');

                empty.className = 'workflow-note';

                empty.textContent =
                    'Aucun dossier en attente de validation pour le moment.';

                queue.appendChild(empty);

                return;
            }

            for (const event of pending) {
                const card = document.createElement('article');

                card.className = 'event-card queue-card';

                const info = document.createElement('div');

                const title = document.createElement('h3');

                title.className = 'event-title';
                title.textContent = event.title;

                const status = document.createElement('p');

                status.className = 'status';
                status.textContent = labels[event.status];

                info.append(title, status);

                const details = [
                    types[event.type] || event.type,
                    'Entité : ' + (event.entity || '—'),
                    'Dates : ' + dates(event),
                    'Lieu : ' + (event.location || '—'),
                    'Budget prévisionnel : ' +
                        money(event.budget_forecast)
                ];

                for (const value of details) {
                    const detail = document.createElement('p');

                    detail.className = 'event-info';
                    detail.textContent = value;

                    info.appendChild(detail);
                }

                card.append(
                    info,
                    makeLink(
                        page + '.html',
                        event.id,
                        'Examiner le dossier'
                    )
                );

                queue.appendChild(card);
            }

        } catch (error) {
            queue.textContent = error.message;

            const retry = document.createElement('button');

            retry.type = 'button';
            retry.className = 'secondary-button';
            retry.textContent = 'Réessayer';

            retry.addEventListener('click', () => {
                location.reload();
            });

            queue.appendChild(retry);
        }
    }

    // DISPLAY EVENT DOSSIER

    function renderDossier(dossier) {
        const event = dossier.event;

        const n2 = dossier.validations.find(
            v => v.level === 'N2'
        );

        const organizer = event.organizer_id === user.id
            ? user.email
            : 'Identifiant : ' + event.organizer_id;

        const values = {
            n2Type: types[event.type],
            n2Title: event.title,
            n2Organizer: organizer,
            n2Entity: event.entity,
            n2Dates: dates(event),
            n2Location: event.location,
            n2Budget: money(event.budget_forecast),
            n2Objectives: event.objectives,
            n2Status: labels[event.status],

            n3Title: event.title,
            n3Organizer: organizer,
            n3Date: dates(event),
            n3Budget: money(event.budget_forecast),

            n3N2Status: n2?.decision === 'approved'
                ? 'Avis N2 : favorable'
                : 'Avis N2 non favorable',

            n3N2Opinion: n2?.decision === 'approved'
                ? 'Favorable'
                : '—',

            n3N2Comment: n2?.opinion,

            validationEventTitle: event.title,
            validationEventDate: dates(event),
            validationEventBudget: money(event.budget_forecast)
        };

        for (const [id, value] of Object.entries(values)) {
            text(id, value);
        }
    }

    // ORGANIZER VALIDATION TRACKING

    function renderTracking(dossier) {
        const event = dossier.event;

        const n2 = dossier.validations.find(
            v => v.level === 'N2'
        );

        const n3 = dossier.validations.find(
            v => v.level === 'N3'
        );

        text(
            'organizerWorkflowStatus',
            labels[event.status]
        );

        function renderStep(level, validation, pendingStatus) {
            const approved =
                validation?.decision === 'approved';

            const rejected =
                validation?.decision === 'rejected';

            $(level + 'Step').className = 'step ' +
                (
                    approved
                        ? 'completed'
                        : event.status === pendingStatus
                            ? 'current'
                            : ''
                );

            text(
                level + 'StepStatus',
                approved
                    ? 'Validé'
                    : rejected
                        ? 'Refusé'
                        : event.status === pendingStatus
                            ? 'En attente'
                            : 'Non commencé'
            );
        }

        renderStep('n2', n2, 'pending_N2');
        renderStep('n3', n3, 'pending_N3');

        const edit = document.querySelector(
            '[data-action="showEventPage"]'
        );

        edit.hidden =
            event.organizer_id !== user.id ||
            !['draft', 'rejected'].includes(event.status);

        document.querySelectorAll(
            '[data-action="showN2Page"], ' +
            '[data-action="showN3Page"]'
        ).forEach(button => button.remove());

        const container = $('pageMessage');

        container.replaceChildren();
        container.style.display = 'block';

        const heading = document.createElement('h3');

        heading.textContent = 'Historique des validations';

        const list = document.createElement('ul');

        list.style.margin = '15px 20px';

        for (const item of dossier.history) {
            const li = document.createElement('li');

            li.textContent =
                new Date(item.created_at)
                    .toLocaleString('fr-DZ') +
                ' — ' +
                labels[item.new_status] +
                (item.comment ? ' : ' + item.comment : '');

            list.appendChild(li);
        }

        container.append(heading, list);

        if (n3?.decision === 'approved') {
            const budget = document.createElement('p');

            budget.textContent =
                'Budget alloué : ' +
                money(n3.resources_allocated) +
                ' — Code : ' +
                n3.budget_code;

            container.appendChild(budget);
        }

        if (event.status === 'published') {
            const link = document.createElement('a');

            link.href = '/api/events/public/' +
                encodeURIComponent(event.slug);

            link.textContent =
                'Consulter les données publiques';

            container.appendChild(link);
        }
    }

    // N2 AND N3 DECISIONS

    function initDecision(dossier) {
        const expected = page === 'dean'
            ? 'pending_N2'
            : 'pending_N3';

        const buttons = [
            ...document.querySelectorAll(
                '[data-action^="approve"], ' +
                '[data-action^="reject"]'
            )
        ];

        if (dossier.event.status !== expected) {
            buttons.forEach(b => b.disabled = true);

            message('Ce dossier a déjà été traité.');

            return;
        }

        for (const button of buttons) {
            button.addEventListener('click', async () => {
                if (busy) return;

                const approve =
                    button.dataset.action.startsWith('approve');

                const opinion = $(
                    page === 'dean'
                        ? 'n2Reason'
                        : 'n3Comment'
                ).value.trim();

                if (!opinion) {
                    message('Veuillez saisir un avis motivé.');
                    return;
                }

                const payload = {
                    decision: approve ? 'approved' : 'rejected',
                    opinion
                };

                if (page === 'rector' && approve) {
                    const budget = $('allocatedBudget').value;

                    const code = $('budgetCode').value.trim();

                    if (
                        budget === '' ||
                        !Number.isFinite(Number(budget)) ||
                        Number(budget) < 0 ||
                        !$('allocatedBudget').checkValidity() ||
                        !code
                    ) {
                        message(
                            'Budget et code budgétaire obligatoires.'
                        );

                        return;
                    }

                    payload.resources_allocated = Number(budget);
                    payload.budget_code = code;
                }

                busy = true;

                buttons.forEach(b => b.disabled = true);

                message('Enregistrement de la décision...');

                try {
                    await apiFetch(
                        '/api/events/' + eventId + '/validate',
                        {
                            method: 'POST',
                            body: JSON.stringify(payload)
                        }
                    );

                    go(dashboard());

                } catch (error) {
                    message(error.message);

                    buttons.forEach(b => b.disabled = false);

                } finally {
                    busy = false;
                }
            });
        }
    }

    // NAVIGATION

    function initNavigation() {
        document.querySelectorAll('[data-action]')
            .forEach(button => {
                const action = button.dataset.action;

                if (action === 'showDashboard') {
                    button.addEventListener('click', () => {
                        go(dashboard());
                    });
                }

                if (action === 'showEventPage') {
                    button.addEventListener('click', () => {
                        go('create-event.html', eventId);
                    });
                }

                if (action === 'showValidationPage') {
                    button.addEventListener('click', () => {
                        go(dashboard());
                    });

                    button.textContent = '← Retour aux dossiers';
                }
            });
    }

    // APPLICATION INITIALIZATION

    try {
        await loadAuth();

        const permissions = {
            organizer: ['organizer', 'lab_director'],

            'create-event': [
                'organizer',
                'lab_director'
            ],

            dean: ['dean'],

            rector: ['rectorat'],

            validation: [
                'organizer',
                'lab_director',
                'dean',
                'rectorat'
            ]
        };

        user = await requireAuth();

        if (!user) return;

        if (!permissions[page]?.includes(user.role)) {
            document.body.textContent = 'Accès non autorisé.';
            return;
        }

        updateHeader();
        initNavigation();

        if (page === 'organizer') {
            await renderList();

        } else if (page === 'create-event') {
            await initForm();

        } else if (decisionPage && !eventId) {
            await renderQueue();

        } else {
            if (!eventId) {
                go(dashboard());
                return;
            }

            message('Chargement du dossier...');

            const dossier = await getDossier();

            renderDossier(dossier);

            message('');

            if (page === 'validation') {
                renderTracking(dossier);

            } else {
                initDecision(dossier);

                if (decisionPanel) {
                    decisionPanel.hidden = false;
                }
            }
        }

    } catch (error) {
        console.error(error);

        document.querySelectorAll(
            'form input, form select, form textarea, ' +
            'form button, [data-action^="approve"], ' +
            '[data-action^="reject"]'
        ).forEach(el => el.disabled = true);

        message(error.message);
    }
})();