'use strict';

(() => {

    const API = '/api/participation';

    const $ = id => document.getElementById(id);

    let events = [];

    let tariffs = [];

    let selectedEvent = null;

    let busy = false;

    let loading = false;


    // =========================================
    // COMMON HELPERS
    // =========================================

    function setText(id, value) {

        const element = $(id);

        if (element) {
            element.textContent = value ?? '—';
        }

    }

    function show(id, visible = true) {

        const element = $(id);

        if (element) {
            element.hidden = !visible;
        }

    }

    function disable(id, disabled = true) {

        const element = $(id);

        if (element) {
            element.disabled = disabled;
        }

    }

    function notice(id, message = '', type = '') {

        const element = $(id);

        if (!element) return;

        element.textContent = message;

        element.classList.remove('error', 'success');

        if (type) {
            element.classList.add(type);
        }

        element.hidden = !message;

    }

    function categoryLabel(category) {

        const labels = {
            presenter: 'Communicant',
            listener: 'Auditeur',
            student: 'Étudiant',
            invited: 'Invité',
            volunteer: 'Bénévole'
        };

        return labels[category] || category || '—';

    }

    function modeLabel(mode) {

        const labels = {
            in_person: 'Présentiel',
            online: 'En ligne',
            hybrid: 'Hybride'
        };

        return labels[mode] || mode || '—';

    }

    function statusLabel(status) {

        const labels = {
            draft: 'Brouillon',
            pending_N1: 'En attente du département',
            pending_N4: 'En attente du laboratoire',
            pending_N2: 'En attente du décanat',
            pending_N3: 'En attente du rectorat',
            published: 'Publiée',
            rejected: 'Rejetée',
            completed: 'Terminée'
        };

        return labels[status] || status || '—';

    }

    function formatDate(value) {

        if (!value) return '—';

        const date = new Date(value);

        if (Number.isNaN(date.getTime())) {
            return '—';
        }

        return date.toLocaleDateString('fr-FR', {
            day: '2-digit',
            month: 'long',
            year: 'numeric',
            timeZone: 'Africa/Algiers'
        });

    }

    function dateRange(start, end) {

        if (!start) return '—';

        if (!end || start === end) {
            return formatDate(start);
        }

        return `${formatDate(start)} — ${formatDate(end)}`;

    }

    function money(value) {

        const amount = Number(value);

        if (!Number.isFinite(amount)) {
            return '—';
        }

        if (amount === 0) {
            return 'Gratuit';
        }

        return new Intl.NumberFormat('fr-DZ', {
            minimumFractionDigits: 2,
            maximumFractionDigits: 2
        }).format(amount) + ' DA';

    }

    function todayAlgeria() {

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

    function createElement(tag, className = '', text = '') {

        const element = document.createElement(tag);

        if (className) {
            element.className = className;
        }

        element.textContent = text;

        return element;

    }

    function canEditTariffs() {

        if (!selectedEvent) {
            return false;
        }

        if (selectedEvent.status === 'completed') {
            return false;
        }

        if (!selectedEvent.start_date) {
            return false;
        }

        return todayAlgeria() <
            selectedEvent.start_date.slice(0, 10);

    }

    function isFreeCategory(category) {

        return [
            'invited',
            'volunteer'
        ].includes(category);

    }

    function availableModes() {

        if (!selectedEvent) {
            return [];
        }

        switch (selectedEvent.format) {

            case 'hybrid':
                return ['in_person', 'online'];

            case 'online':
                return ['online'];

            case 'in_person':
                return ['in_person'];

            default:
                return [];

        }

    }


    // =========================================
    // FORM CONTROLS
    // =========================================

    function updateControls() {

        const locked = busy || loading;

        const tariffAllowed = Boolean(

            selectedEvent &&
            canEditTariffs() &&
            availableModes().length > 0 &&
            !locked

        );

        disable('managementEvent', locked);

        disable('tariffCategory', !tariffAllowed);

        disable('tariffMode', !tariffAllowed);

        disable('tariffReason', !tariffAllowed);

        disable('saveTariffButton', !tariffAllowed);

        disable('resetTariffButton', !tariffAllowed);

        disable(
            'refreshTariffs',
            !selectedEvent || locked
        );

        disable(
            'tariffPrice',
            !tariffAllowed ||
            isFreeCategory($('tariffCategory').value)
        );

        disable(
            'attendanceStaffEmail',
            !selectedEvent || locked
        );

        disable(
            'assignStaffButton',
            !selectedEvent || locked
        );

        document.querySelectorAll(
            '#tariffsTableBody button'
        ).forEach(button => {

            button.disabled = !tariffAllowed;

        });

    }

    function updatePriceRules() {

        const category = $('tariffCategory').value;

        const free = isFreeCategory(category);

        if (free) {

            $('tariffPrice').value = '0';

            setText(
                'tariffPriceHelp',
                'Cette catégorie bénéficie obligatoirement de la gratuité.'
            );

        } else {

            setText(
                'tariffPriceHelp',
                'Saisissez 0 pour un tarif gratuit.'
            );

        }

        updateControls();

    }

    function populateModes() {

        const select = $('tariffMode');

        select.replaceChildren(

            new Option(
                '-- Sélectionnez --',
                ''
            )

        );

        const modes = availableModes();

        modes.forEach(mode => {

            select.add(

                new Option(
                    modeLabel(mode),
                    mode
                )

            );

        });

        if (modes.length === 1) {

            select.value = modes[0];

        }

    }

    function resetTariffForm() {

        $('tariffForm').reset();

        populateModes();

        $('tariffPrice').value = '';

        $('tariffReason').value = '';

        updatePriceRules();

    }

    function findExistingTariff() {

        return tariffs.find(item =>

            item.category === $('tariffCategory').value &&

            item.participation_mode === $('tariffMode').value

        );

    }

    function updateSelectedTariff() {

        const existing = findExistingTariff();

        $('tariffPrice').value = existing
            ? String(existing.price)
            : '';

        updatePriceRules();

    }


    // =========================================
    // TARIFF TABLE
    // =========================================

    function renderTariffs() {

        const tbody = $('tariffsTableBody');

        tbody.replaceChildren();

        if (!tariffs.length) {

            const row = document.createElement('tr');

            const cell = createElement(
                'td',
                '',
                'Aucun tarif configuré pour cette manifestation.'
            );

            cell.colSpan = 4;

            row.appendChild(cell);

            tbody.appendChild(row);

            return;

        }

        const categoryOrder = {

            presenter: 1,

            listener: 2,

            student: 3,

            invited: 4,

            volunteer: 5

        };

        const sorted = [...tariffs].sort((a, b) => {

            const categoryDifference =

                (categoryOrder[a.category] || 99) -

                (categoryOrder[b.category] || 99);

            if (categoryDifference !== 0) {

                return categoryDifference;

            }

            return a.participation_mode.localeCompare(
                b.participation_mode
            );

        });

        sorted.forEach(item => {

            const row = document.createElement('tr');

            row.append(

                createElement(
                    'td',
                    '',
                    categoryLabel(item.category)
                ),

                createElement(
                    'td',
                    '',
                    modeLabel(item.participation_mode)
                ),

                createElement(
                    'td',
                    '',
                    money(item.price)
                )

            );

            const actionCell =
                document.createElement('td');

            const editButton = createElement(

                'button',

                'management-button secondary',

                'Modifier'

            );

            editButton.type = 'button';

            editButton.disabled =

                !canEditTariffs() ||
                busy ||
                loading;

            editButton.addEventListener('click', () => {

                if (
                    busy ||
                    loading ||
                    !canEditTariffs()
                ) {
                    return;
                }

                $('tariffCategory').value =
                    item.category;

                $('tariffMode').value =
                    item.participation_mode;

                $('tariffPrice').value =
                    String(item.price);

                $('tariffReason').value = '';

                updatePriceRules();

                $('tariffForm').scrollIntoView({

                    behavior: 'smooth',

                    block: 'center'

                });

                $('tariffReason').focus();

            });

            actionCell.appendChild(editButton);

            row.appendChild(actionCell);

            tbody.appendChild(row);

        });

    }


    // =========================================
    // LOAD TARIFFS
    // =========================================

    async function loadTariffs() {

        if (!selectedEvent) return;

        const eventId = selectedEvent.id;

        const result = await apiFetch(

            `${API}/events/${eventId}/tariffs`

        );

        if (!Array.isArray(result)) {

            throw new Error(
                'Réponse tarifaire inattendue.'
            );

        }

        if (selectedEvent?.id !== eventId) {
            return;
        }

        tariffs = result;

        renderTariffs();

    }


    // =========================================
    // EVENT SUMMARY
    // =========================================

    function renderEventSummary() {

        if (!selectedEvent) {

            show('managementEventSummary', false);

            show('managementEventContent', false);

            return;

        }

        setText(
            'managementEventTitle',
            selectedEvent.title
        );

        setText(

            'managementEventDates',

            dateRange(

                selectedEvent.start_date,

                selectedEvent.end_date

            )

        );

        setText(
            'managementEventFormat',
            modeLabel(selectedEvent.format)
        );

        setText(
            'managementEventStatus',
            statusLabel(selectedEvent.status)
        );

        setText(

            'managementEventCapacity',

            selectedEvent.format === 'online'

                ? 'Non applicable'

                : selectedEvent.capacity ?? 'Non définie'

        );

        const published =
            selectedEvent.status === 'published';

        const completed =
            selectedEvent.status === 'completed';

        $('managementPublicEvent').href =

            '/submissions/event-details.html?id=' +

            encodeURIComponent(selectedEvent.id);

        $('managementAttendanceLink').href =

            '/participation/check-in.html?eventId=' +

            encodeURIComponent(selectedEvent.id);

        show(
            'managementPublicEvent',
            published
        );

        show(
            'managementAttendanceLink',
            published || completed
        );

        show('exportParticipantsCsv', published || completed);
        show('exportParticipantsPdf', published || completed);
        $('manageProgramLink').href = '/events/program.html?eventId=' + encodeURIComponent(selectedEvent.id);
        show('manageProgramLink', published);
        $('manageOrganizationLink').href = '/events/organization.html?eventId=' + encodeURIComponent(selectedEvent.id);
        show('manageOrganizationLink');

        show('managementEventSummary');

        show('managementEventContent');

    }


    // =========================================
    // EVENT SELECTION
    // =========================================

    async function exportParticipants(format) {
        const eventId = selectedEvent?.id;
        if (!eventId) return;

        notice('managementNotice');
        try {
            await downloadAuthenticatedFile(
                `${API}/events/${encodeURIComponent(eventId)}/participants/export?format=${format}`,
                `participants-${eventId}.${format}`
            );
        } catch (error) {
            notice('managementNotice', error.message, 'error');
        }
    }

    async function selectEvent() {

        if (busy || loading) return;

        const eventId = $('managementEvent').value;

        selectedEvent = events.find(

            item => item.id === eventId

        ) || null;

        tariffs = [];

        notice('managementNotice');

        notice('tariffNotice');

        notice('staffNotice');

        show('staffAssignmentResult', false);

        $('attendanceStaffForm').reset();

        resetTariffForm();

        renderEventSummary();

        renderTariffs();

        if (!selectedEvent) {

            updateControls();

            return;

        }

        loading = true;

        updateControls();

        notice(
            'tariffNotice',
            'Chargement des tarifs...'
        );

        try {

            await loadTariffs();

            if (!canEditTariffs()) {

                notice(

                    'tariffNotice',

                    'Les tarifs sont verrouillés à partir du premier jour de la manifestation.'

                );

            } else if (!tariffs.length) {

                notice(

                    'tariffNotice',

                    'Aucun tarif configuré. Ajoutez les catégories et les montants nécessaires.'

                );

            } else {

                notice('tariffNotice');

            }

        } catch (error) {

            notice(
                'tariffNotice',
                error.message,
                'error'
            );

        } finally {

            loading = false;

            updateControls();

        }

    }


    // =========================================
    // SAVE TARIFF
    // =========================================

    async function saveTariff(event) {

        event.preventDefault();

        if (
            !selectedEvent ||
            busy ||
            loading ||
            !canEditTariffs()
        ) {
            return;
        }

        const category =
            $('tariffCategory').value;

        const participationMode =
            $('tariffMode').value;

        const rawPrice =
            $('tariffPrice').value.trim();

        const price = isFreeCategory(category)

            ? 0

            : Number(rawPrice);

        const reason =
            $('tariffReason').value.trim();

        const allowedCategories = [

            'presenter',

            'listener',

            'student',

            'invited',

            'volunteer'

        ];

        if (!allowedCategories.includes(category)) {

            notice(
                'tariffNotice',
                'Sélectionnez une catégorie valide.',
                'error'
            );

            return;

        }

        if (!availableModes().includes(participationMode)) {

            notice(
                'tariffNotice',
                'Mode de participation incompatible.',
                'error'
            );

            return;

        }

        if (

            (!isFreeCategory(category) && !rawPrice) ||

            !Number.isFinite(price) ||

            price < 0 ||

            price > 1000000

        ) {

            notice(
                'tariffNotice',
                'Le montant doit être compris entre 0 et 1 000 000 DA.',
                'error'
            );

            return;

        }

        if (!reason || reason.length > 1000) {

            notice(
                'tariffNotice',
                'Le motif de modification est obligatoire.',
                'error'
            );

            return;

        }

        busy = true;

        updateControls();

        setText(
            'saveTariffButton',
            'Enregistrement...'
        );

        notice(
            'tariffNotice',
            'Enregistrement du tarif...'
        );

        try {

            const result = await apiFetch(

                `${API}/events/${selectedEvent.id}/tariffs`,

                {

                    method: 'PUT',

                    body: JSON.stringify({

                        category,

                        participation_mode: participationMode,

                        price,

                        reason

                    })

                }

            );

            resetTariffForm();

            try {

                await loadTariffs();

                notice(

                    'tariffNotice',

                    result.message ||
                    'Tarif enregistré avec succès.',

                    'success'

                );

            } catch (error) {

                notice(

                    'tariffNotice',

                    'Tarif enregistré, mais actualisation impossible : ' +
                    error.message,

                    'error'

                );

            }

        } catch (error) {

            notice(
                'tariffNotice',
                error.message,
                'error'
            );

        } finally {

            busy = false;

            setText(
                'saveTariffButton',
                'Enregistrer le tarif'
            );

            updateControls();

        }

    }


    // =========================================
    // REFRESH TARIFFS
    // =========================================

    async function refreshTariffs() {

        if (
            !selectedEvent ||
            busy ||
            loading
        ) {
            return;
        }

        loading = true;

        updateControls();

        notice(
            'tariffNotice',
            'Actualisation des tarifs...'
        );

        try {

            await loadTariffs();

            notice(
                'tariffNotice',
                'Liste des tarifs actualisée.',
                'success'
            );

        } catch (error) {

            notice(
                'tariffNotice',
                error.message,
                'error'
            );

        } finally {

            loading = false;

            updateControls();

        }

    }


    // =========================================
    // ASSIGN ATS STAFF
    // =========================================

    async function assignStaff(event) {

        event.preventDefault();

        if (
            !selectedEvent ||
            busy ||
            loading
        ) {
            return;
        }

        const email = $('attendanceStaffEmail')
            .value
            .trim()
            .toLowerCase();

        const emailPattern =
            /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

        if (
            !emailPattern.test(email) ||
            email.length > 254
        ) {

            notice(
                'staffNotice',
                'Veuillez saisir une adresse e-mail valide.',
                'error'
            );

            return;

        }

        busy = true;

        updateControls();

        show('staffAssignmentResult', false);

        setText(
            'assignStaffButton',
            'Affectation...'
        );

        notice(
            'staffNotice',
            'Vérification du compte ATS...'
        );

        try {

            const result = await apiFetch(

                `${API}/events/${selectedEvent.id}/attendance-staff`,

                {

                    method: 'POST',

                    body: JSON.stringify({

                        email

                    })

                }

            );

            setText(

                'assignedStaffName',

                result.full_name || email

            );

            setText(

                'assignedStaffMessage',

                result.message ||
                'Cet agent est autorisé à contrôler les présences de cette manifestation.'

            );

            show('staffAssignmentResult');

            notice(

                'staffNotice',

                'Affectation enregistrée avec succès.',

                'success'

            );

            $('attendanceStaffForm').reset();

        } catch (error) {

            notice(
                'staffNotice',
                error.message,
                'error'
            );

        } finally {

            busy = false;

            setText(
                'assignStaffButton',
                'Autoriser l’agent ATS'
            );

            updateControls();

        }

    }


    // =========================================
    // LOAD ORGANIZER EVENTS
    // =========================================

    async function loadEvents(user) {

        const result = await apiFetch('/api/events');

        const items = Array.isArray(result)

            ? result

            : result?.events;

        if (!Array.isArray(items)) {

            throw new Error(
                'Impossible de récupérer la liste des manifestations.'
            );

        }

        // Only display events owned by this user.
        // Backend permissions remain authoritative.

        events = items.filter(item =>

            item.organizer_id === user.id

        );

        events.sort((a, b) =>

            String(a.start_date || '').localeCompare(

                String(b.start_date || '')

            )

        );

        const select = $('managementEvent');

        select.replaceChildren(

            new Option(

                '-- Sélectionnez une manifestation --',

                ''

            )

        );

        events.forEach(item => {

            select.add(

                new Option(

                    `${item.title} — ${statusLabel(item.status)}`,

                    item.id

                )

            );

        });

        if (!events.length) {

            notice(

                'managementNotice',

                'Vous ne disposez actuellement d’aucune manifestation à configurer.'

            );

            show('managementContent', false);

            return;

        }

        notice('managementNotice');

        show('managementContent');

        const params = new URLSearchParams(
            window.location.search
        );

        const requestedEvent =
            params.get('eventId');

        if (

            requestedEvent &&

            events.some(item => item.id === requestedEvent)

        ) {

            select.value = requestedEvent;

        } else if (events.length === 1) {

            select.value = events[0].id;

        }

        if (select.value) {

            await selectEvent();

        }

    }


    // =========================================
    // INITIALIZATION
    // =========================================

    async function initialize() {

        if (!$('participationManagement')) {
            return;
        }

        updateControls();

        try {

            const user = await requireAuth();

            $('managementEvent').addEventListener(

                'change',

                selectEvent

            );

            $('tariffCategory').addEventListener(

                'change',

                updateSelectedTariff

            );

            $('tariffMode').addEventListener(

                'change',

                updateSelectedTariff

            );

            $('tariffForm').addEventListener(

                'submit',

                saveTariff

            );

            $('refreshTariffs').addEventListener(

                'click',

                refreshTariffs

            );

            $('resetTariffButton').addEventListener(

                'click',

                () => {

                    resetTariffForm();

                    notice('tariffNotice');

                }

            );

            $('attendanceStaffForm').addEventListener(

                'submit',

                assignStaff

            );

            $('exportParticipantsCsv').addEventListener('click', () => exportParticipants('csv'));
            $('exportParticipantsPdf').addEventListener('click', () => exportParticipants('pdf'));
            await loadEvents(user);

        } catch (error) {

            console.error(

                'Organizer participation:',

                error

            );

            notice(

                'managementNotice',

                error.message ||
                'Impossible de charger la gestion des inscriptions.',

                'error'

            );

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
