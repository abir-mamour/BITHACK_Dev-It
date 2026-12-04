'use strict';

(() => {
    const eventId = new URLSearchParams(location.search).get('eventId');
    const api = `/api/program/${encodeURIComponent(eventId)}`;
    const form = document.getElementById('program-form');
    const status = document.getElementById('program-status');
    const list = document.getElementById('program-sessions');
    const communications = document.getElementById('session-communications');
    const deleteButton = document.getElementById('delete-session');
    const dateFormat = new Intl.DateTimeFormat('fr-DZ', {
        dateStyle: 'short', timeStyle: 'short', timeZone: 'Africa/Algiers'
    });
    let program;
    let currentSession;

    function renderCommunications() {
        const checked = new Set([
            ...form.querySelectorAll('[name="submission_ids"]:checked')
        ].map(input => input.value));
        const saved = new Set(currentSession?.communications.filter(item => !item.withdrawn).map(item => item.id));
        const kind = form.elements.kind.value;
        const eligible = program.accepted.filter(item =>
            kind !== 'keynote' && (!item.format || item.format === kind) &&
            (!item.session_id || item.session_id === currentSession?.id)
        );

        communications.replaceChildren(...eligible.map(item => {
            const label = document.createElement('label');
            const checkbox = document.createElement('input');
            const row = document.createElement('p');
            checkbox.type = 'checkbox';
            checkbox.name = 'submission_ids';
            checkbox.value = item.id;
            checkbox.checked = checked.has(item.id) || saved.has(item.id);
            label.append(checkbox, ' ' + item.title);
            row.append(label);
            return row;
        }));

        if (!eligible.length) communications.textContent = 'Aucune communication disponible.';
    }

    function dateTimeInput(value) {
        return new Date(Date.parse(value) + 3600000).toISOString().slice(0, 16);
    }

    function selectSession(session) {
        currentSession = session;
        form.reset();
        communications.replaceChildren();
        document.getElementById('session-heading').textContent =
            session ? 'Modifier la session' : 'Nouvelle session';
        deleteButton.hidden = !session;
        if (session) {
            for (const field of ['title', 'kind', 'room', 'chair', 'video_url', 'guest_name', 'guest_affiliation', 'guest_title', 'guest_email']) {
                form.elements[field].value = session[field] || '';
            }
            form.elements.starts_at.value = dateTimeInput(session.starts_at);
            form.elements.ends_at.value = dateTimeInput(session.ends_at);
            form.elements.guest_remote.checked = session.guest_remote;
        }
        form.elements.room.required = program.format === 'in_person';
        form.elements.room.disabled = program.format === 'online';
        form.elements.video_url.required = program.format !== 'in_person';
        renderCommunications();
    }

    async function refresh() {
        program = await apiFetch(api + '/manage');
        document.getElementById('program-title').textContent = program.title + ' — Programme';
        list.replaceChildren(...program.sessions.map(session => {
            const item = document.createElement('li');
            const button = document.createElement('button');
            button.type = 'button';
            button.textContent = `${dateFormat.format(new Date(session.starts_at))} — ${session.title}`;
            button.addEventListener('click', () => selectSession(session));
            item.append(button);
            for (const format of ['csv', 'pdf']) {
                const exportButton = document.createElement('button');
                exportButton.type = 'button';
                exportButton.textContent = 'Émargement ' + format.toUpperCase();
                exportButton.addEventListener('click', () => {
                    const url = `/api/participation/events/${encodeURIComponent(eventId)}/participants/export`;
                    downloadAuthenticatedFile(`${url}?format=${format}&session_id=${session.id}`, `emargement.${format}`)
                        .catch(error => { status.textContent = error.message; });
                });
                item.append(' ', exportButton);
            }
            const withdrawn = session.communications.filter(communication => communication.withdrawn);
            if (withdrawn.length) {
                const message = document.createElement('small');
                message.textContent = ` Retirées : ${withdrawn.map(item => item.title).join(', ')}`;
                item.append(message);
            }
            return item;
        }));
        selectSession();
        form.hidden = false;
    }

    async function save(remove = false) {
        const reason = form.elements.reason.value.trim();
        if (!reason) {
            form.elements.reason.reportValidity();
            return;
        }
        const data = new FormData(form);
        const session = remove ? null : {
            ...Object.fromEntries(data),
            starts_at: data.get('starts_at') + ':00+01:00',
            ends_at: data.get('ends_at') + ':00+01:00',
            guest_remote: data.has('guest_remote'),
            guest_consent: data.has('guest_consent'),
            submission_ids: data.getAll('submission_ids')
        };
        form.querySelector('button[type="submit"]').disabled = true;
        deleteButton.disabled = true;
        status.textContent = 'Enregistrement…';
        try {
            await apiFetch(api + '/sessions', {
                method: 'PUT',
                body: JSON.stringify({ id: currentSession?.id, session, reason })
            });
            await refresh();
            status.textContent = remove ? 'Session supprimée.' : 'Session publiée.';
        } catch (error) {
            status.textContent = error.message;
        } finally {
            form.querySelector('button[type="submit"]').disabled = false;
            deleteButton.disabled = false;
        }
    }

    form.elements.kind.addEventListener('change', renderCommunications);
    form.addEventListener('submit', event => {
        event.preventDefault();
        save();
    });
    document.getElementById('reset-session').addEventListener('click', () => selectSession());
    deleteButton.addEventListener('click', () => save(true));

    Promise.all([
        refresh(),
        apiFetch('/api/events/rooms?event_id=' + encodeURIComponent(eventId)).then(rooms => {
            document.getElementById('program-rooms').replaceChildren(...rooms.map(room => new Option(room.name)));
        })
    ]).catch(error => { status.textContent = error.message; });
})();
