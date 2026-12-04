'use strict';

(() => {

    const API = '/api/participation';

    const UUID_PATTERN =
        /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

    const params = new URLSearchParams(window.location.search);


    // =========================================
    // COMMON HELPERS
    // =========================================

    const $ = (id) => document.getElementById(id);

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

    function createElement(tag, className = '', text = '') {

        const element = document.createElement(tag);

        if (className) {
            element.className = className;
        }

        element.textContent = text;

        return element;

    }

    function createButton(label, handler, secondary = false) {

        const button = createElement(
            'button',
            secondary
                ? 'btn btn-secondary'
                : 'btn btn-primary',
            label
        );

        button.type = 'button';

        button.addEventListener('click', async () => {

            button.disabled = true;

            try {

                await handler();

            } catch (error) {

                notice(
                    'participantNotice',
                    error.message,
                    'error'
                );

            } finally {

                button.disabled = false;

            }

        });

        return button;

    }

    function createLink(label, href, secondary = false) {

        const link = createElement(
            'a',
            secondary
                ? 'btn btn-secondary'
                : 'btn btn-primary',
            label
        );

        link.href = href;

        return link;

    }

    function emptyState(container, message) {

        container.replaceChildren(
            createElement(
                'div',
                'participant-empty',
                message
            )
        );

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

    function paymentLabel(status) {

        const labels = {
            paid: 'Confirmée',
            pending: 'En attente de paiement',
            failed: 'Paiement refusé'
        };

        return labels[status] || status || '—';

    }

    function eventStatusLabel(status) {

        const labels = {
            published: 'Publiée',
            completed: 'Terminée'
        };

        return labels[status] || status || '—';

    }

    function documentLabel(type) {

        const labels = {
            receipt: 'Reçu de paiement',
            badge: 'Badge participant',
            attestation: 'Attestation de participation',
            communication_certificate: 'Attestation de communication',
            reviewer_certificate: 'Attestation d’évaluation',
            committee_certificate: 'Attestation de comité d’organisation',
            volunteer_certificate: 'Attestation de bénévolat'
        };

        return labels[type] || type || 'Document';

    }

    function money(value) {

        const amount = Number(value);

        if (!Number.isFinite(amount)) {
            return '—';
        }

        return new Intl.NumberFormat('fr-DZ', {
            minimumFractionDigits: 2,
            maximumFractionDigits: 2
        }).format(amount) + ' DA';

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

    function formatDateTime(value) {

        if (!value) return '—';

        const date = new Date(value);

        if (Number.isNaN(date.getTime())) {
            return '—';
        }

        return date.toLocaleString('fr-FR', {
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

    function isDuringEvent(event) {

        const today = todayAlgeria();

        return Boolean(
            event.start_date &&
            event.end_date &&
            today >= event.start_date.slice(0, 10) &&
            today <= event.end_date.slice(0, 10)
        );

    }

    function eventHasEnded(event) {

        return Boolean(
            event.end_date &&
            todayAlgeria() > event.end_date.slice(0, 10)
        );

    }

    function requireUuid(value, message) {

        if (!value || !UUID_PATTERN.test(value)) {
            throw new Error(message);
        }

        return value.toLowerCase();

    }

    function asArray(value) {

        if (!Array.isArray(value)) {
            throw new Error('Réponse serveur inattendue.');
        }

        return value;

    }

    async function publicFetch(url) {

        const response = await fetch(url, {
            cache: 'no-store'
        });

        const data = await response.json();

        if (!response.ok) {
            throw new Error(
                data.message || 'Erreur de communication.'
            );
        }

        return data;

    }

    async function post(url, body) {

        return apiFetch(url, {
            method: 'POST',
            body: JSON.stringify(body)
        });

    }

    function paymentUrl(id) {

        return '/participation/payment.html?registrationId=' +
            encodeURIComponent(id);

    }

    function eventUrl(id) {

        return '/submissions/event-details.html?id=' +
            encodeURIComponent(id);

    }

    function verificationUrl(code) {

        const url = new URL(
            '/participation/verify.html',
            window.location.origin
        );

        url.searchParams.set('code', code);

        return url.href;

    }


    // =========================================
    // REGISTRATION PAGE
    // =========================================

    async function initRegistration() {

        const eventId = requireUuid(
            params.get('eventId') || params.get('id'),
            'Manifestation non spécifiée.'
        );

        const user = await requireAuth();

        const [rawEvent, rawCategories, rawRegistrations] =
            await Promise.all([

                publicFetch(
                    `/api/public-events/${eventId}`
                ),

                publicFetch(
                    `${API}/events/${eventId}/categories`
                ),

                apiFetch(
                    `${API}/registrations/mine`
                )

            ]);

        const event = rawEvent.event || rawEvent;

        const categories = asArray(rawCategories);

        const registrations = asArray(rawRegistrations);

        const existing = registrations.find(
            item => item.event_id === eventId
        );

        const detailsUrl = eventUrl(eventId);

        [
            'eventBackLink',
            'cancelRegistration',
            'helpEventLink'
        ].forEach(id => {

            if ($(id)) {
                $(id).href = detailsUrl;
            }

        });

        setText('eventTitle', event.title);

        setText(
            'eventDate',
            dateRange(event.start_date, event.end_date)
        );

        setText('eventLocation', event.location);

        const availableModes = new Set(
            categories.map(item => item.participation_mode)
        );

        const inferredFormat =
            availableModes.size === 2
                ? 'hybrid'
                : [...availableModes][0];

        setText(
            'eventFormat',
            modeLabel(event.format || inferredFormat)
        );

        setText('summaryEvent', event.title);

        setText('registrationStatus', 'Inscription');

        show('registrationEventSummary');

        if (existing) {

            setText(
                'registrationStatus',
                paymentLabel(existing.payment_status)
            );

            notice(
                'registrationNotice',
                'Vous êtes déjà inscrit à cette manifestation.'
            );

            const link = createLink(
                existing.payment_status === 'paid'
                    ? 'Voir mon inscription'
                    : 'Finaliser mon inscription',
                existing.payment_status === 'paid'
                    ? '/participation/participant.html'
                    : paymentUrl(existing.id)
            );

            $('registrationNotice').append(
                document.createElement('br'),
                link
            );

            return;

        }

        if (
            event.start_date &&
            todayAlgeria() > event.start_date.slice(0, 10)
        ) {

            setText(
                'registrationStatus',
                'Inscriptions clôturées'
            );

            throw new Error(
                'La période d’inscription est terminée.'
            );

        }

        if (!categories.length) {

            setText(
                'registrationStatus',
                'Inscriptions indisponibles'
            );

            throw new Error(
                'Aucun tarif d’inscription disponible.'
            );

        }

        $('fullName').value = user.full_name || '';

        $('email').value = user.email || '';

        const radios = Array.from(
            document.querySelectorAll(
                'input[name="participationType"]'
            )
        );

        const categorySelect = $('category');

        const terms = $('terms');

        function selectedMode() {

            return radios.find(
                radio => radio.checked
            )?.value;

        }

        function selectedCategory() {

            return categories.find(
                item => item.id === categorySelect.value &&
                    item.participation_mode === selectedMode()
            );

        }

        function updateSummary() {

            const category = selectedCategory();

            setText(
                'summaryCategory',
                category
                    ? categoryLabel(category.category)
                    : 'Non sélectionnée'
            );

            setText(
                'summaryParticipation',
                modeLabel(selectedMode())
            );

            setText(
                'registrationPrice',
                category ? money(category.price) : '—'
            );

            setText(
                'totalPrice',
                category ? money(category.price) : '—'
            );

            disable(
                'registrationSubmit',
                !category || !terms.checked
            );

            setText(
                'registrationSubmit',
                category && Number(category.price) === 0
                    ? 'Continuer vers la confirmation →'
                    : 'Continuer vers le paiement →'
            );

        }

        function updateCategories() {

            const mode = selectedMode();

            categorySelect.replaceChildren(
                new Option(
                    '-- Sélectionnez une catégorie --',
                    ''
                )
            );

            categories
                .filter(item => item.participation_mode === mode)
                .forEach(item => {

                    categorySelect.add(
                        new Option(
                            `${categoryLabel(item.category)} — ${money(item.price)}`,
                            item.id
                        )
                    );

                });

            categorySelect.disabled =
                categorySelect.options.length <= 1;

            updateSummary();

        }

        radios.forEach(radio => {

            const available = availableModes.has(radio.value);

            radio.disabled = !available;

            radio.checked = false;

            const label = radio.closest('label');

            if (label) {
                label.hidden = !available;
            }

            radio.addEventListener(
                'change',
                updateCategories
            );

        });

        const firstAvailable = radios.find(
            radio => !radio.disabled
        );

        if (firstAvailable) {
            firstAvailable.checked = true;
        }

        categorySelect.addEventListener(
            'change',
            updateSummary
        );

        terms.addEventListener(
            'change',
            updateSummary
        );

        $('registrationForm').addEventListener(
            'submit',
            async event => {

                event.preventDefault();

                const category = selectedCategory();

                if (!category || !terms.checked) {

                    notice(
                        'registrationNotice',
                        'Sélectionnez une catégorie et acceptez les conditions.',
                        'error'
                    );

                    return;

                }

                disable('registrationSubmit');

                notice(
                    'registrationNotice',
                    'Enregistrement de votre inscription...'
                );

                try {

                    const result = await post(
                        `${API}/registrations`,
                        {
                            event_id: eventId,
                            category_id: category.id,
                            consent: true
                        }
                    );

                    const id = requireUuid(
                        result.id,
                        'Identifiant d’inscription introuvable.'
                    );

                    window.location.href = paymentUrl(id);

                } catch (error) {

                    notice(
                        'registrationNotice',
                        error.message,
                        'error'
                    );

                    updateSummary();

                }

            }
        );

        updateCategories();

        setText(
            'registrationStatus',
            'Inscriptions disponibles'
        );

        notice('registrationNotice');

        show('registrationContent');

    }


    // =========================================
    // PAYMENT PAGE
    // =========================================

    async function initPayment() {

        await requireAuth();

        const registrationId = requireUuid(
            params.get('registrationId') || params.get('id'),
            'Inscription non spécifiée.'
        );

        let registration = await apiFetch(
            `${API}/registrations/${registrationId}`
        );

        function renderPayment() {

            const paid =
                registration.payment_status === 'paid';

            const free =
                Number(registration.amount_due) === 0;

            setText(
                'paymentEvent',
                registration.event_title
            );

            setText(
                'paymentParticipant',
                registration.full_name
            );

            setText(
                'paymentCategory',
                categoryLabel(registration.category)
            );

            setText(
                'paymentParticipation',
                modeLabel(registration.participation_mode)
            );

            setText(
                'paymentStatus',
                paymentLabel(registration.payment_status)
            );

            setText(
                'paymentAmount',
                money(registration.amount_due)
            );

            setText(
                'paymentReference',
                registration.transaction_ref
            );

            show(
                'paymentReferenceRow',
                Boolean(registration.transaction_ref)
            );

            show('paymentForm', !paid);

            show('paymentCompletedActions', paid);

            show('freePaymentNotice', free && !paid);

            show('simulationResultGroup', !free);

            disable('simulationResult', free || paid);

            disable('payButton', paid);

            setText(
                'payButton',
                free
                    ? 'Confirmer mon inscription'
                    : `Payer ${money(registration.amount_due)} — Simulation`
            );

        }

        $('paymentForm').addEventListener(
            'submit',
            async event => {

                event.preventDefault();

                if (registration.payment_status === 'paid') {
                    return;
                }

                disable('payButton');

                notice('paymentError');

                notice('paymentSuccess');

                notice(
                    'paymentNotice',
                    'Traitement de votre inscription...'
                );

                try {

                    const free =
                        Number(registration.amount_due) === 0;

                    const success =
                        free ||
                        $('simulationResult').value === 'success';

                    const attemptKey = `cib:${registrationId}:${success}`;
                    const attemptId = sessionStorage.getItem(attemptKey) || crypto.randomUUID();
                    sessionStorage.setItem(attemptKey, attemptId);
                    const result = await post(
                        `${API}/registrations/${registrationId}/payment/callback`,
                        { success, attempt_id: attemptId }
                    );
                    sessionStorage.removeItem(attemptKey);

                    registration = {
                        ...registration,
                        ...result
                    };

                    renderPayment();

                    if (result.payment_status === 'paid') {

                        notice(
                            'paymentSuccess',
                            result.message ||
                            'Votre inscription est confirmée.',
                            'success'
                        );

                        notice(
                            'paymentNotice',
                            'Inscription confirmée avec succès.',
                            'success'
                        );

                    } else {

                        notice(
                            'paymentError',
                            result.message ||
                            'Paiement simulé refusé. Vous pouvez réessayer.',
                            'error'
                        );

                        notice('paymentNotice');

                    }

                } catch (error) {

                    notice(
                        'paymentError',
                        error.message,
                        'error'
                    );

                    notice('paymentNotice');

                } finally {

                    disable(
                        'payButton',
                        registration.payment_status === 'paid'
                    );

                }

            }
        );

        renderPayment();

        notice('paymentNotice');

        show('paymentContent');

        if (registration.payment_status === 'paid') {

            notice(
                'paymentNotice',
                'Cette inscription est déjà confirmée.',
                'success'
            );

        }

    }


    // =========================================
    // QR CODE GENERATION
    // =========================================

    async function generateQrImage(value) {

        if (typeof window.QRCode !== 'function') {

            throw new Error(
                'Bibliothèque QR indisponible.'
            );

        }

        const container = document.createElement('div');

        container.style.position = 'fixed';

        container.style.left = '-10000px';

        container.style.top = '0';

        document.body.appendChild(container);

        try {

            new window.QRCode(container, {

                text: String(value),

                width: 256,

                height: 256,

                colorDark: '#000000',

                colorLight: '#ffffff',

                correctLevel: window.QRCode.CorrectLevel.M

            });

            const canvas = container.querySelector('canvas');

            if (!canvas) {

                throw new Error(
                    'Impossible de générer le QR code.'
                );

            }

            return canvas.toDataURL('image/png');

        } finally {

            container.remove();

        }

    }


    // =========================================
    // PDF GENERATION
    // =========================================

    async function generateDocumentPdf(data) {

        if (!window.jspdf?.jsPDF) {

            throw new Error(
                'Bibliothèque PDF indisponible.'
            );

        }

        const { jsPDF } = window.jspdf;

        const pdf = new jsPDF({
            orientation: 'portrait',
            unit: 'mm',
            format: 'a4'
        });

        const width = 210;

        const margin = 20;

        let y = 57;

        const title = documentLabel(data.type);

        pdf.setFillColor(18, 52, 90);

        pdf.rect(0, 0, width, 42, 'F');

        pdf.setTextColor(255, 255, 255);

        pdf.setFont('helvetica', 'bold');

        pdf.setFontSize(17);

        pdf.text(
            'Université Badji Mokhtar - Annaba',
            width / 2,
            15,
            { align: 'center' }
        );

        pdf.setFont('helvetica', 'normal');

        pdf.setFontSize(10);

        pdf.text(
            'Plateforme des manifestations scientifiques',
            width / 2,
            23,
            { align: 'center' }
        );

        pdf.setFontSize(15);

        pdf.setFont('helvetica', 'bold');

        pdf.text(
            title.toUpperCase(),
            width / 2,
            34,
            { align: 'center' }
        );

        pdf.setTextColor(18, 52, 90);

        pdf.setFontSize(15);

        const eventLines = pdf.splitTextToSize(
            data.event_title || 'Manifestation scientifique',
            170
        );

        pdf.text(
            eventLines,
            width / 2,
            y,
            { align: 'center' }
        );

        y += eventLines.length * 7 + 8;

        function field(label, value) {

            const lines = pdf.splitTextToSize(
                String(value ?? '—'),
                170
            );

            const requiredHeight =
                13 + lines.length * 5;

            if (y + requiredHeight > 270) {

                pdf.addPage();

                y = 22;

            }

            pdf.setTextColor(100, 116, 139);

            pdf.setFont('helvetica', 'normal');

            pdf.setFontSize(9);

            pdf.text(label, margin, y);

            y += 6;

            pdf.setTextColor(38, 55, 70);

            pdf.setFont('helvetica', 'bold');

            pdf.setFontSize(11);

            pdf.text(lines, margin, y);

            y += lines.length * 5 + 7;

        }

        field('Titulaire', data.full_name);

        if (data.affiliation) {

            field(
                'Établissement / Organisme',
                data.affiliation
            );

        }

        field(
            'Dates de la manifestation',
            dateRange(data.start_date, data.end_date)
        );

        field('Lieu', data.location);

        field(
            'Catégorie',
            categoryLabel(data.category)
        );

        field(
            'Mode de participation',
            modeLabel(data.participation_mode)
        );

        if (data.type === 'receipt') {

            field('Montant', money(data.amount));

            field(
                'Référence de transaction',
                data.transaction_ref
            );

            field(
                'Nature du paiement',
                'Simulation CIB - Aucun débit bancaire réel'
            );

        }

        if (data.type === 'attestation') {

            field(
                'Participation',
                'Présence enregistrée et confirmée par la plateforme'
            );

        }

        field(
            'Date de délivrance',
            formatDateTime(data.issued_at)
        );

        field(
            'Code de vérification',
            data.verification_code
        );

        if (data.type === 'badge') {

            field(
                'Code personnel de contrôle de présence',
                data.registration_code
            );

        }

        if (y + 75 > 270) {

            pdf.addPage();

            y = 25;

        }

        const verifyQr = await generateQrImage(
            verificationUrl(data.verification_code)
        );

        pdf.addImage(
            verifyQr,
            'PNG',
            25,
            y,
            40,
            40
        );

        pdf.setFont('helvetica', 'normal');

        pdf.setFontSize(9);

        pdf.setTextColor(38, 55, 70);

        pdf.text(
            'Vérification du document',
            45,
            y + 46,
            { align: 'center' }
        );

        if (
            data.type === 'badge' &&
            data.registration_code
        ) {

            const attendanceQr = await generateQrImage(
                data.registration_code
            );

            pdf.addImage(
                attendanceQr,
                'PNG',
                145,
                y,
                40,
                40
            );

            pdf.text(
                'Contrôle de présence',
                165,
                y + 46,
                { align: 'center' }
            );

        }

        const pageCount = pdf.getNumberOfPages();

        for (let page = 1; page <= pageCount; page++) {

            pdf.setPage(page);

            pdf.setDrawColor(220, 227, 233);

            pdf.line(20, 279, 190, 279);

            pdf.setFontSize(8);

            pdf.setTextColor(100, 116, 139);

            pdf.text(
                'Université Badji Mokhtar - Annaba',
                20,
                285
            );

            pdf.text(
                `${page}/${pageCount}`,
                190,
                285,
                { align: 'right' }
            );

        }

        const filename =
            `${data.type}-${data.document_id || data.registration_id}.pdf`;

        pdf.save(filename);

    }


    // =========================================
    // PARTICIPANT DASHBOARD
    // =========================================

    async function initParticipant() {

        const user = await requireAuth();

        let registrations = [];

        let documents = [];

        setText(
            'participantName',
            user.full_name || 'Participant'
        );

        function detail(label, value) {

            const element = createElement('div');

            element.append(

                createElement('span', '', label),

                createElement('strong', '', value || '—')

            );

            return element;

        }

        async function downloadDocument(registrationId, type) {

            notice(
                'participantNotice',
                'Préparation de votre document...'
            );

            const data = await post(
                `${API}/registrations/${registrationId}/documents`,
                { type }
            );

            await generateDocumentPdf(data);

            notice(
                'participantNotice',
                'Votre document a été généré.',
                'success'
            );

            try {

                await loadDocuments();

            } catch (error) {

                notice(
                    'participantNotice',
                    'Document généré. Impossible d’actualiser la liste : ' +
                    error.message,
                    'error'
                );

            }

        }

        function renderStats() {

            setText(
                'totalRegistrations',
                registrations.length
            );

            setText(
                'confirmedRegistrations',
                registrations.filter(
                    item => item.payment_status === 'paid'
                ).length
            );

            setText(
                'pendingPayments',
                registrations.filter(
                    item => item.payment_status !== 'paid'
                ).length
            );

            setText(
                'confirmedAttendance',
                registrations.filter(
                    item => item.attended
                ).length
            );

        }

        function renderRegistrations() {

            const container = $('registrationsList');

            container.replaceChildren();

            const filter = $('registrationFilter').value;

            const filtered = registrations.filter(
                item =>
                    filter === 'all' ||
                    item.payment_status === filter
            );

            if (!filtered.length) {

                emptyState(
                    container,
                    'Aucune inscription correspondante.'
                );

                return;

            }

            filtered.forEach(item => {

                const card = createElement(
                    'article',
                    'participant-registration-card'
                );

                const header = createElement(
                    'div',
                    'participant-registration-header'
                );

                const safeStatus = [
                    'paid',
                    'pending',
                    'failed'
                ].includes(item.payment_status)
                    ? item.payment_status
                    : 'pending';

                header.append(

                    createElement(
                        'h3',
                        '',
                        item.event_title
                    ),

                    createElement(
                        'span',
                        `participant-status ${safeStatus}`,
                        paymentLabel(item.payment_status)
                    )

                );

                const details = createElement(
                    'div',
                    'participant-registration-details'
                );

                details.append(

                    detail(
                        'Dates',
                        dateRange(item.start_date, item.end_date)
                    ),

                    detail(
                        'Lieu',
                        item.location
                    ),

                    detail(
                        'Catégorie',
                        categoryLabel(item.category)
                    ),

                    detail(
                        'Participation',
                        modeLabel(item.participation_mode)
                    ),

                    detail(
                        'Montant',
                        money(item.amount_due)
                    ),

                    detail(
                        'Présence',
                        item.attended
                            ? 'Confirmée'
                            : 'Non enregistrée'
                    )

                );

                const actions = createElement(
                    'div',
                    'participant-actions'
                );

                if (item.payment_status === 'paid') {

                    actions.append(

                        createButton(
                            'Reçu PDF',
                            () => downloadDocument(
                                item.id,
                                'receipt'
                            )
                        ),

                        createButton(
                            'Badge QR',
                            () => downloadDocument(
                                item.id,
                                'badge'
                            ),
                            true
                        )

                    );

                    if (
                        item.attended &&
                        eventHasEnded(item)
                    ) {

                        actions.append(

                            createButton(
                                'Attestation PDF',
                                () => downloadDocument(
                                    item.id,
                                    'attestation'
                                ),
                                true
                            )

                        );

                    } else {

                        actions.append(

                            createElement(
                                'span',
                                'participant-panel-description',
                                'Attestation disponible après la manifestation et confirmation de présence.'
                            )

                        );

                    }

                } else {

                    actions.append(

                        createLink(
                            'Finaliser mon inscription',
                            paymentUrl(item.id)
                        )

                    );

                }

                actions.append(

                    createLink(
                        'Voir la manifestation',
                        eventUrl(item.event_id),
                        true
                    )

                );

                card.append(header, details, actions);

                container.appendChild(card);

            });

        }

        function renderDocuments() {

            const container = $('documentsList');

            container.replaceChildren();

            if (!documents.length) {

                emptyState(
                    container,
                    'Aucun document généré pour le moment.'
                );

                return;

            }

            documents.forEach(item => {

                const card = createElement(
                    'article',
                    'participant-document-card'
                );

                const information = createElement('div');

                information.append(

                    createElement(
                        'h3',
                        '',
                        documentLabel(item.type)
                    ),

                    createElement(
                        'p',
                        '',
                        item.event_title
                    ),

                    createElement(
                        'p',
                        '',
                        `Délivré le ${formatDate(item.created_at)}`
                    )

                );

                const actions = createElement(
                    'div',
                    'participant-actions'
                );

                actions.append(

                    createButton(
                        'Télécharger PDF',
                        () => downloadDocument(
                            item.registration_id,
                            item.type
                        )
                    ),

                    createLink(
                        'Vérifier',
                        verificationUrl(item.verification_code),
                        true
                    )

                );

                card.append(information, actions);

                container.appendChild(card);

            });

        }

        async function loadDocuments() {

            documents = asArray(
                await apiFetch(`${API}/documents/mine`)
            );

            renderDocuments();

        }

        function renderOnlineEvents() {

            const container = $('onlineEventsList');

            container.replaceChildren();

            const online = registrations.filter(
                item =>
                    item.payment_status === 'paid' &&
                    item.participation_mode === 'online'
            );

            if (!online.length) {

                emptyState(
                    container,
                    'Aucune inscription en ligne confirmée.'
                );

                return;

            }

            online.forEach(item => {

                const card = createElement(
                    'article',
                    'participant-registration-card'
                );

                card.append(

                    createElement(
                        'h3',
                        '',
                        item.event_title
                    ),

                    createElement(
                        'p',
                        '',
                        dateRange(
                            item.start_date,
                            item.end_date
                        )
                    )

                );

                if (item.attended) {

                    card.append(

                        createElement(
                            'span',
                            'participant-status paid',
                            'Connexion enregistrée'
                        )

                    );

                    if (isDuringEvent(item)) {
                        card.append(createButton('Voir les liens des sessions', async () => {
                            const sessions = await apiFetch(`${API}/registrations/${item.id}/online-sessions`);
                            const links = createElement('ul');
                            for (const session of sessions) {
                                const row = createElement('li');
                                row.append(createButton(session.title, async () => {
                                    const result = await post(`${API}/registrations/${item.id}/online-sessions/${session.id}`, {});
                                    const href = new URL(result.url);
                                    if (href.protocol === 'https:') window.location.href = href.href;
                                }));
                                links.append(row);
                            }
                            card.querySelector('[data-session-links]')?.remove();
                            links.dataset.sessionLinks = '';
                            if (!links.children.length) links.append(createElement('li', '', 'Aucun lien de session disponible.'));
                            card.append(links);
                        }));
                    }

                } else if (isDuringEvent(item)) {

                    card.append(

                        createButton(
                            'Enregistrer ma connexion — Simulation',
                            async () => {

                                const badge = await apiFetch(
                                    `${API}/registrations/${item.id}/badge`
                                );

                                const result = await post(
                                    `${API}/attendance/online`,
                                    {
                                        registration_code:
                                            badge.registration_code
                                    }
                                );

                                notice(
                                    'participantNotice',
                                    result.message ||
                                    'Connexion enregistrée.',
                                    'success'
                                );

                                await loadRegistrations();

                            }
                        )

                    );

                } else {

                    card.append(

                        createElement(
                            'p',
                            '',
                            'La connexion est disponible pendant les dates officielles de la manifestation.'
                        )

                    );

                }

                container.appendChild(card);

            });

        }

        async function loadRegistrations() {

            registrations = asArray(

                await apiFetch(
                    `${API}/registrations/mine`
                )

            );

            renderStats();

            renderRegistrations();

            renderOnlineEvents();

        }

        $('registrationFilter').addEventListener(
            'change',
            renderRegistrations
        );

        await Promise.all([

            loadRegistrations(),

            loadDocuments()

        ]);

        notice('participantNotice');

        show('participantContent');

    }


    // =========================================
    // ATS ATTENDANCE DASHBOARD
    // =========================================

    async function initCheckIn() {

        const user = await requireAuth();

        let events = [];

        let participants = [];

        let selectedEvent = null;

        let scanner = null;

        let scannerRunning = false;

        let scannerBusy = false;

        let processing = false;

        let selectionVersion = 0;

        let participantRequestVersion = 0;

        setText(
            'attendanceUserName',
            user.full_name || 'Agent'
        );

        function updateScannerButtons() {

            const allowed = Boolean(

                selectedEvent &&

                selectedEvent.status === 'published' &&

                selectedEvent.format !== 'online' &&

                isDuringEvent(selectedEvent)

            );

            disable(
                'startScanner',
                !allowed ||
                scannerRunning ||
                scannerBusy ||
                processing
            );

            disable(
                'stopScanner',
                scannerBusy
            );

            disable(
                'checkInButton',
                !allowed || processing
            );

            disable(
                'attendanceEvent',
                processing || scannerBusy
            );

            show(
                'stopScanner',
                scannerRunning
            );

            show(
                'scannerPlaceholder',
                !scannerRunning
            );

        }

        function renderStats() {

            setText(
                'attendanceTotal',
                participants.length
            );

            setText(
                'attendancePresent',
                participants.filter(
                    item => item.attended
                ).length
            );

            setText(
                'attendanceAbsent',
                participants.filter(
                    item => !item.attended
                ).length
            );

            setText(
                'attendanceOnline',
                participants.filter(
                    item => item.online_connected_at
                ).length
            );

        }

        function renderParticipants() {

            const tbody = $('participantsTableBody');

            tbody.replaceChildren();

            const search = $('participantSearch')
                .value
                .trim()
                .toLowerCase();

            const filter = $('attendanceFilter').value;

            const filtered = participants.filter(item => {

                const searchable =
                    `${item.full_name || ''} ${item.affiliation || ''}`
                        .toLowerCase();

                if (!searchable.includes(search)) {
                    return false;
                }

                if (filter === 'present') {
                    return Boolean(item.attended);
                }

                if (filter === 'absent') {
                    return !item.attended;
                }

                if (
                    filter === 'online' ||
                    filter === 'in_person'
                ) {

                    return item.participation_mode === filter;

                }

                return true;

            });

            if (!filtered.length) {

                const row = document.createElement('tr');

                const cell = createElement(
                    'td',
                    '',
                    'Aucun participant correspondant.'
                );

                cell.colSpan = 6;

                row.appendChild(cell);

                tbody.appendChild(row);

                return;

            }

            filtered.forEach(item => {

                const row = document.createElement('tr');

                row.append(

                    createElement(
                        'td',
                        '',
                        item.full_name || '—'
                    ),

                    createElement(
                        'td',
                        '',
                        item.affiliation || '—'
                    ),

                    createElement(
                        'td',
                        '',
                        categoryLabel(item.category)
                    ),

                    createElement(
                        'td',
                        '',
                        modeLabel(item.participation_mode)
                    )

                );

                const statusCell =
                    document.createElement('td');

                statusCell.appendChild(

                    createElement(
                        'span',
                        item.attended
                            ? 'attendance-status present'
                            : 'attendance-status absent',
                        item.attended
                            ? 'Confirmée'
                            : 'Non enregistrée'
                    )

                );

                row.append(

                    statusCell,

                    createElement(
                        'td',
                        '',
                        formatDateTime(item.attended_at)
                    )

                );

                tbody.appendChild(row);

            });

        }

        async function loadParticipants() {

            if (!selectedEvent) return;

            const eventId = selectedEvent.id;

            const requestVersion =
                ++participantRequestVersion;

            const [data, programResponse] = await Promise.all([
                apiFetch(`${API}/events/${eventId}/participants`),
                fetch('/api/program/' + encodeURIComponent(eventId))
            ]);
            const program = programResponse.ok ? await programResponse.json() : null;

            if (
                selectedEvent?.id !== eventId ||
                requestVersion !== participantRequestVersion
            ) {
                return;
            }

            participants = asArray(data);
            const session = $('checkInSession');
            const previous = session.dataset.eventId === eventId ? session.value : '';
            session.dataset.eventId = eventId;
            session.replaceChildren(
                new Option('Accueil de la manifestation', ''),
                ...(program?.sessions || []).map(item => new Option(item.title, item.id))
            );
            if ([...session.options].some(option => option.value === previous)) session.value = previous;

            renderStats();

            renderParticipants();

        }

        async function stopScanner() {

            if (!scanner || !scannerRunning) {
                return;
            }

            scannerBusy = true;

            updateScannerButtons();

            try {

                await scanner.stop();

                scannerRunning = false;

                await scanner.clear();

                scanner = null;

            } finally {

                scannerBusy = false;

                updateScannerButtons();

            }

        }

        async function performCheckIn(rawCode) {

            if (!selectedEvent || processing) {
                return;
            }

            if (
                selectedEvent.status !== 'published' ||
                selectedEvent.format === 'online' ||
                !isDuringEvent(selectedEvent)
            ) {

                notice(
                    'checkInMessage',
                    'Le contrôle sur place est indisponible.',
                    'error'
                );

                return;

            }

            const code = String(rawCode || '').trim();

            if (!UUID_PATTERN.test(code)) {

                notice(
                    'checkInMessage',
                    'Code de présence invalide. Utilisez le QR de contrôle de présence.',
                    'error'
                );

                return;

            }

            const eventId = selectedEvent.id;
            const sessionId = $('checkInSession').value || undefined;

            processing = true;

            updateScannerButtons();

            show('checkInResult', false);

            notice(
                'checkInMessage',
                'Vérification du participant...'
            );

            try {

                if (scannerRunning) {
                    await stopScanner();
                }

                const result = await post(
                    `${API}/attendance/check-in`,
                    {
                        event_id: eventId,
                        registration_code: code,
                        session_id: sessionId
                    }
                );

                setText(
                    'checkInResultTitle',
                    result.already_checked_in && !result.session_checked_at
                        ? 'Présence déjà enregistrée'
                        : 'Présence enregistrée'
                );

                setText(
                    'checkInParticipant',
                    result.full_name
                );

                setText(
                    'checkInTime',
                    formatDateTime(result.session_checked_at || result.attended_at)
                );

                setText(
                    'checkInResultMessage',
                    result.message ||
                    'Contrôle effectué avec succès.'
                );

                show('checkInResult');

                $('registrationCode').value = '';

                notice('checkInMessage');

                try {

                    await loadParticipants();

                } catch (error) {

                    notice(
                        'checkInMessage',
                        'Présence enregistrée. Actualisation impossible : ' +
                        error.message,
                        'error'
                    );

                }

            } catch (error) {

                notice(
                    'checkInMessage',
                    error.message,
                    'error'
                );

            } finally {

                processing = false;

                updateScannerButtons();

            }

        }

        async function startScanner() {

            if (
                scannerRunning ||
                scannerBusy ||
                processing
            ) {
                return;
            }

            if (typeof window.Html5Qrcode !== 'function') {

                throw new Error(
                    'Scanner QR indisponible. Utilisez la saisie manuelle.'
                );

            }

            scannerBusy = true;

            updateScannerButtons();

            notice('checkInMessage');

            try {

                scanner = new window.Html5Qrcode(
                    'qrReader'
                );

                await scanner.start(

                    { facingMode: 'environment' },

                    {
                        fps: 10,
                        qrbox: {
                            width: 200,
                            height: 200
                        }
                    },

                    decodedText => {

                        if (
                            scannerRunning &&
                            !processing &&
                            !scannerBusy
                        ) {

                            performCheckIn(decodedText);

                        }

                    },

                    () => {}

                );

                scannerRunning = true;

            } catch (error) {

                if (scanner) {

                    try {
                        await scanner.clear();
                    } catch {}

                }

                scanner = null;

                scannerRunning = false;

                throw new Error(
                    'Impossible d’activer la caméra. Vérifiez les autorisations ou utilisez la saisie manuelle.'
                );

            } finally {

                scannerBusy = false;

                updateScannerButtons();

            }

        }

        async function selectEvent() {

            const version = ++selectionVersion;

            ++participantRequestVersion;

            const eventId = $('attendanceEvent').value;

            show('attendanceEventContent', false);

            show('attendanceEventDetails', false);

            show('checkInResult', false);

            notice('checkInMessage');

            await stopScanner();

            if (version !== selectionVersion) return;

            selectedEvent = events.find(
                item => item.id === eventId
            ) || null;

            participants = [];

            if (!selectedEvent) {

                updateScannerButtons();

                return;

            }

            setText(
                'attendanceEventTitle',
                selectedEvent.title
            );

            setText(
                'attendanceEventDate',
                dateRange(
                    selectedEvent.start_date,
                    selectedEvent.end_date
                )
            );

            setText(
                'attendanceEventLocation',
                selectedEvent.location
            );

            setText(
                'attendanceEventFormat',
                modeLabel(selectedEvent.format)
            );

            setText(
                'attendanceEventStatus',
                eventStatusLabel(selectedEvent.status)
            );

            renderStats();

            renderParticipants();

            show('attendanceEventDetails');

            show('attendanceEventContent');

            updateScannerButtons();

            if (
                selectedEvent.status !== 'published' ||
                !isDuringEvent(selectedEvent) ||
                selectedEvent.format === 'online'
            ) {

                notice(
                    'checkInMessage',
                    'Le contrôle sur place est indisponible pour cette manifestation ou cette période.'
                );

            }

            await loadParticipants();

        }

        $('attendanceEvent').addEventListener(
            'change',
            async () => {

                try {

                    await selectEvent();

                } catch (error) {

                    notice(
                        'attendanceNotice',
                        error.message,
                        'error'
                    );

                }

            }
        );

        $('participantSearch').addEventListener(
            'input',
            renderParticipants
        );

        $('attendanceFilter').addEventListener(
            'change',
            renderParticipants
        );

        $('refreshParticipants').addEventListener(
            'click',
            async () => {

                disable('refreshParticipants');

                try {

                    await loadParticipants();

                    notice(
                        'attendanceNotice',
                        'Liste actualisée.',
                        'success'
                    );

                } catch (error) {

                    notice(
                        'attendanceNotice',
                        error.message,
                        'error'
                    );

                } finally {

                    disable(
                        'refreshParticipants',
                        false
                    );

                }

            }
        );

        $('checkInForm').addEventListener(
            'submit',
            async event => {

                event.preventDefault();

                await performCheckIn(
                    $('registrationCode').value
                );

            }
        );

        $('startScanner').addEventListener(
            'click',
            async () => {

                try {

                    await startScanner();

                } catch (error) {

                    notice(
                        'checkInMessage',
                        error.message,
                        'error'
                    );

                }

            }
        );

        $('stopScanner').addEventListener(
            'click',
            async () => {

                try {

                    await stopScanner();

                } catch (error) {

                    notice(
                        'checkInMessage',
                        error.message,
                        'error'
                    );

                }

            }
        );

        window.addEventListener(
            'pagehide',
            () => {

                if (scanner && scannerRunning) {

                    scanner.stop().catch(() => {});

                }

            }
        );

        events = asArray(
            await apiFetch(`${API}/attendance/events`)
        );

        const select = $('attendanceEvent');

        events.forEach(item => {

            select.add(
                new Option(
                    item.title,
                    item.id
                )
            );

        });

        show('attendanceContent');

        if (!events.length) {

            notice(
                'attendanceNotice',
                'Aucune manifestation autorisée pour votre compte.'
            );

            return;

        }

        notice('attendanceNotice');

        const requestedEvent = params.get('eventId');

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
    // PUBLIC DOCUMENT VERIFICATION
    // =========================================

    function initVerification() {

        let verifying = false;

        function resetResults() {

            show('validVerificationResult', false);

            show('invalidVerificationResult', false);

            show('verifiedSimulationNotice', false);

            show('resetVerification', false);

            notice('verificationNotice');

        }

        async function verify(rawCode) {

            if (verifying) return;

            const code = String(rawCode || '').trim();

            resetResults();

            if (!code || code.length > 200) {

                notice(
                    'verificationNotice',
                    'Veuillez saisir un code de vérification valide.',
                    'error'
                );

                return;

            }

            verifying = true;

            disable('verifyButton');

            disable('verificationCode');

            notice(
                'verificationNotice',
                'Vérification du document...'
            );

            try {

                const result = await publicFetch(
                    `${API}/documents/verify/${encodeURIComponent(code)}`
                );

                notice('verificationNotice');

                if (result.valid === true) {

                    setText(
                        'verifiedDocumentType',
                        documentLabel(result.type)
                    );

                    setText(
                        'verifiedFullName',
                        result.full_name
                    );

                    setText(
                        'verifiedEventTitle',
                        result.event_title
                    );

                    setText(
                        'verifiedEventDate',
                        dateRange(
                            result.start_date,
                            result.end_date
                        )
                    );

                    setText(
                        'verifiedIssuedAt',
                        formatDateTime(result.issued_at)
                    );

                    setText(
                        'verifiedCode',
                        result.verification_code || code
                    );

                    show(
                        'verifiedSimulationNotice',
                        result.simulated_payment === true
                    );

                    show('validVerificationResult');

                } else {

                    setText(
                        'invalidVerificationMessage',
                        result.message ||
                        'Aucun document valide ne correspond au code fourni.'
                    );

                    show('invalidVerificationResult');

                }

                show('resetVerification');

            } catch (error) {

                notice(
                    'verificationNotice',
                    'Vérification impossible : ' + error.message,
                    'error'
                );

            } finally {

                verifying = false;

                disable('verifyButton', false);

                disable('verificationCode', false);

            }

        }

        $('verificationForm').addEventListener(
            'submit',
            async event => {

                event.preventDefault();

                await verify(
                    $('verificationCode').value
                );

            }
        );

        $('resetVerification').addEventListener(
            'click',
            () => {

                resetResults();

                $('verificationCode').value = '';

                const url = new URL(
                    window.location.href
                );

                url.searchParams.delete('code');

                window.history.replaceState(
                    {},
                    '',
                    url.href
                );

                $('verificationCode').focus();

            }
        );

        const code = params.get('code');

        if (code) {

            $('verificationCode').value = code;

            verify(code);

        }

    }


    // =========================================
    // PAGE INITIALIZATION
    // =========================================

    async function initialize() {

        // Ensure hidden elements remain hidden,
        // even when existing CSS uses display:flex/grid.

        const style = document.createElement('style');

        style.textContent = `
            [hidden] {
                display: none !important;
            }
        `;

        document.head.appendChild(style);

        let noticeId = null;

        try {

            if ($('registrationPage')) {

                noticeId = 'registrationNotice';

                await initRegistration();

            } else if ($('paymentPage')) {

                noticeId = 'paymentNotice';

                await initPayment();

            } else if ($('participantPage')) {

                noticeId = 'participantNotice';

                await initParticipant();

            } else if ($('checkInPage')) {

                noticeId = 'attendanceNotice';

                await initCheckIn();

            } else if ($('verificationPage')) {

                noticeId = 'verificationNotice';

                initVerification();

            }

        } catch (error) {

            console.error(
                'Participation initialization:',
                error
            );

            if (noticeId) {

                notice(
                    noticeId,
                    error.message ||
                    'Une erreur est survenue.',
                    'error'
                );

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
