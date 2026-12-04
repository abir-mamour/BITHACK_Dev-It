'use strict';

(() => {
    const $ = id => document.getElementById(id);
    const API = '/api/public-events';

    const types = {
        national_conference: 'Conférence nationale',
        international_conference: 'Conférence internationale',
        study_day: "Journée d'étude",
        workshop: 'Atelier',
        seminar: 'Séminaire'
    };

    function element(tag, className = '', text = '') {
        const node = document.createElement(tag);
        node.className = className;
        node.textContent = text;
        return node;
    }

    async function request(path = '') {
        const response = await fetch(`${API}${path}`);
        const data = await response.json();

        if (!response.ok) {
            throw new Error(data.message || 'Erreur de chargement.');
        }

        return data;
    }

    function date(value) {
        return value
            ? new Date(`${value}T00:00:00Z`).toLocaleDateString(
                'fr-FR', { timeZone: 'UTC' }
            )
            : 'Non définie';
    }

    function today() {
        return new Intl.DateTimeFormat('en-CA', {
            timeZone: 'Africa/Algiers',
            year: 'numeric',
            month: '2-digit',
            day: '2-digit'
        }).format(new Date());
    }

    function isOpen(event) {
        return Boolean(
            event.call_deadline &&
            event.call_deadline >= today()
        );
    }

    function callStatus(event) {
        return isOpen(event)
            ? 'Appel à communications ouvert'
            : 'Appel à communications fermé';
    }

    function dates(event) {
        return `${date(event.start_date)} — ${date(event.end_date)}`;
    }

    async function initCatalogue() {
        const events = await request();
        const list = $('publicEventsList');
        const search = $('searchEvent');
        const filter = $('callFilter');

        $('eventsMessage').textContent = '';

        function render() {
            const query = search.value.trim().toLowerCase();

            const filtered = events.filter(event => {
                const matchesSearch =
                    `${event.title} ${event.location}`
                        .toLowerCase()
                        .includes(query);

                const matchesStatus =
                    filter.value === 'all' ||
                    (filter.value === 'open' && isOpen(event)) ||
                    (filter.value === 'closed' && !isOpen(event));

                return matchesSearch && matchesStatus;
            });

            list.replaceChildren();

            $('eventCount').textContent =
                `${filtered.length} manifestation(s)`;

            if (!filtered.length) {
                list.append(element(
                    'p', '', 'Aucune manifestation trouvée.'
                ));
                return;
            }

            for (const event of filtered) {
                const card = element('article', 'content-card');

                const link = element(
                    'a', 'btn btn-primary', 'Voir les détails →'
                );

                link.href =
                    `/submissions/event-details.html?id=${encodeURIComponent(event.id)}`;

                card.append(
                    element('span', 'event-type',
                        types[event.type] || event.type),
                    element('h2', '', event.title),
                    element('p', '', `📅 ${dates(event)}`),
                    element('p', '', `📍 ${event.location}`),
                    element('p', 'event-status', callStatus(event)),
                    element('p', '',
                        `Date limite : ${date(event.call_deadline)}`),
                    link
                );

                list.append(card);
            }
        }

        search.addEventListener('input', render);
        filter.addEventListener('change', render);

        render();
    }

    async function initDetails() {
        const id = new URLSearchParams(location.search).get('id');

        if (!id) {
            throw new Error('Manifestation non sélectionnée.');
        }

        const event = await request(`/${encodeURIComponent(id)}`);

        const values = {
            eventType: types[event.type] || event.type,
            eventTitle: event.title,
            eventDates: `📅 ${dates(event)}`,
            eventLocation: `📍 ${event.location}`,
            eventCallStatus: callStatus(event),
            eventObjectives: event.objectives || 'Non renseignés.',
            eventEntity: event.entity || 'Non renseignée',
            eventDateInfo: dates(event),
            eventLocationInfo: event.location,
            eventCallDeadline: date(event.call_deadline),
            eventReviewDeadline: date(event.review_deadline),
            eventStartDate: date(event.start_date),
            eventEndDate: date(event.end_date),
            eventSubmissionDeadline: date(event.call_deadline)
        };

        for (const [id, value] of Object.entries(values)) {
            $(id).textContent = value;
        }

        const themes = $('eventThemes');

        for (const theme of event.themes) {
            themes.append(
                element('span', 'theme-tag', theme.title)
            );
        }

        if (!event.themes.length) {
            themes.textContent = 'Aucune thématique renseignée.';
        }

        for (const member of event.committee) {
            const president = member.role === 'president';

            const card = element(
                'div',
                president ? 'committee-president' : 'committee-member'
            );

            card.append(
                element('span', '',
                    president ? 'Président du comité' : 'Évaluateur'),
                element('h3', '', member.name || 'Membre'),
                element('p', '', member.affiliation || '')
            );

            $(president ? 'eventPresident' : 'eventCommittee')
                .append(card);
        }

        if (!event.committee.length) {
            $('eventCommittee').textContent =
                'Aucun membre confirmé.';
        }

        $('eventProgram').textContent =
            event.program || 'Programme non renseigné.';

        $('eventProgram').style.whiteSpace = 'pre-wrap';

        const submit = $('submitCommunication');

        if (isOpen(event)) {
            submit.href =
                `/submissions/submit-paper.html?event_id=${encodeURIComponent(event.id)}`;

            submit.hidden = false;
        } else {
            submit.style.display = 'none';
        }

        $('eventDetailsMessage').textContent = '';
        $('eventDetailsContent').hidden = false;
    }

    document.addEventListener('DOMContentLoaded', async () => {
        try {
            if ($('publicEventsList')) {
                await initCatalogue();
            } else if ($('eventDetailsContent')) {
                await initDetails();
            }
        } catch (error) {
            const message =
                $('eventsMessage') || $('eventDetailsMessage');

            if (message) {
                message.textContent = error.message;
            }
        }
    });
})();