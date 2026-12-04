'use strict';

(() => {
    const byId = id => document.getElementById(id);
    const filters = byId('report-filters');
    const money = new Intl.NumberFormat('fr-DZ', { style: 'currency', currency: 'DZD' });
    const statusLabels = {
        draft: 'Brouillon', pending_N1: 'En validation N1', pending_N4: 'En validation N4',
        pending_N2: 'En validation N2', pending_N3: 'En validation N3',
        rejected: 'Refusée', published: 'Publiée', completed: 'Terminée',
        submitted: 'Soumises', under_review: 'En évaluation', accepted: 'Acceptées',
        revision_required: 'En révision'
    };
    const categoryLabels = {
        presenter: 'Présentateurs', listener: 'Auditeurs', student: 'Étudiants'
    };
    let report;
    let typeLabels;

    function breakdown(counts, labels) {
        return Object.entries(counts).map(([key, value]) => `${labels[key] || key} ${value}`).join(', ') || '0';
    }

    function renderEvents() {
        const { faculty, kind, since, until } = Object.fromEntries(new FormData(filters));
        const visible = report.events.filter(event =>
            (!faculty || event.faculty_id === faculty) &&
            (!kind || event.type === kind) &&
            (!since || event.end_date >= since) &&
            (!until || event.start_date <= until)
        );

        byId('event-rows').replaceChildren(...visible.map(event => {
            const item = document.createElement('li');
            const link = document.createElement('a');
            const overview = document.createElement('p');
            link.href = '/events/validation.html?id=' + encodeURIComponent(event.id);
            link.textContent = event.title;
            overview.textContent = [
                typeLabels[event.type] || event.type, statusLabels[event.status] || event.status,
                `${event.start_date} – ${event.end_date}`, `${event.registered} inscrit(s)`,
                event.budget_forecast == null ? 'Budget non renseigné' : money.format(event.budget_forecast)
            ].join(' · ');
            item.append(link, overview);

            const metrics = event.organizer_metrics;
            if (metrics) {
                const detail = document.createElement('p');
                const rate = event.registered ? Math.round(100 * metrics.paid / event.registered) : 0;
                detail.textContent = [
                    `Soumissions : ${breakdown(metrics.submissions, statusLabels)}`,
                    `Évaluations : ${metrics.reviews.completed}/${metrics.reviews.assigned}`,
                    `Inscrits : ${breakdown(metrics.registration_categories, categoryLabels)}`,
                    `Payés : ${metrics.paid} (${rate} %)`,
                    `Présents : ${metrics.attended}`,
                    `Recettes : ${money.format(metrics.revenue)}`
                ].join(' · ');
                item.append(detail);
            }
            return item;
        }));
        byId('report-status').textContent = visible.length ? '' : 'Aucune manifestation pour ces filtres.';
    }

    async function init() {
        const [dashboard, reference] = await Promise.all([
            apiFetch('/api/events/dashboard'), apiFetch('/api/events/reference')
        ]);
        report = dashboard;
        typeLabels = Object.fromEntries(reference.types.map(type => [type.code, type.label]));
        if (report.role === 'rectorat') {
            const rules = byId('report-rules-form');
            const rulesStatus = byId('report-rules-status');
            const scopes = { local: 'Locale', national: 'Nationale', international: 'Internationale' };
            for (const [scope, days] of Object.entries(reference.minimum_days)) {
                const row = document.createElement('p');
                const label = document.createElement('label');
                const input = document.createElement('input');
                const save = document.createElement('button');
                input.type = 'number';
                input.min = '0';
                input.max = '730';
                input.value = days;
                input.required = true;
                label.append(scopes[scope] + ' (jours) ', input);
                save.type = 'button';
                save.textContent = 'Enregistrer';
                save.addEventListener('click', async () => {
                    if (!input.reportValidity()) return;
                    try {
                        await apiFetch('/api/events/reference/minimum-days', {
                            method: 'PUT', body: JSON.stringify({ scope, days: input.valueAsNumber })
                        });
                        rulesStatus.textContent = 'Délai enregistré.';
                    } catch (error) {
                        rulesStatus.textContent = error.message;
                    }
                });
                row.append(label, save);
                rules.append(row);
            }
            rules.addEventListener('submit', event => event.preventDefault());
            byId('report-rules').hidden = false;
        }
        const home = { dean: 'dean.html', rectorat: 'rector.html' };
        byId('report-back').href = '/events/' + (home[report.role] || 'organizer.html');
        byId('report-faculty-label').hidden = report.faculties.length < 2;
        byId('faculty-report').hidden = report.faculties.length === 0;
        for (const faculty of report.faculties) {
            filters.elements.faculty.add(new Option(faculty.name, faculty.id));
            const row = document.createElement('tr');
            const heading = document.createElement('th');
            heading.scope = 'row';
            heading.textContent = faculty.name;
            row.append(heading);
            for (const value of [faculty.events, faculty.national, faculty.international,
                faculty.registered, money.format(faculty.budget_forecast)]) {
                const cell = document.createElement('td');
                cell.textContent = value;
                row.append(cell);
            }
            byId('faculty-rows').append(row);
        }
        for (const [code, label] of Object.entries(typeLabels)) {
            filters.elements.kind.add(new Option(label, code));
        }
        filters.addEventListener('change', renderEvents);
        filters.addEventListener('submit', event => event.preventDefault());
        byId('event-report').hidden = false;
        renderEvents();
    }

    init().catch(error => { byId('report-status').textContent = error.message; });
})();
