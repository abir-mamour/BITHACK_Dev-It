'use strict';

(() => {

    const $ = id => document.getElementById(id);

    const roleLabels = {
        president: 'Président du comité',
        reviewer: 'Évaluateur'
    };

    const invitationLabels = {
        pending: 'Invitation en attente',
        accepted: 'Invitation acceptée',
        rejected: 'Invitation refusée'
    };

    const eventStatusLabels = {
        draft: 'Brouillon',
        pending_N2: 'En attente N2',
        pending_N3: 'En attente N3',
        published: 'Publié',
        rejected: 'Refusé',
        completed: 'Terminé'
    };

    let selectedEventId = null;
    let busy = false;
    let requestVersion = 0;
    let readOnly = false;

    function notify(message, isError = false) {
        const element = $('pageMessage');

        element.hidden = !message;
        element.textContent = message;

        element.style.padding = '15px';
        element.style.borderRadius = '8px';

        element.style.backgroundColor = isError
            ? 'var(--night-error-surface, #FFF0EE)'
            : 'var(--night-positive-surface, #E8F5E9)';

        element.style.color = isError
            ? 'var(--night-error, #A93226)'
            : 'var(--night-positive, #25633D)';
    }

    function setBusy(value) {
        busy = value;

        $('eventSelect').disabled = value;

        $('committeeForm')
            .querySelectorAll('input, select, button')
            .forEach(element => {
                element.disabled = value;
            });

        $('memberList')
            .querySelectorAll('button')
            .forEach(button => {
                button.disabled = value;
            });
    }

    function createElement(tag, text, className) {
        const element = document.createElement(tag);

        if (text !== undefined) {
            element.textContent = text;
        }

        if (className) {
            element.className = className;
        }

        return element;
    }

    async function loadEvents(user) {
        let events;
        if (readOnly) {
            const report = await apiFetch('/api/events/dashboard');
            const faculties = new Set(report.faculties.map(faculty => faculty.id));
            events = report.events.filter(event => faculties.has(event.faculty_id) && event.status !== 'draft');
        } else {
            const available = await apiFetch('/api/events');
            if (!Array.isArray(available)) throw new Error('Format des manifestations invalide.');
            events = available.filter(event => event.organizer_id === user.id);
        }

        const select = $('eventSelect');

        select.replaceChildren();

        select.appendChild(
            new Option(
                'Choisir une manifestation',
                ''
            )
        );

        events.forEach(event => {

            const status =
                eventStatusLabels[event.status]
                || event.status;

            select.appendChild(
                new Option(
                    `${event.title} — ${status}`,
                    event.id
                )
            );

        });

        if (events.length === 0) {

            select.disabled = true;

            notify(
                readOnly ? 'Aucune manifestation de votre faculté à consulter.'
                    : 'Vous devez créer une manifestation avant de constituer son comité.'
            );

            return;
        }

        select.disabled = false;

        const requestedId =
            new URLSearchParams(window.location.search)
                .get('id');

        const matchingEvent = events.find(
            event => event.id === requestedId
        );

        if (matchingEvent) {
            select.value = matchingEvent.id;

        } else if (events.length === 1) {
            select.value = events[0].id;
        }

        if (select.value) {
            await selectEvent(select.value);
        }
    }

    async function selectEvent(eventId) {
        selectedEventId = eventId || null;

        $('committeeContent').hidden = true;

        $('memberList').replaceChildren();

        $('committeeForm').reset();

        notify('');

        if (!selectedEventId) {
            requestVersion++;
            return;
        }

        await loadMembers();
    }

    async function loadMembers() {
        const eventId = selectedEventId;
        const version = ++requestVersion;

        if (!eventId) return;

        $('committeeContent').hidden = true;

        try {
            const members = await apiFetch(
                `/api/committee/${encodeURIComponent(eventId)}`
            );

            if (version !== requestVersion) return;

            if (!Array.isArray(members)) {
                throw new Error(
                    'Format du comité invalide.'
                );
            }

            renderMembers(members);

            $('committeeContent').hidden = false;

        } catch (error) {

            if (version === requestVersion) {
                notify(error.message, true);
            }
        }
    }

    function renderMembers(members) {
        const container = $('memberList');

        container.replaceChildren();

        $('memberCount').textContent =
            `${members.length} membre(s)`;

        if (members.length === 0) {

            container.appendChild(
                createElement(
                    'p',
                    'Aucun membre ajouté pour le moment.',
                    'queue-empty'
                )
            );

            return;
        }

        members.forEach(member => {

            const card = createElement(
                'article',
                undefined,
                'event-card'
            );

            const info = createElement(
                'div',
                undefined,
                'event-info'
            );

            const name =
                member.member_name
                || member.full_name
                || member.member_email
                || 'Membre';

            const email =
                member.member_email
                || member.email
                || '';

            info.appendChild(
                createElement('h3', name)
            );

            info.appendChild(
                createElement(
                    'span',
                    roleLabels[member.role] || member.role,
                    'role-badge'
                )
            );

            if (email) info.appendChild(createElement('p', email));

            info.appendChild(
                createElement(
                    'p',
                    `Affiliation : ${member.affiliation || '—'}`
                )
            );

            info.appendChild(
                createElement(
                    'p',
                    member.is_external
                        ? 'Membre externe'
                        : 'Membre interne'
                )
            );

            info.appendChild(
                createElement(
                    'p',
                    invitationLabels[member.invitation_status]
                    || 'Statut non renseigné'
                )
            );

            card.append(info);
            if (!readOnly) {
                const removeButton = createElement('button', 'Retirer', 'reject-button');
                removeButton.type = 'button';
                removeButton.disabled = busy || !member.id;
                removeButton.addEventListener('click', () => removeMember(member.id, name));
                card.append(removeButton);
            }

            container.appendChild(card);

        });
    }

    async function addMember(event) {
        event.preventDefault();

        if (!selectedEventId || busy) return;

        const form = $('committeeForm');

        if (!form.reportValidity()) return;

        const payload = {

            member_name:
                $('memberName').value.trim(),

            member_email:
                $('memberEmail').value.trim().toLowerCase(),

            affiliation:
                $('memberAffiliation').value.trim(),

            role:
                $('memberRole').value,

            is_external:
                $('memberType').value === 'external'

        };

        if (
            !payload.member_name ||
            !payload.member_email ||
            !payload.affiliation
        ) {
            notify(
                'Veuillez remplir tous les champs obligatoires.',
                true
            );

            return;
        }

        const eventId = selectedEventId;

        setBusy(true);

        notify('');

        try {

            const result = await apiFetch(
                `/api/committee/${encodeURIComponent(eventId)}`,
                {
                    method: 'POST',
                    body: JSON.stringify(payload)
                }
            );

            form.reset();

            notify(
                result.message || 'Membre ajouté au comité.'
            );

            await loadMembers();

        } catch (error) {

            notify(error.message, true);

        } finally {

            setBusy(false);
        }
    }

    async function removeMember(memberId, name) {
        if (!selectedEventId || !memberId || busy) return;

        const confirmed = window.confirm(
            `Retirer ${name} du comité scientifique ?`
        );

        if (!confirmed) return;

        const eventId = selectedEventId;

        setBusy(true);

        notify('');

        try {

            const result = await apiFetch(
                `/api/committee/${encodeURIComponent(eventId)}/${encodeURIComponent(memberId)}`,
                {
                    method: 'DELETE'
                }
            );

            notify(
                result.message || 'Membre retiré du comité.'
            );

            await loadMembers();

        } catch (error) {

            notify(error.message, true);

        } finally {

            setBusy(false);
        }
    }

    async function init() {

        try {

            const user = await requireAuth([
                'organizer',
                'lab_director',
                'dean'
            ]);

            if (!user) return;
            readOnly = user.role === 'dean';
            if (readOnly) {
                document.querySelectorAll('a[href="/events/organizer.html"]').forEach(link => {
                    link.href = '/events/dean.html';
                });
                $('committeeOwnerEvents').hidden = true;
                $('committeeEditor').hidden = true;
                $('committeeIntro').textContent = 'Consultez les comités scientifiques et leurs invitations pour les manifestations de votre faculté.';
                document.querySelector('.profile-role').textContent = 'Doyen';
            }

            $('profileName').textContent =
                user.full_name
                || user.email
                || 'Organisateur';

            $('eventSelect').addEventListener(
                'change',
                event => selectEvent(event.target.value)
            );

            if (!readOnly) $('committeeForm').addEventListener('submit', addMember);

            await loadEvents(user);

        } catch (error) {

            notify(error.message, true);
        }
    }

    init();

})();
