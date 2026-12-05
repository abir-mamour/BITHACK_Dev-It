'use strict';

(() => {

    const $ = id => document.getElementById(id);

    const API = '/api/public-events';

    const PARTICIPATION_API = '/api/participation';


    // =========================================
    // EVENT LABELS
    // =========================================

    const types = {

        national_conference: 'Conférence nationale',

        international_conference: 'Conférence internationale',

        national_colloquium: 'Colloque national',

        international_colloquium: 'Colloque international',

        thematic_school: 'École thématique',

        study_day: "Journée d'étude",

        workshop: 'Atelier',

        seminar: 'Séminaire',

        doctoral_day: 'Journée doctorale',

        round_table: 'Table ronde'

    };

    const formats = {

        in_person: 'Présentiel',

        online: 'En ligne',

        hybrid: 'Hybride'

    };

    const scopes = {

        local: 'Locale',

        national: 'Nationale',

        international: 'Internationale'

    };

    const categories = {

        presenter: 'Communicant',

        listener: 'Auditeur',

        student: 'Étudiant',

        invited: 'Invité',

        volunteer: 'Bénévole'

    };


    // =========================================
    // COMMON HELPERS
    // =========================================

    function element(tag, className = '', text = '') {

        const node = document.createElement(tag);

        node.className = className;

        node.textContent = text;

        return node;

    }

    function setText(id, value) {

        const node = $(id);

        if (node) {

            node.textContent = value ?? 'Non renseigné';

        }

    }

    async function request(path = '') {

        const response = await fetch(`${API}${path}`, {

            cache: 'no-store'

        });

        const data = await response.json();

        if (!response.ok) {

            throw new Error(

                data.message || 'Erreur de chargement.'

            );

        }

        return data;

    }

    async function getRegistrationCategories(eventId) {

        const response = await fetch(

            `${PARTICIPATION_API}/events/${encodeURIComponent(eventId)}/categories`,

            {

                cache: 'no-store'

            }

        );

        const data = await response.json();

        if (!response.ok) {

            throw new Error(

                data.message ||
                'Impossible de charger les tarifs.'

            );

        }

        if (!Array.isArray(data)) {

            throw new Error(
                'Réponse tarifaire inattendue.'
            );

        }

        return data;

    }

    function date(value) {

        if (!value) {

            return 'Non définie';

        }

        const parsed = new Date(value);

        if (Number.isNaN(parsed.getTime())) {

            return 'Non définie';

        }

        return parsed.toLocaleDateString('fr-FR', {

            day: '2-digit',

            month: 'long',

            year: 'numeric',

            timeZone: 'Africa/Algiers'

        });

    }

    function today() {

        const parts = new Intl.DateTimeFormat('en-GB', {

            timeZone: 'Africa/Algiers',

            year: 'numeric',

            month: '2-digit',

            day: '2-digit'

        }).formatToParts(new Date());

        const values = {};

        parts.forEach(part => {

            values[part.type] = part.value;

        });

        return `${values.year}-${values.month}-${values.day}`;

    }

    function isOpen(event) {

        return Boolean(

            event.call_deadline &&
            (!event.call_opens_on || event.call_opens_on <= today()) &&

            event.call_deadline.slice(0, 10) >= today()

        );

    }

    function registrationPeriodOpen(event) {

        return Boolean(

            event.start_date &&

            today() <= event.start_date.slice(0, 10) &&

            (!event.status || event.status === 'published')

        );

    }

    function callStatus(event) {

        return isOpen(event)

            ? 'Appel à communications ouvert'

            : 'Appel à communications fermé';

    }

    function dates(event) {

        if (event.start_date === event.end_date) {

            return date(event.start_date);

        }

        return `${date(event.start_date)} — ${date(event.end_date)}`;

    }

    function money(value) {

        const amount = Number(value);

        if (!Number.isFinite(amount)) {

            return 'Non renseigné';

        }

        if (amount === 0) {

            return 'Gratuit';

        }

        return new Intl.NumberFormat('fr-DZ', {

            minimumFractionDigits: 2,

            maximumFractionDigits: 2

        }).format(amount) + ' DA';

    }

    function registrationUrl(eventId) {

        return '/participation/registration.html?eventId=' +

            encodeURIComponent(eventId);

    }

    function detailsUrl(eventId) {

        return '/submissions/event-details.html?id=' +

            encodeURIComponent(eventId);

    }

    function createLink(label, href, secondary = false) {

        const link = element(

            'a',

            secondary
                ? 'btn btn-secondary'
                : 'btn btn-primary',

            label

        );

        link.href = href;

        return link;

    }


    // =========================================
    // PUBLIC EVENTS CATALOGUE
    // =========================================

    async function initCatalogue() {

        const events = await request();

        if (!Array.isArray(events)) {

            throw new Error(
                'Impossible de charger les manifestations.'
            );

        }

        const list = $('publicEventsList');

        const search = $('searchEvent');

        const filter = $('callFilter');
        const facultyFilter = $('facultyFilter');
        const typeFilter = $('eventTypeFilter');
        const dateFilter = $('eventDateFilter');
        for (const faculty of [...new Set(events.map(event => event.faculty).filter(Boolean))].sort()) {
            facultyFilter.add(new Option(faculty, faculty));
        }
        for (const type of new Set(events.map(event => event.type))) {
            typeFilter.add(new Option(types[type] || type, type));
        }

        setText('eventsMessage', '');


        function render() {

            const query = search.value.trim().toLocaleLowerCase('fr');
            const filtered = events.filter(event => {
                const searchable = [
                    event.title, event.location, event.faculty, event.entity,
                    types[event.type], formats[event.format]
                ].filter(Boolean).join(' ').toLocaleLowerCase('fr');
                const matchesCall = filter.value === 'all' ||
                    (filter.value === 'open' ? isOpen(event) : !isOpen(event));

                return searchable.includes(query) && matchesCall &&
                    (!facultyFilter.value || event.faculty === facultyFilter.value) &&
                    (!typeFilter.value || event.type === typeFilter.value) &&
                    (!dateFilter.value || (dateFilter.value >= event.start_date && dateFilter.value <= event.end_date));
            });

            list.replaceChildren();
            const count = filtered.length;
            setText('eventCount', `${count} manifestation${count > 1 ? 's' : ''}`);

            if (!count) {
                list.append(element('p', 'catalogue-message',
                    events.length ? 'Aucune manifestation ne correspond aux filtres.' : 'Aucune manifestation publiée actuellement.'
                ));
                return;
            }

            for (const event of filtered) {
                const card = element('article', 'catalogue-card');
                const status = element('div', 'catalogue-card-status');
                const title = element('h3', '', event.title);
                const metadata = element('dl', 'catalogue-card-meta');
                status.append(
                    element('span', 'catalogue-card-type', types[event.type] || event.type),
                    element('span', isOpen(event) ? 'catalogue-call is-open' : 'catalogue-call', callStatus(event))
                );

                const fields = [
                    ['Dates', dates(event)],
                    ['Lieu', event.location || 'Non renseigné']
                ];
                if (event.format) fields.push(['Format', formats[event.format] || event.format]);
                if (event.call_deadline) fields.push(['Dépôt jusqu’au', date(event.call_deadline)]);

                for (const [label, value] of fields) {
                    const row = element('div');
                    row.append(element('dt', '', label), element('dd', '', value));
                    metadata.append(row);
                }

                const actions = element('div', 'catalogue-card-actions');
                const detailLink = element('a', 'catalogue-detail-link', 'Voir l’événement');
                detailLink.href = detailsUrl(event.id);
                detailLink.setAttribute('aria-label', 'Voir l’événement « ' + event.title + ' »');
                actions.append(detailLink);

                if (registrationPeriodOpen(event)) {
                    const register = element('a', 'catalogue-register-link', 'Inscriptions et tarifs');
                    register.href = detailsUrl(event.id) + '#eventRegistration';
                    actions.append(register);
                }

                card.append(status, title, metadata, actions);
                list.append(card);
            }
        }

        search.addEventListener('input', render);
        filter.addEventListener('change', render);
        for (const control of [facultyFilter, typeFilter, dateFilter]) {
            control.addEventListener('change', render);
        }
        render();

    }


    // =========================================
    // REGISTRATION SECTION
    // =========================================

    function createRegistrationSection() {

        let section = $('eventRegistration');

        if (!section) {

            section = element(

                'section',

                'event-section'

            );

            section.id = 'eventRegistration';

            const content = $('eventDetailsContent');

            content.appendChild(section);

        }

        section.hidden = false;

        section.replaceChildren();

        section.append(

            element(

                'h2',

                '',

                'Inscriptions et tarifs'

            )

        );

        return section;

    }

    function renderRegistrationMessage(

        section,

        message,

        error = false

    ) {

        const paragraph = element(

            'p',

            '',

            message

        );

        paragraph.style.padding = '14px';

        paragraph.style.borderRadius = '6px';

        paragraph.style.lineHeight = '1.6';

        paragraph.style.background =

            error ? '#fee2e2' : '#eaf2fa';

        paragraph.style.color =

            error ? '#991b1b' : '#12345a';

        section.appendChild(paragraph);

    }

    function renderTariffTable(section, tariffs) {

        const wrapper = element('div');

        wrapper.style.overflowX = 'auto';

        wrapper.style.margin = '20px 0';

        const table = element('table');

        table.style.width = '100%';

        table.style.borderCollapse = 'collapse';

        table.style.minWidth = '340px';

        const thead = document.createElement('thead');

        const header = document.createElement('tr');

        [

            'Catégorie',

            'Participation',

            'Tarif'

        ].forEach(label => {

            const cell = element('th', '', label);

            cell.scope = 'col';

            cell.style.background = '#12345a';

            cell.style.color = '#ffffff';

            cell.style.padding = '12px';

            cell.style.textAlign = 'left';

            header.appendChild(cell);

        });

        thead.appendChild(header);

        const tbody = document.createElement('tbody');

        const order = {

            presenter: 1,

            listener: 2,

            student: 3

        };

        const sorted = [...tariffs].sort((a, b) => {

            const difference =

                (order[a.category] || 99) -

                (order[b.category] || 99);

            if (difference !== 0) {

                return difference;

            }

            return String(a.participation_mode)

                .localeCompare(

                    String(b.participation_mode)

                );

        });

        sorted.forEach(tariff => {

            const row = document.createElement('tr');

            const values = [

                categories[tariff.category] ||
                    tariff.category,

                formats[tariff.participation_mode] ||
                    tariff.participation_mode,

                money(tariff.price)

            ];

            values.forEach(value => {

                const cell = element(

                    'td',

                    '',

                    value

                );

                cell.style.padding = '12px';

                cell.style.borderBottom =

                    '1px solid #dce3e9';

                row.appendChild(cell);

            });

            tbody.appendChild(row);

        });

        table.append(thead, tbody);

        wrapper.appendChild(table);

        section.appendChild(wrapper);

    }


    // =========================================
    // LOAD REGISTRATION AVAILABILITY
    // =========================================

    async function initEventRegistration(event) {

        const section = createRegistrationSection();

        if (!registrationPeriodOpen(event)) {

            renderRegistrationMessage(

                section,

                'Les inscriptions à cette manifestation sont clôturées.'

            );

            return;

        }

        const loading = element(

            'p',

            '',

            'Chargement des tarifs d’inscription...'

        );

        section.appendChild(loading);

        try {

            const tariffs =

                await getRegistrationCategories(event.id);

            loading.remove();

            if (!tariffs.length) {

                renderRegistrationMessage(

                    section,

                    'Les tarifs d’inscription ne sont pas encore disponibles. Veuillez consulter cette page ultérieurement.'

                );

                return;

            }

            section.append(

                element(

                    'p',

                    '',

                    'Consultez les catégories et les tarifs disponibles pour cette manifestation scientifique.'

                )

            );

            renderTariffTable(section, tariffs);

            const rules = element(

                'div',

                'registration-public-rules'

            );

            rules.style.background = '#f8fafc';

            rules.style.borderLeft = '4px solid #1e5a91';

            rules.style.padding = '16px';

            rules.style.margin = '18px 0';

            rules.style.lineHeight = '1.7';

            rules.append(

                element(

                    'p',

                    '',

                    'L’inscription nécessite un compte sur la plateforme.'

                ),

                element(

                    'p',

                    '',

                    'La catégorie Communicant est réservée aux auteurs éligibles d’une communication acceptée.'

                ),

                element(

                    'p',

                    '',

                    'Les places en présentiel sont soumises à la capacité disponible.'

                ),

                element(

                    'p',

                    '',

                    'Les paiements sont effectués via une simulation CIB, sans transaction bancaire réelle.'

                )

            );

            section.appendChild(rules);

            const actions = element(

                'div',

                'public-event-actions'

            );

            actions.style.display = 'flex';

            actions.style.flexWrap = 'wrap';

            actions.style.gap = '12px';

            actions.append(

                createLink(

                    'S’inscrire à la manifestation →',

                    registrationUrl(event.id)

                ),

                createLink(

                    'Mes inscriptions',

                    '/participation/participant.html',

                    true

                )

            );

            section.appendChild(actions);

        } catch (error) {

            loading.remove();

            renderRegistrationMessage(

                section,

                'Impossible de charger les inscriptions : ' +
                    error.message,

                true

            );

        }

    }


    // =========================================
    // PUBLIC EVENT DETAILS
    // =========================================

    async function renderProgram(event) {
        const container = $('eventProgram');
        if (!container) return;
        container.textContent = event.program || 'Programme non renseigné.';
        container.style.whiteSpace = 'pre-wrap';

        const endpoint = '/api/program/' + encodeURIComponent(event.id);
        const response = await fetch(endpoint);
        if (!response.ok) return;
        const program = await response.json();
        if (!program.sessions.length) return;

        const time = new Intl.DateTimeFormat('fr-DZ', {
            dateStyle: 'short', timeStyle: 'short', timeZone: 'Africa/Algiers'
        });
        container.replaceChildren(...program.sessions.map(session => {
            const section = element('section', 'event-program-session');
            section.append(element('h3', '', session.title));
            const details = [
                time.formatRange(new Date(session.starts_at), new Date(session.ends_at)),
                session.room,
                session.has_video && 'Visioconférence',
                'Présidence : ' + session.chair
            ].filter(Boolean);
            section.append(element('p', '', details.join(' · ')));
            if (session.guest_name) {
                section.append(element('p', '',
                    `${session.guest_name} (${session.guest_affiliation}) — ${session.guest_title}` +
                    (session.guest_remote ? ' · À distance' : '')
                ));
            }
            if (session.communications.length) {
                const talks = element('ul');
                for (const talk of session.communications) {
                    const authors = talk.authors.map(author =>
                        [author.name, author.affiliation].filter(Boolean).join(' / ')
                    );
                    talks.append(element('li', '', [talk.title, authors.join(', ')].filter(Boolean).join(' — ')));
                }
                section.append(talks);
            }
            return section;
        }));
        $('downloadProgram').href = endpoint + '/documents/program';
        $('downloadAbstracts').href = endpoint + '/documents/abstracts';
        $('programDownloads').hidden = false;
    }

    async function initDetails() {

        const id = new URLSearchParams(

            window.location.search

        ).get('id');

        if (!id) {

            throw new Error(

                'Manifestation non sélectionnée.'

            );

        }

        const result = await request(

            `/${encodeURIComponent(id)}`

        );

        const event = result.event || result;

        if (!event.id) {

            throw new Error(

                'Manifestation introuvable.'

            );

        }

        const values = {

            eventType:

                types[event.type] || event.type,

            eventTitle:

                event.title,

            eventDates:

                `📅 ${dates(event)}`,

            eventLocation:

                `📍 ${event.location || 'Non renseigné'}`,

            eventCallStatus:

                callStatus(event),

            eventObjectives:

                event.objectives || 'Non renseignés.',

            eventEntity:

                event.entity || 'Non renseignée',

            eventDateInfo:

                dates(event),

            eventLocationInfo:

                event.location,

            eventCallDeadline:

                date(event.call_deadline),

            eventReviewDeadline:

                date(event.review_deadline),

            eventStartDate:

                date(event.start_date),

            eventEndDate:

                date(event.end_date),

            eventSubmissionDeadline:

                date(event.call_deadline),

            eventFormat:

                formats[event.format] || event.format,

            eventScope:

                scopes[event.scope] || event.scope

        };

        for (const [key, value] of Object.entries(values)) {

            setText(key, value);

        }


        // =====================================
        // THEMES
        // =====================================

        const themes = $('eventThemes');

        const eventThemes =

            event.themes || result.themes || [];

        if (themes) {

            themes.replaceChildren();

            for (const theme of eventThemes) {

                themes.append(

                    element(

                        'span',

                        'theme-tag',

                        theme.title

                    )

                );

            }

            if (!eventThemes.length) {

                themes.textContent =

                    'Aucune thématique renseignée.';

            }

        }


        // =====================================
        // SCIENTIFIC COMMITTEE
        // =====================================

        const committee =

            event.committee || result.committee || [];

        $('eventPresident')?.replaceChildren();

        $('eventCommittee')?.replaceChildren();

        for (const member of committee) {

            const president =

                member.role === 'president';

            const card = element(

                'div',

                president

                    ? 'committee-president'

                    : 'committee-member'

            );

            card.append(

                element(

                    'span',

                    '',

                    president

                        ? 'Président du comité'

                        : 'Évaluateur'

                ),

                element(

                    'h3',

                    '',

                    member.name || 'Membre'

                ),

                element(

                    'p',

                    '',

                    member.affiliation || ''

                )

            );

            const target = $(

                president

                    ? 'eventPresident'

                    : 'eventCommittee'

            );

            target?.append(card);

        }

        if (

            !committee.some(

                member => member.role === 'president'

            )

        ) {

            setText(

                'eventPresident',

                'Aucun président confirmé.'

            );

        }

        if (

            !committee.some(

                member => member.role !== 'president'

            )

        ) {

            setText(

                'eventCommittee',

                'Aucun évaluateur confirmé.'

            );

        }


        // =====================================
        // PROGRAM
        // =====================================

        const organization = event.organization || [];
        if (organization.length) {
            const labels = {
                president: 'Présidence', treasurer: 'Trésorerie', logistics: 'Logistique',
                communication: 'Communication'
            };
            $('eventOrganizationMembers').replaceChildren(...organization.map(member =>
                element('li', '', [member.name, labels[member.role], member.affiliation].filter(Boolean).join(' · '))
            ));
            $('eventOrganization').hidden = false;
        }
        renderProgram(event).catch(error => console.error('Programme:', error));


        // =====================================
        // COMMUNICATION SUBMISSION
        // =====================================

        const submit = $('submitCommunication');

        if (submit) {

            if (isOpen(event)) {

                submit.href =

                    '/submissions/submit-paper.html?event_id=' +

                    encodeURIComponent(event.id);

                submit.hidden = false;

                submit.style.display = '';

            } else {

                submit.hidden = true;

                submit.style.display = 'none';

            }

        }


        // =====================================
        // EXISTING REGISTRATION BUTTONS
        // =====================================

        const existingRegistrationLinks =

            document.querySelectorAll(

                'a[href*="/participation/registration.html"], ' +

                '#registerEvent, ' +

                '#registerButton, ' +

                '#eventRegisterButton, ' +

                '#registerParticipation'

            );

        existingRegistrationLinks.forEach(link => {

            // Hide old registration controls until
            // availability has been checked.
            // The new registration section provides
            // the authoritative registration link.

            link.hidden = true;

            link.style.display = 'none';

        });


        // =====================================
        // DISPLAY EVENT DETAILS
        // =====================================

        setText('eventDetailsMessage', '');

        $('eventDetailsContent').hidden = false;


        // =====================================
        // LOAD PARTICIPATION TARIFFS
        // =====================================

        await initEventRegistration(event);

        if (

            window.location.hash === '#eventRegistration'

        ) {

            $('eventRegistration')?.scrollIntoView({

                behavior: 'smooth',

                block: 'start'

            });

        }

    }


    // =========================================
    // INITIALIZATION
    // =========================================

    async function initialize() {

        try {
            const role = typeof getToken === 'function' && getToken() ? getCurrentUser()?.role : null;
            if (role && typeof dashboards !== 'undefined' && Object.hasOwn(dashboards, role)) {
                const destination = role === 'participant' ? '/participation/participant.html' : dashboards[role];
                document.querySelectorAll('[data-dashboard-link]').forEach(link => {
                    link.href = destination;
                    link.hidden = false;
                });
            }

            if ($('publicEventsList')) {

                await initCatalogue();

            } else if ($('eventDetailsContent')) {

                await initDetails();

            }

        } catch (error) {

            console.error(

                'Public events:',

                error

            );

            const message =

                $('eventsMessage') ||

                $('eventDetailsMessage');

            if (message) {

                message.textContent = error.message;

            }

        }

    }

    if (document.readyState === 'loading') {

        document.addEventListener(

            'DOMContentLoaded',

            initialize

        );

    } else {

        initialize();

    }

})();
