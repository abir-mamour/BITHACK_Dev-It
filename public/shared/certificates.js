'use strict';

(() => {
    const status = document.getElementById('certificate-status');
    const list = document.getElementById('certificate-list');
    const endpoint = '/api/participation/certificates';
    const labels = {
        communication_certificate: 'Communication',
        reviewer_certificate: 'Évaluation',
        committee_certificate: 'Comité d’organisation',
        volunteer_certificate: 'Bénévolat'
    };

    apiFetch(endpoint + '/eligible').then(items => {
        status.textContent = items.length ? '' : 'Aucune attestation disponible.';
        for (const item of items) {
            const row = document.createElement('li');
            const button = document.createElement('button');
            button.type = 'button';
            button.textContent = `${labels[item.type]} — ${item.event_title}` +
                (item.type === 'communication_certificate' ? ` — ${item.subject_title}` : '');
            button.addEventListener('click', async () => {
                button.disabled = true;
                status.textContent = '';
                try {
                    await downloadAuthenticatedFile(
                        `${endpoint}/${encodeURIComponent(item.type)}/${encodeURIComponent(item.subject_id)}`,
                        `${item.type}.pdf`, 'POST'
                    );
                } catch (error) {
                    status.textContent = error.message;
                } finally {
                    button.disabled = false;
                }
            });
            row.append(button);
            list.append(row);
        }
    }).catch(error => { status.textContent = error.message; });
})();
