'use strict';

(async function () {

    const $ = id => document.getElementById(id);

    const page = document.body.dataset.page;

    let eventId = new URLSearchParams(
        location.search
    ).get('id');

    let user;
    let deanFacultyEvents;
    let busy = false;

    const types = {
        international_conference: 'Conférence internationale',
        national_conference: 'Conférence nationale',
        international_colloquium: 'Colloque international',
        national_colloquium: 'Colloque national',
        thematic_school: 'École thématique',
        study_day: "Journée d'étude",
        seminar: 'Séminaire',
        workshop: 'Atelier',
        doctoral_day: 'Journée doctorale',
        round_table: 'Table ronde'
    };

    const labels = {
        draft: 'Brouillon',
        pending_N1: 'En attente de validation N1',
        pending_N4: 'En attente de validation N4',
        pending_N2: 'En attente de validation N2',
        pending_N3: 'En attente de validation N3',
        rejected: 'Dossier refusé',
        published: 'Publié',
        completed: 'Terminé'
    };

    const roles = {
        organizer: 'Organisateur',
        department: 'Chef de département',
        lab_director: 'Directeur de laboratoire',
        dean: 'Doyen',
        rectorat: 'Rectorat'
    };

    const levels = {
        department: 'N1',
        lab_director: 'N4',
        dean: 'N2',
        rectorat: 'N3'
    };

    const scopes = {
        local: 'Locale',
        national: 'Nationale',
        international: 'Internationale'
    };

    const formats = {
        in_person: 'Présentiel',
        hybrid: 'Hybride',
        online: 'En ligne'
    };

    const minimumDays = {
        local: 30,
        national: 60,
        international: 90
    };

    const typeScopes = {
        international_conference: ['international'],
        national_conference: ['national'],
        international_colloquium: ['international'],
        national_colloquium: ['national'],
        thematic_school: ['national', 'international'],
        study_day: ['local'],
        seminar: ['local'],
        workshop: ['local'],
        doctoral_day: ['local'],
        round_table: ['local']
    };

    const fields = {
        eventType: 'type',
        eventScope: 'scope',
        eventFormat: 'format',
        eventTitle: 'title',
        startDate: 'start_date',
        endDate: 'end_date',
        location: 'location',
        objectives: 'objectives',
        budget: 'budget_forecast',
        capacity: 'capacity',
        callOpensOn: 'call_opens_on',
        callDeadline: 'call_deadline',
        reviewDeadline: 'review_deadline',
        authorRegistrationDeadline:
            'author_registration_deadline',
        program: 'program'
    };


    // =========================================
    // COMMON HELPERS
    // =========================================

    function element(tag, className, value) {
        const el = document.createElement(tag);

        if (className) {
            el.className = className;
        }

        if (value !== undefined && value !== null) {
            el.textContent = value;
        }

        return el;
    }

    function text(id, value) {
        if ($(id)) {
            $(id).textContent = value ?? '—';
        }
    }

    function message(value) {
        let el = $('pageMessage') || $('draftStatus');

        if (!el) {
            el = element('p');
            el.id = 'pageMessage';
            el.setAttribute('role', 'status');

            document.querySelector('main')?.prepend(el);
        }

        el.textContent = value;
    }

    function money(value) {
        if (value == null || value === '') {
            return '—';
        }

        return Number(value).toLocaleString('fr-DZ') + ' DA';
    }

    function date(value) {
        return value
            ? value.split('-').reverse().join('/')
            : '—';
    }

    function dates(event) {
        return date(event.start_date) +
            ' → ' +
            date(event.end_date);
    }

    function today() {
        const parts = new Intl.DateTimeFormat('en-CA', {
            timeZone: 'Africa/Algiers',
            year: 'numeric',
            month: '2-digit',
            day: '2-digit'
        }).formatToParts(new Date());

        const values = Object.fromEntries(
            parts.map(p => [p.type, p.value])
        );

        return `${values.year}-${values.month}-${values.day}`;
    }

    function daysBetween(start, end) {
        return Math.round(
            (
                Date.parse(end + 'T00:00:00Z') -
                Date.parse(start + 'T00:00:00Z')
            ) / 86400000
        );
    }

    function dashboard() {
        if (user.role === 'dean') {
            return 'dean.html';
        }

        if (user.role === 'rectorat') {
            return 'rector.html';
        }

        return 'organizer.html';
    }

    function go(file, id = null) {
        location.href = file +
            (id ? '?id=' + encodeURIComponent(id) : '');
    }

    function makeLink(file, id, label) {
        const a = element('a', 'propose-btn', label);

        a.href = file +
            (id ? '?id=' + encodeURIComponent(id) : '');

        return a;
    }

    function budgetReviewLink(event) {
        const link = makeLink('validation.html', event.id, 'Optimiser le budget');
        link.className = 'secondary-button';
        link.hash = 'budgetReview';
        return link;
    }

    async function loadAuth() {
        if (typeof window.apiFetch === 'function') {
            return;
        }

        await new Promise((resolve, reject) => {
            const script = document.createElement('script');

            script.src = '/shared/auth.js';
            script.onload = resolve;

            script.onerror = () => reject(
                new Error(
                    "Chargement de l'authentification impossible."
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

    function warningMessages(dossier) {
        return [
            ...(dossier.warnings?.calendar || []).map(period =>
                `Calendrier universitaire : ${period.label} (${date(period.starts_on)} – ${date(period.ends_on)}).`
            ),
            ...(dossier.warnings?.overlaps || []).map(event =>
                `Chevauchement dans la même faculté : ${event.title} (${dates(event)}).`
            )
        ];
    }


    // =========================================
    // HEADER AND FOOTER
    // =========================================

    function updateHeader() {

        document.querySelectorAll('.demo-notice')
            .forEach(el => el.remove());

        document.querySelectorAll('.profile-name')
            .forEach(el => {
                el.textContent =
                    user.full_name || user.email;
            });

        document.querySelectorAll('.profile-role')
            .forEach(el => {
                el.textContent =
                    roles[user.role] || user.role;
            });

        document.querySelectorAll('.dashboard-logo')
            .forEach(logo => {

                if (logo.querySelector('img')) return;

                const image = document.createElement('img');

                image.src =
                    '/shared/images/university-logo.png';

                image.alt = 'UBMA';
                image.width = 40;
                image.height = 40;
                image.style.objectFit = 'contain';

                image.addEventListener('load', () => {
                    logo.replaceChildren(image);
                });

            });

        if (!document.querySelector('.site-footer')) {

            const footer = element('footer', 'site-footer');

            footer.append(
                element(
                    'p',
                    '',
                    '© 2026 Université Badji Mokhtar - Annaba'
                ),
                element(
                    'p',
                    '',
                    'Plateforme de gestion des manifestations scientifiques'
                )
            );

            const main = document.querySelector('main');

            if (main) {
                main.appendChild(footer);
            } else {
                document.body.appendChild(footer);
            }
        }
    }


    // =========================================
    // EVENT CARDS
    // =========================================

    function eventCard(event, actionLabel, target, statusLabel = labels[event.status] || event.status, finalBudget) {

        const card = element('article', 'event-card');
        const info = element('div');

        info.append(
            element('h3', 'event-title', event.title),
            element(
                'p',
                'status',
                statusLabel
            ),
            element(
                'p',
                'event-info',
                types[event.type] || event.type
            ),
            element(
                'p',
                'event-info',
                event.entity || '—'
            ),
            element(
                'p',
                'event-info',
                dates(event) + ' · ' + (event.location || '—')
            ),
            element(
                'p',
                'event-info',
                finalBudget === undefined
                    ? 'Budget prévisionnel : ' + money(event.budget_forecast)
                    : 'Budget final : ' + money(finalBudget)
            )
        );

        card.append(
            info,
            makeLink(target, event.id, actionLabel)
        );

        return card;
    }

    function canReviewLevel(event, level) {
        if (event.status !== 'pending_' + level) return false;
        if (level === 'N2') return deanFacultyEvents.has(event.id);
        return level !== 'N4' || Boolean(user.entity_id && event.organizing_entity_id === user.entity_id);
    }


    // =========================================
    // ORGANIZER DASHBOARD
    // =========================================

    async function renderList() {

        const items = await apiFetch('/api/events');
        const finalBudgets = new Map();
        if (items.some(event => event.organizer_id === user.id && ['published', 'completed'].includes(event.status))) {
            try {
                for (const entry of await apiFetch('/api/events/final-budgets')) {
                    finalBudgets.set(entry.event_id, entry.amount);
                }
            } catch (error) {
                message(error.message);
            }
        }

        const ownEvents = items.filter(
            event => event.organizer_id === user.id
        );

        text('totalCount', ownEvents.length);

        text(
            'approvedCount',
            ownEvents.filter(e =>
                ['published', 'completed'].includes(e.status)
            ).length
        );

        text(
            'pendingCount',
            ownEvents.filter(e =>
                e.status.startsWith('pending_')
            ).length
        );

        const list = $('eventList');

        if (!list) return;

        list.replaceChildren();

        if (!ownEvents.length) {
            list.appendChild(
                element(
                    'p',
                    '',
                    'Aucun événement. Créez votre première proposition.'
                )
            );
        }

        for (const event of ownEvents) {

            const editable = [
                'draft',
                'rejected'
            ].includes(event.status);

            list.appendChild(
                eventCard(
                    event,
                    editable ? 'Modifier' : 'Suivre le dossier',
                    editable
                        ? 'create-event.html'
                        : 'validation.html',
                    undefined,
                    finalBudgets.get(event.id) ?? null
                )
            );
        }

        if (user.role === 'lab_director') {
            text('organizerDashboardTitle', 'Espace directeur de laboratoire');
            $('labValidationLink').hidden = false;
            await renderQueue(items, null, $('labValidationQueue'));
        } else if (levels[user.role]) {
            await renderQueue(items, list.parentElement);
        }
    }


    // =========================================
    // EVENT CREATION FORM
    // =========================================

    function updateScopes(preferred = null) {

        const type = $('eventType').value;
        const select = $('eventScope');
        const allowed = typeScopes[type] || [];
        if (preferred !== null) {
            select.value = preferred;
        } else if (!select.value && allowed.length === 1) {
            select.value = allowed[0];
        }

        updateMinimumDelay();
        validateScope();
    }

    function validateScope() {
        const select = $('eventScope');
        const allowed = typeScopes[$('eventType').value];
        const incompatible = Boolean(select.value && allowed && !allowed.includes(select.value));
        select.setCustomValidity(incompatible
            ? 'Portée compatible avec ce type : ' + allowed.map(scope => scopes[scope]).join(', ') + '.'
            : '');
        return validate(select, false);
    }

    function updateMinimumDelay() {

        const scope = $('eventScope').value;
        const days = minimumDays[scope];

        text(
            'minimumDelay',
            Number.isInteger(days)
                ? `Délai minimum de dépôt : ${days} jours.`
                : 'Sélectionnez la portée.'
        );
    }

    function validate(field, required = field.required) {

        let error = '';

        if (required && !field.value.trim()) {
            error = 'Ce champ est obligatoire.';
        } else if (
            field.value &&
            !field.checkValidity()
        ) {
            error = field.validity.customError ? field.validationMessage : 'Valeur invalide.';
        }

        if (
            field.id === 'endDate' &&
            field.value &&
            $('startDate').value &&
            field.value < $('startDate').value
        ) {
            error = 'Date de fin invalide.';
        }

        field.classList.toggle('invalid', Boolean(error));

        field.classList.toggle('valid', !error);

        field.setAttribute(
            'aria-invalid',
            String(Boolean(error))
        );

        const feedback = $(field.id + 'Message');

        if (feedback) {
            feedback.textContent = error;
        }

        return !error;
    }

    function initEventSuggestions() {
        const trigger = $('refreshEventSuggestions');
        const list = $('eventSuggestionsList');
        const message = $('eventSuggestionsStatus');
        const start = $('startDate');
        const end = $('endDate');
        let requestNumber = 0;

        async function refresh() {
            const request = ++requestNumber;
            const scope = $('eventScope').value;
            const format = $('eventFormat').value;
            const capacity = $('capacity').valueAsNumber;
            list.replaceChildren();
            list.hidden = true;
            trigger.disabled = false;

            if (!scope || !$('eventScope').checkValidity() ||
                (format !== 'online' && (!Number.isInteger(capacity) || capacity < 1))) {
                message.textContent = 'Choisissez une portée compatible et indiquez la capacité requise pour une salle.';
                return;
            }
            const duration = start.value && end.value ? daysBetween(start.value, end.value) + 1 : 1;
            if (duration < 1 || duration > 366) {
                message.textContent = 'Indiquez une durée de 1 à 366 jours pour la recherche.';
                return;
            }
            const parameters = new URLSearchParams({ scope, format, duration });
            if (format !== 'online') parameters.set('capacity', capacity);
            const deadline = $('authorRegistrationDeadline').value;
            const dayAfterDeadline = deadline
                ? new Date(Date.parse(deadline + 'T00:00:00Z') + 86400000).toISOString().slice(0, 10) : '';
            const earliest = [start.value, $('callDeadline').value, $('reviewDeadline').value, dayAfterDeadline]
                .sort().at(-1);
            if (earliest) parameters.set('not_before', earliest);
            if (eventId) parameters.set('event_id', eventId);

            trigger.disabled = true;
            message.textContent = 'Recherche de créneaux disponibles…';
            try {
                const result = await apiFetch('/api/events/suggestions?' + parameters);
                if (request !== requestNumber) return;
                if (!result.suggestions.length) {
                    message.textContent = result.eligible_rooms === 0
                        ? 'Aucune salle de votre entité n’a une capacité renseignée suffisante.'
                        : 'Aucun créneau disponible du ' + date(result.from_date) + ' au ' + date(result.through_date) + '.';
                    return;
                }

                message.textContent = 'Durée : ' + duration + ' jour(s). ' + (result.has_calendar_periods
                    ? 'Les périodes du calendrier importé et les salles réservées sont écartées.'
                    : 'Le calendrier universitaire est vide. Vérifiez ces dates avant de les utiliser.');
                for (const slot of result.suggestions) {
                    const row = element('li');
                    const detail = element('div');
                    const range = slot.starts_on === slot.ends_on ? date(slot.starts_on)
                        : date(slot.starts_on) + ' → ' + date(slot.ends_on);
                    detail.append(
                        element('strong', '', range),
                        element('p', '', slot.room ? slot.room + ' · ' + slot.capacity + ' places' : 'En ligne'),
                        element('small', '', slot.faculty_events
                            ? slot.faculty_events + ' manifestation(s) simultanée(s) dans la faculté'
                            : 'Aucun chevauchement dans la faculté')
                    );
                    if (slot.campus_events) {
                        detail.append(element('small', '', ' · ' + slot.campus_events + ' événement(s) publié(s) aux mêmes dates'));
                    }
                    const use = element('button', 'btn-secondary', 'Utiliser ce créneau');
                    use.type = 'button';
                    use.setAttribute('aria-label', 'Utiliser le créneau du ' + range + (slot.room ? ', ' + slot.room : ''));
                    use.addEventListener('click', () => {
                        start.value = slot.starts_on;
                        end.value = slot.ends_on;
                        if (slot.room) $('location').value = slot.room;
                        validate(start);
                        validate(end);
                        if (slot.room) validate($('location'));
                        message.textContent = 'Créneau appliqué au formulaire. Vous pouvez encore modifier les dates et le lieu.';
                        list.hidden = true;
                        start.focus();
                    });
                    row.append(detail, use);
                    list.append(row);
                }
                list.hidden = false;
            } catch (error) {
                if (request === requestNumber) message.textContent = error.message;
            } finally {
                if (request === requestNumber) trigger.disabled = false;
            }
        }

        trigger.addEventListener('click', refresh);
        for (const id of ['eventType', 'eventScope', 'eventFormat', 'capacity', 'startDate', 'endDate',
            'callDeadline', 'reviewDeadline', 'authorRegistrationDeadline']) {
            $(id).addEventListener('change', refresh);
        }
        if ($('eventScope').value) refresh();
    }

    function budgetItemEditor(budgetItems, onChange) {
        function readBudgetItems() {
            return [...budgetItems.children].map(row => ({
                label: row.querySelector('[name="budget-label"]').value.trim(),
                amount: Number(row.querySelector('[name="budget-amount"]').value),
                policy: row.querySelector('[name="budget-policy"]').value
            }));
        }
        function addBudgetItem(item = {}) {
            const row = element('div', 'budget-item-row');
            const label = element('label', '', 'Poste');
            const amountLabel = element('label', '', 'Montant (DA)');
            const policyLabel = element('label', '', 'Traitement');
            const name = element('input');
            const amount = element('input');
            const policy = element('select');
            const remove = element('button', 'btn-secondary budget-remove', 'Retirer le poste');
            name.name = 'budget-label';
            name.maxLength = 150;
            name.required = true;
            name.value = item.label || '';
            amount.name = 'budget-amount';
            amount.type = 'number';
            amount.min = '0';
            amount.max = '999999999';
            amount.step = '0.01';
            amount.required = true;
            amount.value = item.amount ?? '';
            amount.addEventListener('input', onChange);
            policy.name = 'budget-policy';
            policy.add(new Option('Essentiel', 'essential'));
            policy.add(new Option('Négociable', 'comparable'));
            policy.add(new Option('Facultatif', 'optional'));
            policy.value = ['essential', 'comparable', 'optional'].includes(item.policy) ? item.policy : 'essential';
            remove.type = 'button';
            remove.addEventListener('click', () => {
                row.remove();
                onChange();
            });
            label.append(name);
            amountLabel.append(amount);
            policyLabel.append(policy);
            row.append(label, amountLabel, policyLabel, remove);
            budgetItems.append(row);
            onChange();
        }
        return { readBudgetItems, addBudgetItem };
    }

    function buildBudgetReview(event, allocationInput) {
        const section = $('budgetReviewTemplate').content.firstElementChild.cloneNode(true);
        const compare = section.querySelector('#optimizeBudget');
        const feedback = section.querySelector('#budgetOptimizerStatus');
        const results = section.querySelector('#budgetOptimizerResult');
        const summary = section.querySelector('#budgetOptimizerSummary');
        const changes = section.querySelector('#budgetOptimizerChanges');
        const apply = section.querySelector('#applyOptimizedBudget');
        const pie = section.querySelector('#budgetPie');
        const legend = section.querySelector('#budgetLegend');
        const breakdown = section.querySelector('#budgetBreakdown');
        const colors = ['#70aadb', '#b29ad9', '#71bdab', '#e5be66', '#da9988', '#8eabd4', '#ba92bb'];
        let proposal;

        const budgetItems = section.querySelector('#reviewBudgetItems');
        const add = section.querySelector('#addBudgetItem');
        function updateReviewItems() {
            const count = budgetItems.childElementCount;
            add.disabled = count >= 50;
            compare.disabled = count === 0;
            results.hidden = true;
            apply.hidden = true;
            feedback.textContent = count ? '' : 'Ajoutez un poste budgétaire pour lancer la comparaison.';
        }
        const { readBudgetItems, addBudgetItem } = budgetItemEditor(budgetItems, updateReviewItems);
        for (const item of event.budget_items || []) addBudgetItem(item);
        add.addEventListener('click', () => addBudgetItem());
        budgetItems.addEventListener('input', updateReviewItems);
        updateReviewItems();

        compare.addEventListener('click', async () => {
            if ([...budgetItems.querySelectorAll('input')].some(input => !input.reportValidity())) return;
            const controls = [...budgetItems.querySelectorAll('input, select, button'), add];
            controls.forEach(control => control.disabled = true);
            compare.disabled = true;
            results.hidden = true;
            apply.hidden = true;
            feedback.textContent = 'Comparaison avec les budgets précédents…';
            try {
                const data = await apiFetch('/api/events/budget-optimization', {
                    method: 'POST',
                    body: JSON.stringify({ event_id: event.id, budget_items: readBudgetItems() })
                });
                proposal = data;
                summary.replaceChildren(...[
                    ['Budget proposé', money(data.original)],
                    ['Budget optimisé', money(data.optimized)],
                    ['Économies', money(data.saving) + ' · ' + Number(data.saving_percent).toLocaleString('fr-DZ') + ' %']
                ].map(([label, value]) => {
                    const metric = element('div');
                    metric.append(element('span', '', label), element('strong', '', value));
                    return metric;
                }));

                changes.replaceChildren(...data.items.filter(item => item.recommendation !== 'keep').map(item => {
                    const row = element('li');
                    const excluded = item.recommendation === 'exclude';
                    row.append(
                        element('strong', '', (excluded ? 'Retirer : ' : 'Renégocier : ') + item.label),
                        element('p', '', excluded
                            ? money(item.amount) + ' économisés · Poste facultatif.'
                            : money(item.amount) + ' → ' + money(item.optimized_amount) +
                                ' · Médiane de ' + item.samples + ' budgets.')
                    );
                    return row;
                }));

                const total = Number(data.optimized);
                let cumulative = 0;
                legend.replaceChildren();
                const stops = data.items.filter(item => Number(item.optimized_amount) > 0).map((item, index) => {
                    const amount = Number(item.optimized_amount);
                    const start = 100 * cumulative / total;
                    cumulative += amount;
                    const color = colors[index % colors.length];
                    const entry = element('li');
                    const swatch = element('span', 'budget-swatch');
                    swatch.style.backgroundColor = color;
                    swatch.setAttribute('aria-hidden', 'true');
                    entry.append(swatch, element('span', '', item.label + ' · ' + money(amount) + ' · ' +
                        (100 * amount / total).toLocaleString('fr-DZ', { maximumFractionDigits: 1 }) + ' %'));
                    legend.append(entry);
                    return color + ' ' + start + '% ' + (100 * cumulative / total) + '%';
                });
                breakdown.hidden = !stops.length;
                if (stops.length) pie.style.background = 'conic-gradient(' + stops.join(', ') + ')';

                feedback.textContent = data.past_events
                    ? data.past_events + ' manifestation(s) comparable(s). Vérifiez l’équivalence des prestations.'
                    : 'Aucun budget historique comparable. Seuls les postes facultatifs peuvent être retirés.';
                apply.hidden = !Number(data.saving);
                results.hidden = false;
            } catch (error) {
                feedback.textContent = error.message;
            } finally {
                controls.forEach(control => control.disabled = false);
                add.disabled = budgetItems.childElementCount >= 50;
                compare.disabled = false;
            }
        });

        apply.addEventListener('click', () => {
            allocationInput.value = proposal.optimized;
            feedback.textContent = 'Montant retenu pour cette décision. Il sera enregistré à la validation.';
            allocationInput.focus();
        });

        return section;
    }

    async function initForm() {

        const form = $('eventForm');

        if (!form) return;

        function showFormError(value, field) {
            message(value);
            $('pageMessage').scrollIntoView({ block: 'center' });
            field?.focus({ preventScroll: true });
        }

        $('organizer').value =
            user.full_name || user.email;

        $('entity').value =
            'Attribuée automatiquement selon votre compte';

        const typeSelect = $('eventType');
        const [reference, rooms] = await Promise.allSettled([
            apiFetch('/api/events/reference'),
            apiFetch('/api/events/rooms' + (eventId ? '?event_id=' + encodeURIComponent(eventId) : ''))
        ]);
        if (rooms.status === 'fulfilled' && Array.isArray(rooms.value)) {
            $('eventRooms').replaceChildren(...rooms.value.map(room => new Option(room.name)));
        }
        if (reference.status === 'fulfilled' && reference.value) {
            Object.assign(minimumDays, reference.value.minimum_days);
            if (reference.value.types?.length) {
                typeSelect.replaceChildren(new Option('Sélectionnez un type', ''));
                for (const { code, label, scopes: allowed } of reference.value.types) {
                    types[code] = label;
                    typeScopes[code] = allowed;
                    typeSelect.add(new Option(label, code));
                }
            }
        }

        const budgetItems = $('budgetItems');
        const { readBudgetItems, addBudgetItem } = budgetItemEditor(budgetItems, updateBudget);
        function updateBudget() {
            const amounts = [...budgetItems.querySelectorAll('[name="budget-amount"]')];
            $('budget').readOnly = amounts.length > 0;
            if (amounts.length) {
                $('budget').value = (amounts.reduce((sum, input) =>
                    sum + Math.round(Number(input.value) * 100), 0) / 100).toFixed(2);
            }
        }

        if (eventId) {

            const dossier = await getDossier();
            const event = dossier.event;

            if (event.organizer_id !== user.id) {
                throw new Error(
                    'Ce dossier ne peut pas être modifié.'
                );
            }

            if (!['draft', 'rejected'].includes(event.status)) {
                location.replace('validation.html?id=' + encodeURIComponent(eventId));
                return;
            }

            for (const [id, key] of Object.entries(fields)) {

                if (!$(id) || id === 'eventScope') continue;

                $(id).value = event[key] ?? '';
            }

            $('entity').value = event.entity || '';
            for (const item of event.budget_items || []) addBudgetItem(item);

            updateScopes(event.scope);

            text(
                'draftStatus',
                labels[event.status]
            );

        } else {

            updateScopes();

        }

        typeSelect.addEventListener('change', () => {
            updateScopes();
        });

        $('eventScope').addEventListener('change', () => {
            updateMinimumDelay();
            validateScope();
        });
        initEventSuggestions();

        for (const id of Object.keys(fields)) {

            if (!$(id) || id === 'eventScope') continue;

            $(id).addEventListener('input', () => {
                validate($(id));
            });
        }

        async function persist(submit) {

            if (busy) return;

            const requiredForDraft = [
                'eventType',
                'eventScope',
                'eventFormat',
                'eventTitle',
                'startDate',
                'endDate',
                'location'
            ];

            const valid = Object.keys(fields)
                .map(id => validate(
                    $(id),
                    submit
                        ? $(id).required
                        : requiredForDraft.includes(id)
                ))
                .every(Boolean);

            if (!valid) {
                const field = form.querySelector('.invalid');
                const label = field?.labels?.[0]?.textContent.trim().replace(/\s*\*$/, '');
                const detail = field && !field.value.trim()
                    ? 'Ce champ est obligatoire.'
                    : field?.validationMessage || 'Vérifiez la valeur renseignée.';
                showFormError(label ? label + ' : ' + detail : detail, field);
                return;
            }

            const start = $('startDate').value;
            const end = $('endDate').value;
            const call = $('callDeadline').value;
            const callOpens = $('callOpensOn').value;
            const review = $('reviewDeadline').value;

            const authorDeadline =
                $('authorRegistrationDeadline').value;

            const scope = $('eventScope').value;

            if (end < start) {
                showFormError('La date de fin doit être égale ou postérieure à la date de début.', $('endDate'));
                return;
            }

            if (
                (call && call > start) ||
                (callOpens && (callOpens > start || (call && callOpens > call))) ||
                (review && review > start) ||
                (call && review && review < call) ||
                (authorDeadline && authorDeadline >= start) ||
                (
                    review &&
                    authorDeadline &&
                    authorDeadline < review
                )
            ) {
                showFormError('Vérifiez l’ordre des dates : ouverture des soumissions, clôture, évaluation, inscription des auteurs, puis début de la manifestation.');
                return;
            }

            if (
                submit &&
                daysBetween(today(), start) < minimumDays[scope]
            ) {
                const earliest = new Date(Date.parse(today() + 'T00:00:00Z') + minimumDays[scope] * 86400000)
                    .toISOString().slice(0, 10);
                showFormError('Délai minimum de dépôt : ' + minimumDays[scope] +
                    ' jours. Date de début au plus tôt : ' + date(earliest) + '.', $('startDate'));

                return;
            }

            const payload = {};

            for (const [id, key] of Object.entries(fields)) {
                payload[key] = $(id).value.trim() || null;
            }
            const budgetEntries = [...budgetItems.children];
            if (budgetEntries.some(row => [...row.querySelectorAll('input')].some(input => !input.reportValidity()))) {
                return;
            }
            payload.budget_items = readBudgetItems();

            for (const key of [
                'budget_forecast',
                'capacity'
            ]) {
                if (payload[key] !== null) {
                    payload[key] = Number(payload[key]);
                }
            }

            busy = true;
            let draftSaved = false;
            message(submit ? 'Enregistrement et transmission du dossier…' : 'Enregistrement du brouillon…');

            const buttons = form.querySelectorAll('button');

            buttons.forEach(b => b.disabled = true);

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
                draftSaved = true;

                history.replaceState(
                    null,
                    '',
                    'create-event.html?id=' +
                    encodeURIComponent(eventId)
                );

                text('draftStatus', 'Brouillon enregistré');

                if (submit) {

                    await apiFetch(
                        '/api/events/' +
                        encodeURIComponent(eventId) +
                        '/submit',
                        { method: 'POST' }
                    );

                    go('validation.html', eventId);

                } else {

                    const dossier = await getDossier();
                    message(['Brouillon enregistré.', ...warningMessages(dossier)].join(' '));
                    $('entity').value =
                        dossier.event.entity || '';
                }

            } catch (error) {

                const prefix = draftSaved
                    ? (submit ? 'Brouillon enregistré. Envoi refusé : ' : 'Brouillon enregistré. Suivi indisponible : ')
                    : 'Enregistrement impossible : ';
                showFormError(prefix + error.message);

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
        message('');
        $('saveDraftBtn').disabled = false;
        $('submitEventBtn').disabled = false;
    }


    // =========================================
    // VALIDATOR DASHBOARD
    // =========================================

    function renderDeanFacultyEvents(facultyEvents, events, count) {
        const statusNames = {
            pending_N2: 'À valider',
            pending_N1: 'Au département',
            pending_N4: 'Au laboratoire',
            pending_N3: 'Au rectorat',
            draft: 'Brouillons',
            published: 'Publiées',
            completed: 'Terminées',
            rejected: 'Refusées'
        };
        const entityNames = new Map(events.map(event => [event.id, event.entity]));
        const filters = $('deanStatusFilters');
        const list = $('deanFacultyList');
        const totals = new Map();
        for (const event of facultyEvents) {
            totals.set(event.status, (totals.get(event.status) || 0) + 1);
        }

        function render(status) {
            const visible = status === 'all' ? facultyEvents : facultyEvents.filter(event => event.status === status);
            text('deanEventsStatus', visible.length ? '' : 'Aucune manifestation à afficher.');
            list.replaceChildren(...visible.map(event => {
                const row = element('li', 'dean-queue-item dean-faculty-item');
                const description = element('div', 'dean-queue-details');
                description.append(element('h3', '', event.title));
                description.append(element('p', '', [entityNames.get(event.id), dates(event)].filter(Boolean).join(' · ')));

                const statusLabel = statusNames[event.status] || labels[event.status] || event.status;
                const chip = element('span', 'dean-status-badge', statusLabel);
                chip.dataset.status = event.status;
                description.append(chip);

                const metrics = element('dl', 'dean-event-metrics');
                const attendance = element('div');
                attendance.append(element('dt', '', 'Inscrits'), element('dd', '', count.format(event.registered ?? 0)));
                const budget = element('div');
                budget.append(element('dt', '', 'Budget prévu'), element('dd', '', money(event.budget_forecast)));
                metrics.append(attendance, budget);
                row.append(description, metrics, makeLink('validation.html', event.id, 'Voir le dossier'));
                return row;
            }));
        }

        const options = [['all', 'Toutes', facultyEvents.length],
            ...Object.entries(statusNames).flatMap(([status, label]) =>
                totals.has(status) ? [[status, label, totals.get(status)]] : []
            )];
        filters.replaceChildren(...options.map(([status, label, total]) => {
            const button = element('button', 'dean-status-filter');
            button.type = 'button';
            button.dataset.status = status;
            button.setAttribute('aria-controls', 'deanFacultyList');
            button.setAttribute('aria-pressed', String(status === 'all'));
            button.setAttribute('aria-label', `${label} : ${count.format(total)} manifestation(s)`);
            button.append(
                element('span', 'dean-chart-label', label),
                element('strong', 'dean-chart-count', count.format(total))
            );
            if (status !== 'all') {
                const track = element('span', 'dean-chart-track');
                const bar = element('span', 'dean-chart-bar');
                track.setAttribute('aria-hidden', 'true');
                bar.style.setProperty('--dean-status-share', `${100 * total / facultyEvents.length}%`);
                track.append(bar);
                button.append(track);
            }
            button.addEventListener('click', () => {
                for (const filter of filters.children) filter.setAttribute('aria-pressed', String(filter === button));
                render(status);
            });
            return button;
        }));
        $('deanStatusChart').hidden = !facultyEvents.length;
        render('all');
        $('deanFacultyEvents').hidden = false;
    }

    function renderDeanDashboard(report, events) {
        const faculty = report.faculties[0];
        const facultyEvents = report.events.filter(event => deanFacultyEvents.has(event.id));
        const pending = events.filter(event => canReviewLevel(event, 'N2')).sort((a, b) =>
            (a.start_date || '9999-12-31').localeCompare(b.start_date || '9999-12-31') ||
            a.title.localeCompare(b.title, 'fr')
        );
        const count = new Intl.NumberFormat('fr-DZ');
        if (faculty) {
            text('deanFaculty', faculty.name);
            $('deanFaculty').hidden = false;
        }
        text('deanPendingCount', count.format(pending.length));
        text('deanPublishedCount', count.format(facultyEvents.filter(event => event.status === 'published').length));
        text('deanEventCount', count.format(facultyEvents.length));
        text('deanRegistrationCount', count.format(facultyEvents.reduce((total, event) =>
            total + (Number(event.registered) || 0), 0)));
        const budgets = facultyEvents.map(event => event.budget_forecast)
            .filter(value => value != null).map(Number).filter(Number.isFinite);
        text('deanBudgetTotal', budgets.length ? money(budgets.reduce((total, value) => total + value, 0)) : '—');

        const list = $('deanQueueList');
        list.replaceChildren(...pending.map(event => {
            const item = element('li', 'dean-queue-item');
            const details = element('div', 'dean-queue-details');
            details.append(element('h3', '', event.title));
            details.append(element('p', '', [event.entity, dates(event), event.location].filter(Boolean).join(' · ')));
            const link = makeLink('validation.html', event.id, 'Examiner');
            link.setAttribute('aria-label', 'Examiner : ' + event.title);
            item.append(details);
            if (event.budget_forecast != null) {
                const budget = element('dl', 'dean-queue-budget');
                budget.append(element('dt', '', 'Budget prévu'), element('dd', '', money(event.budget_forecast)));
                item.append(budget);
            }
            const actions = element('div', 'dean-budget-actions');
            actions.append(link);
            actions.append(budgetReviewLink(event));
            item.append(actions);
            return item;
        }));
        list.hidden = !pending.length;
        text('deanQueueStatus', pending.length ? '' : 'Aucune demande en attente de validation.');
        renderDeanFacultyEvents(facultyEvents, events, count);
    }

    async function renderRectorDashboard() {
        const queue = $('rectorValidationQueue');
        const count = new Intl.NumberFormat('fr-DZ');
        const loadQueue = apiFetch('/api/events').then(events => {
            const pending = events.filter(event => canReviewLevel(event, 'N3'));
            text('rectorPendingCount', count.format(pending.length));
            return renderQueue(events, null, queue);
        }).catch(() => {
            queue.querySelector('[role="status"]').textContent = 'Les dossiers sont indisponibles.';
        });

        const loadReport = apiFetch('/api/events/dashboard').then(({ events }) => {
            text('rectorPublishedCount', count.format(events.filter(event => event.status === 'published').length));
            text('rectorEventCount', count.format(events.length));
            text('rectorRegistrationCount', count.format(events.reduce((total, event) =>
                total + (Number(event.registered) || 0), 0)));
            const budgets = events.map(event => event.budget_forecast)
                .filter(value => value != null).map(Number).filter(Number.isFinite);
            if (budgets.length) {
                text('rectorBudgetTotal', money(budgets.reduce((total, value) => total + value, 0)));
            }
        }).catch(() => {
            text('rectorReportStatus', 'Les indicateurs universitaires sont indisponibles.');
        });

        await Promise.all([loadQueue, loadReport]);
    }

    async function renderQueue(items = null, parent = null, existingQueue = null) {

        const level = levels[user.role];

        if (!level) return;

        const container =
            parent ||
            document.querySelector('.workflow-body') ||
            document.querySelector('main');

        if (!container) return;

        const queue = existingQueue || element(
            'section',
            'dossier-card request-queue'
        );

        queue.setAttribute('aria-live', 'polite');

        queue.textContent = 'Chargement des dossiers…';

        queue.hidden = false;

        if (!existingQueue) {
            const footer = container.querySelector('.site-footer');
            if (footer && footer.parentElement === container) {
                container.insertBefore(queue, footer);
            } else {
                container.appendChild(queue);
            }
        }

        try {

            const events = items || await apiFetch('/api/events');

            const pending = events.filter(
                event => canReviewLevel(event, level)
            );
            const queueTitle = existingQueue
                ? 'Dossiers en attente'
                : `Dossiers en attente — ${level}`;

            queue.replaceChildren();

            const heading = element('h2', '', `${queueTitle} (${pending.length})`);
            if (existingQueue) heading.id = existingQueue.getAttribute('aria-labelledby');
            queue.append(heading);
            if (!existingQueue) {
                queue.append(makeLink(
                    'create-event.html',
                    null,
                    'Nouvelle manifestation'
                ));
            }

            if (!pending.length) {

                queue.appendChild(
                    element(
                        'p',
                        'queue-empty',
                        'Aucune demande en attente de validation.'
                    )
                );
            }

            for (const event of pending) {

                const card = eventCard(
                    event,
                    'Examiner le dossier',
                    'validation.html',
                    existingQueue ? 'En attente de validation' : undefined
                );
                if (level === 'N3') {
                    const actions = element('div', 'review-budget-actions');
                    actions.append(card.lastElementChild, budgetReviewLink(event));
                    card.append(actions);
                }
                queue.append(card);
            }

        } catch (error) {

            queue.textContent = error.message;
        }
    }


    // =========================================
    // EVENT DOSSIER
    // =========================================

    function dossierRow(container, label, value) {

        const row = element('div', 'dossier-row');

        row.append(
            element('span', 'dossier-label', label),
            element('span', 'dossier-value', value ?? '—')
        );

        container.appendChild(row);
    }

    function finalBudgetValidation(dossier) {
        const { event, validations = [] } = dossier;
        if (!['published', 'completed'].includes(event.status)) return null;
        const levels = ['N3', 'N2', 'N4', 'N1'];
        return levels.flatMap(level => validations.filter(validation => validation.level === level))
            .find(validation => validation.decision === 'approved' && validation.resources_allocated != null &&
                validation.budget_code && (!event.budget_code || validation.budget_code === event.budget_code));
    }

    function renderDossier(dossier) {

        const event = dossier.event;
        const finalBudget = finalBudgetValidation(dossier)?.resources_allocated;
        const showProposal = event.organizer_id !== user.id || canReviewLevel(event, levels[user.role]);
        const showFinal = !showProposal || finalBudget != null;

        text('validationEventTitle', event.title);
        text('validationEventDate', dates(event));

        text(
            'validationEventBudget',
            money(showFinal ? finalBudget : event.budget_forecast)
        );
        text('validationEventBudgetLabel', showFinal ? 'Budget final' : 'Budget prévisionnel');

        text(
            'organizerWorkflowStatus',
            labels[event.status]
        );

        const container =
            document.querySelector('.workflow-body') ||
            document.querySelector('main');

        if (!container) return;

        const card = element('section', 'dossier-card');

        card.appendChild(
            element('h2', '', 'Dossier de manifestation')
        );

        const values = [
            ['Titre', event.title],
            ['Type', types[event.type] || event.type],
            ['Portée', scopes[event.scope]],
            ['Format', formats[event.format]],
            ['Entité organisatrice', event.entity],
            ['Dates', dates(event)],
            ['Lieu', event.location],
            ['Objectifs', event.objectives],
            ['Capacité', event.capacity],
            ['Ouverture de l’appel', date(event.call_opens_on)],
            ['Soumission', date(event.call_deadline)],
            ['Évaluation', date(event.review_deadline)],
            [
                'Inscription des auteurs',
                date(event.author_registration_deadline)
            ],
            ['Programme', event.program],
            ['Statut', labels[event.status]]
        ];

        for (const [label, value] of values) {
            dossierRow(card, label, value);
        }
        if (showProposal) {
            dossierRow(card, 'Budget prévisionnel', money(event.budget_forecast));
            for (const item of event.budget_items || []) {
                dossierRow(card, item.label, money(item.amount));
            }
        }
        for (const warning of warningMessages(dossier)) {
            dossierRow(card, 'Avertissement', warning);
        }

        const footer = container.querySelector('.site-footer');

        if (footer && footer.parentElement === container) {
            container.insertBefore(card, footer);
        } else {
            container.appendChild(card);
        }

        return card;
    }


    // =========================================
    // VALIDATION TRACKING
    // =========================================

    function renderTracking(dossier, container) {

        const event = dossier.event;

        const validations = dossier.validations || [];

        const order = ['N1', 'N4', 'N2', 'N3'];

        const sorted = [...validations].sort(
            (a, b) =>
                order.indexOf(a.level) -
                order.indexOf(b.level)
        );

        document.querySelectorAll('.stepper')
            .forEach(el => el.hidden = true);

        document.querySelectorAll(
            '[data-action="showN2Page"], ' +
            '[data-action="showN3Page"]'
        ).forEach(el => el.remove());

        const tracking = element('section', 'dossier-card');

        tracking.appendChild(
            element('h2', '', 'Circuit de validation')
        );

        if (!sorted.length) {

            tracking.appendChild(
                element(
                    'p',
                    '',
                    'Le dossier ne possède pas encore de circuit.'
                )
            );
        }

        for (const validation of sorted) {

            let status = 'À venir';

            if (validation.decision === 'approved') {
                status = '✓ Validé';
            } else if (validation.decision === 'rejected') {
                status = '✕ Refusé';
            } else if (
                event.status === 'pending_' + validation.level
            ) {
                status = 'En attente';
            }

            dossierRow(
                tracking,
                validation.level,
                status
            );

            if (validation.opinion) {

                tracking.appendChild(
                    element(
                        'p',
                        'event-info',
                        validation.opinion
                    )
                );
            }
        }

        const final = finalBudgetValidation(dossier);

        if (final) {

            dossierRow(
                tracking,
                'Budget final',
                money(final.resources_allocated)
            );

            dossierRow(
                tracking,
                'Code budgétaire',
                final.budget_code
            );
        }

        tracking.appendChild(
            element('h3', '', 'Historique des validations')
        );

        const historyList = element('ul');

        for (const item of dossier.history || []) {

            historyList.appendChild(
                element(
                    'li',
                    '',
                    new Date(item.created_at)
                        .toLocaleString('fr-DZ', {
                            timeZone: 'Africa/Algiers'
                        }) +
                    ' — ' +
                    (labels[item.new_status] || item.new_status) +
                    (item.comment ? ' : ' + item.comment : '')
                )
            );
        }

        tracking.appendChild(historyList);

        const edit = document.querySelector(
            '[data-action="showEventPage"]'
        );

        if (edit) {

            edit.hidden =
                event.organizer_id !== user.id ||
                !['draft', 'rejected'].includes(event.status);
        }

        if (event.status === 'published') {

            const link = element(
                'a',
                'propose-btn',
                'Consulter la manifestation publique'
            );

            link.href =
                '/submissions/event-details.html?id=' +
                encodeURIComponent(event.id);

            tracking.appendChild(link);
        }

        if (user.role === 'dean' && deanFacultyEvents.has(event.id) && event.status !== 'draft') {
            tracking.appendChild(makeLink('committee.html', event.id, 'Consulter le comité scientifique'));
        }

        container.appendChild(tracking);
    }


    // =========================================
    // N1 / N4 / N2 / N3 DECISIONS
    // =========================================

    function initDecision(dossier, container) {

        const level = levels[user.role];

        const event = dossier.event;

        if (!level || !canReviewLevel(event, level)) {
            return;
        }

        const order = ['N1', 'N4', 'N2', 'N3'];

        const validations = [...(dossier.validations || [])]
            .sort(
                (a, b) =>
                    order.indexOf(a.level) -
                    order.indexOf(b.level)
            );

        const finalLevel =
            validations[validations.length - 1]?.level;

        const isFinal = finalLevel === level;

        const panel = element('section', 'decision-card');

        panel.appendChild(
            element('h2', '', {
                N4: 'Avis du laboratoire',
                N2: 'Décision de la faculté'
            }[level] || 'Décision ' + level)
        );

        const opinionLabel = element(
            'label',
            '',
            'Avis motivé *'
        );

        opinionLabel.htmlFor = 'validationOpinion';

        const opinion = document.createElement('textarea');

        opinion.id = 'validationOpinion';
        opinion.rows = 5;
        opinion.required = true;

        opinion.placeholder =
            'Expliquez votre décision...';

        panel.append(opinionLabel, opinion);

        let budget = null;
        let code = null;
        const canOptimizeBudget = level === 'N2' || level === 'N3';

        if (isFinal || canOptimizeBudget) {
            const recommendation = level === 'N3'
                ? validations.find(row => row.level === 'N2' && row.decision === 'approved')?.resources_allocated
                : null;

            const budgetLabel = element(
                'label',
                '',
                isFinal ? 'Budget final (DA)' : 'Budget recommandé (DA)'
            );

            budgetLabel.htmlFor = 'validationBudget';

            budget = document.createElement('input');

            budget.id = 'validationBudget';
            budget.type = 'number';
            budget.min = '0';
            budget.step = '0.01';

            budget.value = isFinal ? recommendation ?? event.budget_forecast ?? '' : '';

            if (recommendation != null) {
                panel.append(element('p', 'event-info', 'Budget recommandé par la faculté : ' + money(recommendation)));
            }
            if (canOptimizeBudget) {
                panel.append(buildBudgetReview(event, budget));
            }
            panel.append(budgetLabel, budget);
        }

        if (isFinal) {
            const codeLabel = element(
                'label',
                '',
                'Code budgétaire'
            );

            codeLabel.htmlFor = 'validationBudgetCode';

            code = document.createElement('input');

            code.id = 'validationBudgetCode';
            code.type = 'text';
            code.placeholder = 'Ex. UBMA-2027-001';

            panel.append(codeLabel, code);
        }

        const actions = element('div', 'decision-buttons');

        const approve = element(
            'button',
            'budget-button',
            isFinal
                ? '✓ Valider et publier'
                : '✓ Approuver et transmettre'
        );

        const reject = element(
            'button',
            'reject-button',
            '✕ Refuser le dossier'
        );

        approve.type = 'button';
        reject.type = 'button';

        const feedback = element('p');

        feedback.setAttribute('role', 'status');

        actions.append(approve, reject);

        panel.append(actions, feedback);

        container.appendChild(panel);

        if (location.hash === '#budgetReview') $('budgetReview')?.scrollIntoView();

        async function decide(approved) {

            if (busy) return;

            const reason = opinion.value.trim();

            if (!reason) {

                feedback.textContent =
                    'Veuillez saisir un avis motivé.';

                opinion.focus();

                return;
            }

            const payload = {
                decision: approved ? 'approved' : 'rejected',
                opinion: reason
            };

            if (approved && isFinal && (!budget.value || !code.value.trim())) {
                feedback.textContent = 'Budget final et code budgétaire obligatoires.';
                return;
            }
            if (approved && budget?.value) {
                if (!budget.checkValidity() || !Number.isFinite(budget.valueAsNumber)) {
                    feedback.textContent = 'Indiquez un montant budgétaire valide.';
                    budget.focus();
                    return;
                }
                payload.resources_allocated = budget.valueAsNumber;
            }
            if (approved && isFinal) {
                payload.budget_code = code.value.trim();
            }

            busy = true;

            approve.disabled = true;
            reject.disabled = true;

            try {

                await apiFetch(
                    '/api/events/' +
                    encodeURIComponent(eventId) +
                    '/validate',
                    {
                        method: 'POST',
                        body: JSON.stringify(payload)
                    }
                );

                go(dashboard());

            } catch (error) {

                feedback.textContent = error.message;

            } finally {

                busy = false;

                approve.disabled = false;
                reject.disabled = false;
            }
        }

        approve.addEventListener(
            'click',
            () => decide(true)
        );

        reject.addEventListener(
            'click',
            () => decide(false)
        );
    }


    // =========================================
    // NAVIGATION
    // =========================================

    function initNavigation() {

        document.querySelectorAll('[data-action]')
            .forEach(button => {

                const action = button.dataset.action;

                if (
                    action === 'showDashboard' ||
                    action === 'showValidationPage'
                ) {

                    button.addEventListener('click', event => {

                        event.preventDefault();

                        go(dashboard());
                    });
                }

                if (action === 'showEventPage') {

                    button.addEventListener('click', event => {

                        event.preventDefault();

                        go('create-event.html', eventId);
                    });
                }
            });

        document.querySelectorAll(
            '.sidebar a[href="organizer.html"]'
        ).forEach(link => {
            link.href = dashboard();
        });
    }


    // =========================================
    // APPLICATION INITIALIZATION
    // =========================================

    try {

        document.querySelectorAll('.validation-main')
            .forEach(panel => panel.hidden = true);

        await loadAuth();

        user = await requireAuth();

        if (!user) return;

        const allowedRoles = Object.keys(roles);

        const permissions = {
            organizer: allowedRoles,
            'create-event': allowedRoles,
            dean: ['dean'],
            rector: ['rectorat'],
            validation: allowedRoles
        };

        if (!permissions[page]?.includes(user.role)) {

            document.body.textContent =
                'Accès non autorisé.';

            return;
        }

        updateHeader();
        initNavigation();

        if (eventId && (page === 'dean' || page === 'rector')) {
            location.replace('validation.html?id=' + encodeURIComponent(eventId) + location.hash);
            return;
        }

        if (user.role === 'dean' && (page === 'dean' || page === 'validation' || page === 'organizer')) {
            const [report, items] = await Promise.all([
                apiFetch('/api/events/dashboard'),
                page === 'dean' && !eventId ? apiFetch('/api/events') : null
            ]);
            const faculties = new Set(report.faculties.map(faculty => faculty.id));
            deanFacultyEvents = new Set(
                report.events.filter(event => faculties.has(event.faculty_id)).map(event => event.id)
            );
            if (page === 'dean' && !eventId) {
                renderDeanDashboard(report, items);
                return;
            }
        }

        if (page === 'organizer') {

            await renderList();

        } else if (page === 'create-event') {

            await initForm();

        } else if (
            page === 'rector' && !eventId
        ) {

            await renderRectorDashboard();

        } else {

            if (!eventId) {

                go(dashboard());

                return;
            }

            const dossier = await getDossier();

            const container = renderDossier(dossier);

            if (!container) {
                throw new Error(
                    'Impossible de charger le dossier.'
                );
            }

            renderTracking(dossier, container);

            initDecision(dossier, container);
        }

    } catch (error) {

        console.error(error);

        document.querySelectorAll(
            'form input, form select, form textarea, form button'
        ).forEach(el => el.disabled = true);

        message(error.message);
        if (page === 'dean' && !eventId) text('deanQueueStatus', 'Dossiers indisponibles.');
    }

})();
