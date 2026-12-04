'use strict';

(() => {
    const eventId = encodeURIComponent(new URLSearchParams(location.search).get('eventId'));
    const endpoint = `/api/participation/events/${eventId}`;
    const status = document.getElementById('organization-status');
    const form = document.getElementById('organization-form');
    const list = document.getElementById('organization-members');
    const links = document.getElementById('organization-links');
    const roles = {
        president: 'Présidence', treasurer: 'Trésorerie', logistics: 'Logistique',
        communication: 'Communication', volunteer: 'Bénévole'
    };

    async function changeMember(email, role, active) {
        status.textContent = '';
        await apiFetch(endpoint + '/organization', {
            method: 'PUT', body: JSON.stringify({ email, role, active })
        });
        await refresh();
    }

    function addLink(text, href) {
        const link = document.createElement('a');
        link.href = href;
        link.textContent = text;
        links.append(link, ' ');
    }

    async function refresh() {
        const organization = await apiFetch(endpoint + '/organization');
        document.getElementById('organization-title').textContent = `${organization.title} — Comité d’organisation`;
        form.hidden = !organization.is_owner;
        list.replaceChildren(...organization.members.map(member => {
            const row = document.createElement('li');
            row.textContent = `${member.name} · ${roles[member.role]}`;
            if (organization.is_owner) {
                const remove = document.createElement('button');
                remove.type = 'button';
                remove.textContent = 'Retirer';
                remove.addEventListener('click', () => {
                    changeMember(member.email, member.role, false)
                        .catch(error => { status.textContent = error.message; });
                });
                row.append(' ', remove);
            }
            return row;
        }));
        links.replaceChildren();
        const access = new Set(organization.members.map(member => member.role));
        if (organization.is_owner || access.has('communication')) {
            addLink('Page publique', '/submissions/event-details.html?id=' + eventId);
        }
        if (organization.is_owner || access.has('logistics') || access.has('volunteer')) {
            addLink('Accueil et pointage', '/participation/check-in.html?eventId=' + eventId);
        }
        if (organization.is_owner || access.has('treasurer')) {
            for (const format of ['csv', 'pdf']) {
                const button = document.createElement('button');
                button.type = 'button';
                button.textContent = 'Participants ' + format.toUpperCase();
                button.addEventListener('click', () => {
                    downloadAuthenticatedFile(endpoint + '/participants/export?format=' + format,
                        'participants.' + format)
                        .catch(error => { status.textContent = error.message; });
                });
                links.append(button, ' ');
            }
        }
    }

    form.addEventListener('submit', event => {
        event.preventDefault();
        const data = new FormData(form);
        changeMember(data.get('email'), data.get('role'), true)
            .then(() => form.reset())
            .catch(error => { status.textContent = error.message; });
    });
    refresh().catch(error => { status.textContent = error.message; });
})();
