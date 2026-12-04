'use strict';

(() => {
    const API = '/api/evaluation';
    const $ = id => document.getElementById(id);

    const statuses = {
        pending: 'En attente',
        accepted: 'Acceptée',
        declined: 'Déclinée',
        rejected: 'Refusée',
        completed: 'Évaluée',
        submitted: 'Soumise',
        under_review: 'En cours d’évaluation',
        revision_required: 'Révision demandée'
    };

    const decisions = {
        accept: 'Acceptation',
        reject: 'Refus',
        revision: 'Révision mineure'
    };

    function element(tag, className = '', text = '') {
        const node = document.createElement(tag);
        node.className = className;
        node.textContent = text;
        return node;
    }

    function request(path, method = 'GET', body) {
        return apiFetch(API + path, {
            method,
            ...(body !== undefined
                ? { body: JSON.stringify(body) }
                : {})
        });
    }

    function date(value) {
        return value
            ? new Date(value).toLocaleDateString('fr-DZ', {
                timeZone: 'Africa/Algiers'
            })
            : 'Non définie';
    }

    function score(value) {
        return value == null ? '— / 20' : `${value} / 20`;
    }

    function message(text, error = false) {
        let box = $('evaluationMessage');

        if (!box) {
            box = element('p');
            box.id = 'evaluationMessage';
            box.setAttribute('role', 'status');
            document.querySelector('main').prepend(box);
        }

        box.textContent = text;
        box.style.color = error ? '#b91c1c' : '#166534';
        box.style.padding = '12px';
    }

    function button(text, action, secondary = false) {
        const btn = element(
            'button',
            secondary ? 'btn btn-secondary' : 'btn btn-primary',
            text
        );

        btn.type = 'button';

        btn.addEventListener('click', async () => {
            btn.disabled = true;

            try {
                await action();
            } catch (error) {
                message(error.message, true);
            } finally {
                btn.disabled = false;
            }
        });

        return btn;
    }

    function empty(container, text) {
        container.replaceChildren(
            element('p', 'empty-state', text)
        );
    }

    // Committee invitations
    async function loadInvitations(role, refresh) {
        const invitations = await request('/invitations');

        let container = $('committeeInvitations');

        if (!container) {
            container = element('section', 'paper-list');
            container.id = 'committeeInvitations';

            const target =
                $('submissionsList') ||
                $('presidentSubmissions');

            target.before(container);
        }

        container.replaceChildren();

        const items = invitations.filter(
            item => item.role === role
        );

        if (!items.length) return;

        container.append(
            element('h2', '', 'Invitations au comité')
        );

        for (const item of items) {
            const card = element('article', 'paper-card');

            card.append(
                element('h3', '', item.event_title),
                element(
                    'p',
                    '',
                    statuses[item.status] || item.status
                )
            );

            if (item.status === 'pending') {
                const actions = element('div', 'review-actions');

                for (const [label, response] of [
                    ['Accepter', 'accepted'],
                    ['Refuser', 'rejected']
                ]) {
                    actions.append(button(label, async () => {
                        await request(
                            `/invitations/${item.id}`,
                            'PATCH',
                            { response }
                        );

                        message('Réponse enregistrée.');
                        await refresh();
                    }, response === 'rejected'));
                }

                card.append(actions);
            }

            container.append(card);
        }
    }

    // Reviewer dashboard
    async function initReviewer() {
        const list = $('submissionsList');
        const filter = $('statusFilter');
        let assignments = [];

        function render() {
            list.replaceChildren();

            const selected = filter?.value || 'all';

            const items = assignments.filter(item =>
                selected === 'all' ||
                item.status === selected ||
                (
                    selected === 'pending' &&
                    item.status === 'accepted'
                )
            );

            if (!items.length) {
                empty(list, 'Aucune communication à afficher.');
                return;
            }

            for (const item of items) {
                const card = element('article', 'review-card');
                const main = element('div', 'review-card-main');
                const actions = element('div', 'review-card-status');

                main.append(
                    element(
                        'div',
                        'submission-id',
                        `SUB-${item.number}`
                    ),
                    element(
                        'h3',
                        '',
                        item.title || 'Communication anonyme'
                    ),
                    element(
                        'p',
                        'submission-meta',
                        item.event_title
                    ),
                    element(
                        'p',
                        '',
                        `Date limite : ${date(item.due_date)}`
                    )
                );

                actions.append(element(
                    'span',
                    `status-badge status-${item.status}`,
                    item.status === 'accepted'
                        ? 'À évaluer'
                        : statuses[item.status]
                ));

                if (item.status === 'pending') {
                    for (const [label, response] of [
                        ['Accepter', 'accepted'],
                        ['Déclarer un conflit', 'declined']
                    ]) {
                        actions.append(button(label, async () => {
                            await request(
                                `/assignments/${item.assignment_id}`,
                                'PATCH',
                                { response }
                            );

                            await refresh();
                        }, response === 'declined'));
                    }
                }

                if (['accepted', 'completed'].includes(item.status)) {
                    const link = element(
                        'a',
                        'btn btn-primary',
                        item.status === 'completed'
                            ? 'Consulter'
                            : 'Évaluer'
                    );

                    link.href = '/evaluation/review-paper.html?id=' +
                        encodeURIComponent(item.assignment_id);

                    actions.append(link);
                }

                if (item.status === 'completed') {
                    actions.append(
                        element('strong', '', score(item.total_score))
                    );
                }

                card.append(main, actions);
                list.append(card);
            }
        }

        async function refresh() {
            assignments = await request('/assignments');

            const values = [
                assignments.length,
                assignments.filter(item =>
                    ['pending', 'accepted'].includes(item.status)
                ).length,
                assignments.filter(item =>
                    item.status === 'completed'
                ).length
            ];

            document.querySelectorAll('.stat-card strong')
                .forEach((node, index) => {
                    node.textContent = values[index] ?? 0;
                });

            render();
            await loadInvitations('reviewer', refresh);
        }

        filter?.addEventListener('change', render);

        await refresh();
    }

    // Review form
    async function initReview() {
        const id = new URLSearchParams(location.search).get('id');

        if (!id) {
            throw new Error('Communication introuvable.');
        }

        const data = await request(
            `/assignments/${encodeURIComponent(id)}`
        );

        const form = $('evaluationForm');
        const previous = data.evaluation;
        const completed = data.status === 'completed';

        document.querySelector('.hero-content h1').textContent =
            `Évaluation — SUB-${data.number}`;

        document.querySelector('.submission-card h2').textContent =
            data.title;

        document.querySelector('.submission-card .submission-id')
            .textContent = `SUB-${data.number}`;

        document.querySelector('.submission-card .status-badge')
            .textContent = completed ? 'Évaluée' : 'À évaluer';

        document.querySelector('.submission-card .submission-meta')
            .textContent = 'Communication scientifique';

        document.querySelector('.abstract-content')
            .textContent = data.abstract;

        const keywords = document.querySelector('.keywords');

        keywords.replaceChildren();

        for (const keyword of data.keywords || []) {
            keywords.append(
                element('span', 'keyword', keyword)
            );
        }

        document.querySelector('.deadline-card strong')
            .textContent = date(data.due_date);

        const pdfButton = $('viewPaperBtn');

        pdfButton.removeAttribute('href');
        pdfButton.replaceWith(button('Télécharger le PDF', async () => {
            const { url } = await request(`/assignments/${data.assignment_id}/document-link`);
            await downloadAuthenticatedFile(url, 'communication.pdf');
        }));
        if (!completed) {
            form.before(button('Déclarer un conflit d’intérêt', async () => {
                if (!confirm('Déclarer le conflit et rendre cette attribution ?')) return;
                await request(`/assignments/${data.assignment_id}`, 'PATCH', { response: 'declined' });
                location.href = '/evaluation/reviewer.html';
            }, true));
        }

        document.querySelector('.document-info strong')
            .textContent = 'Document scientifique';

        document.querySelector('.scoring-guide').textContent =
            'Le barème dépend des critères de la manifestation.';

        // Replace demo criteria with database criteria.
        form.querySelectorAll('.evaluation-criterion')
            .forEach(node => node.remove());

        const preview = form.querySelector('.score-preview');
        const criteria = data.criteria || [];
        const inputs = new Map();

        form.querySelector('.evaluation-form-card .card-heading p')
            .textContent = 'Attribuez une note pour chaque critère.';

        for (const criterion of criteria) {
            const row = element('div', 'evaluation-criterion');
            const info = element('div', 'criterion-info');

            info.append(
                element('h3', '', criterion.name),
                element('p', '', criterion.description || ''),
                element(
                    'small',
                    '',
                    `Maximum : ${criterion.max_score} — Poids : ${criterion.weight}`
                )
            );

            const input = element('input', 'score-select');

            input.type = 'number';
            input.min = '0';
            input.max = criterion.max_score;
            input.step = 'any';
            input.required = true;

            input.setAttribute('aria-label', criterion.name);

            input.value =
                previous?.criteria_scores?.[criterion.id] ?? '';

            inputs.set(criterion.id, input);

            row.append(info, input);
            preview.before(row);
        }

        function updateScore() {
            let total = 0;
            let weight = 0;

            for (const criterion of criteria) {
                const input = inputs.get(criterion.id);

                if (!input.value || !input.checkValidity()) {
                    $('globalScore').textContent = '— / 20';
                    return;
                }

                total += Number(input.value) /
                    Number(criterion.max_score) *
                    Number(criterion.weight);

                weight += Number(criterion.weight);
            }

            $('globalScore').textContent = weight
                ? `${(total / weight * 20).toFixed(2)} / 20`
                : '— / 20';
        }

        inputs.forEach(input =>
            input.addEventListener('input', updateScore)
        );

        $('authorComment').value =
            previous?.comments_to_author || '';

        $('confidentialComment').value =
            previous?.confidential_comments || '';

        for (const id of ['authorComment', 'confidentialComment']) {
            const field = $(id);

            function updateCounter() {
                $(id + 'Counter').textContent =
                    `${field.value.length} / ${field.maxLength}`;
            }

            field.addEventListener('input', updateCounter);
            updateCounter();
        }

        form.querySelector(
            '[name="recommendation"][value="minor_revision"]'
        ).value = 'revision';

        form.querySelectorAll('[name="recommendation"]')
            .forEach(input => {
                input.checked =
                    input.value === previous?.recommendation;
            });

        updateScore();

        if (completed) {
            $('globalScore').textContent =
                score(previous?.total_score);

            form.querySelectorAll('input, textarea, button')
                .forEach(node => node.disabled = true);

            message('Cette évaluation a déjà été enregistrée.');
            return;
        }

        if (!criteria.length) {
            $('submitEvaluationBtn').disabled = true;
            message('Aucun critère configuré.', true);
            return;
        }

        form.addEventListener('submit', async event => {
            event.preventDefault();

            const submit = $('submitEvaluationBtn');

            if (submit.disabled || !form.reportValidity()) return;

            const criteria_scores = {};

            inputs.forEach((input, id) => {
                criteria_scores[id] = Number(input.value);
            });

            const recommendation = form.querySelector(
                '[name="recommendation"]:checked'
            )?.value;

            if (!recommendation) {
                message('Choisissez une recommandation.', true);
                return;
            }

            submit.disabled = true;

            try {
                const result = await request(
                    `/assignments/${encodeURIComponent(id)}/review`,
                    'POST',
                    {
                        criteria_scores,
                        recommendation,
                        comments_to_author: $('authorComment').value.trim(),
                        confidential_comments:
                            $('confidentialComment').value.trim()
                    }
                );

                alert(
                    'Évaluation enregistrée. Score : ' +
                    score(result.total_score)
                );

                location.href = '/evaluation/reviewer.html';

            } catch (error) {
                message(error.message, true);
                submit.disabled = false;
            }
        });
    }

    // President dashboard
    async function initPresident() {
        const list = $('presidentSubmissions');
        const filter = $('decisionFilter');
        let submissions = [];

        $('decisionPanel')?.remove();

        function render() {
            list.replaceChildren();

            const selected = filter?.value || 'all';

            const items = submissions.filter(item =>
                selected === 'all' ||
                selected === item.status ||
                selected === item.decision ||
                (
                    selected === 'pending' &&
                    ['submitted', 'under_review'].includes(item.status)
                )
            );

            if (!items.length) {
                empty(list, 'Aucune communication à afficher.');
                return;
            }

            for (const item of items) {
                const card = element(
                    'article',
                    'president-review-card'
                );

                const main = element('div', 'president-card-main');
                const actions = element('div', 'president-card-decision');

                main.append(
                    element('span', 'submission-id', `SUB-${item.number}`),
                    element('h3', '', item.title),
                    element('p', '', item.event_title),
                    element(
                        'p',
                        '',
                        `${item.completed_reviews}/${item.required_reviews} évaluations terminées`
                    ),
                    element(
                        'strong',
                        '',
                        `Moyenne : ${score(item.average_score)}`
                    )
                );

                actions.append(element(
                    'span',
                    'decision-badge',
                    statuses[item.status] || item.status
                ));

                const active = ['submitted', 'under_review']
                    .includes(item.status);

                if (
                    active &&
                    item.assigned_reviews < item.required_reviews
                ) {
                    actions.append(button(
                        'Attribuer les évaluateurs',
                        async () => {
                            const result = await request(
                                `/president/submissions/${item.id}/assign`,
                                'POST'
                            );

                            message(result.message);
                            await refresh();
                        }
                    ));
                }

                const reviews = element('details');
                reviews.append(
                    element('summary', '', 'Consulter les évaluations')
                );

                for (const [index, review] of
                    (item.evaluations || []).entries()) {

                    const block = element('div', 'paper-card');

                    block.append(
                        element('h3', '', `Évaluation ${index + 1}`),
                        element('p', '', score(review.total_score)),
                        element(
                            'p',
                            '',
                            decisions[review.recommendation] || '—'
                        ),
                        element(
                            'p',
                            '',
                            `Auteur : ${review.comments_to_author || '—'}`
                        ),
                        element(
                            'p',
                            '',
                            `Confidentiel : ${review.confidential_comments || '—'}`
                        )
                    );

                    reviews.append(block);
                }

                main.append(reviews);

                const ready =
                    item.status === 'under_review' &&
                    item.completed_reviews >= item.required_reviews &&
                    item.completed_reviews === item.assigned_reviews;

                if (item.status === 'under_review' && item.assigned_reviews > item.completed_reviews) {
                    actions.append(button('Relancer les évaluateurs', async () => {
                        const result = await request(`/president/submissions/${item.id}/remind`, 'POST');
                        message(result.count ? `${result.count} évaluateur(s) relancé(s).` : 'Aucune nouvelle relance.');
                    }, true));
                }

                if (ready) {
                    const comment = element('textarea');

                    comment.placeholder = 'Commentaire de décision';
                    comment.maxLength = 3000;
                    comment.rows = 4;

                    actions.append(comment);

                    for (const [value, label, acceptedFormat] of [
                        ['accept', 'Accepter en oral', 'oral'],
                        ['accept', 'Accepter en poster', 'poster'],
                        ['revision', decisions.revision],
                        ['reject', decisions.reject]
                    ]) {
                        actions.append(button(label, async () => {
                            if (
                                value !== 'accept' &&
                                !comment.value.trim()
                            ) {
                                throw new Error(
                                    'Un commentaire est obligatoire.'
                                );
                            }

                            if (!confirm('Confirmer cette décision ?')) {
                                return;
                            }

                            await request(
                                `/president/submissions/${item.id}/decision`,
                                'POST',
                                {
                                    decision: value,
                                    accepted_format: acceptedFormat,
                                    comment: comment.value.trim()
                                }
                            );

                            message('Décision enregistrée.');
                            await refresh();
                        }, value !== 'accept'));
                    }
                }

                card.append(main, actions);
                list.append(card);
            }
        }

        async function refresh() {
            submissions = await request('/president/submissions');

            render();
            await loadInvitations('president', refresh);
        }

        filter?.addEventListener('change', render);

        await refresh();
    }

    // Initialize the current page.
    document.addEventListener('DOMContentLoaded', async () => {
        const main = document.querySelector('main');

        if (!main) return;

        main.hidden = true;

        try {
            const user = await requireAuth();

            if (!user) return;

            if ($('evaluationForm')) {
                await initReview();
            } else if ($('presidentSubmissions')) {
                await initPresident();
            } else if ($('submissionsList')) {
                await initReviewer();
            }

            main.hidden = false;

        } catch (error) {
            main.replaceChildren();
            main.hidden = false;
            message(error.message, true);
        }
    });
})();
