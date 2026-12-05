const notificationStatus = document.getElementById('notification-status');
const notificationItems = document.getElementById('notification-items');
const previousNotifications = document.getElementById('previous-notifications');
const nextNotifications = document.getElementById('next-notifications');
const notificationDashboard = document.getElementById('notification-dashboard');
const notificationDate = new Intl.DateTimeFormat('fr-DZ', {
    dateStyle: 'medium', timeStyle: 'short', timeZone: 'Africa/Algiers'
});
let notificationPage = 1;

async function loadNotifications(page = notificationPage) {
    try {
        const result = await apiFetch(`/api/notifications?page=${page}`);
        notificationPage = page;
        notificationStatus.textContent = result.items.length
            ? `${result.unread} non lue(s)`
            : 'Aucune notification.';

        notificationItems.replaceChildren(...result.items.map(notification => {
            const item = document.createElement('li');
            const header = document.createElement('header');
            const title = document.createElement('h3');
            const metadata = document.createElement('div');
            const message = document.createElement('p');
            item.className = 'notifications-item';
            header.className = 'notifications-item-heading';
            metadata.className = 'notifications-metadata';
            message.className = 'notifications-message';
            title.textContent = notification.title;
            message.textContent = notification.message;
            if (!notification.is_read) {
                const unread = document.createElement('span');
                unread.className = 'notifications-unread';
                unread.textContent = 'Non lue';
                metadata.append(unread);
                item.classList.add('notifications-item-unread');
            }
            const createdAt = new Date(notification.created_at || '');
            if (Number.isFinite(createdAt.getTime())) {
                const time = document.createElement('time');
                time.dateTime = createdAt.toISOString();
                time.textContent = notificationDate.format(createdAt);
                metadata.append(time);
            }
            header.append(title);
            if (metadata.childElementCount) header.append(metadata);
            item.append(header, message);

            const actions = document.createElement('div');
            actions.className = 'notifications-actions';
            if (notification.target_path?.startsWith('/') &&
                new URL(notification.target_path, location.origin).origin === location.origin) {
                const link = document.createElement('a');
                link.className = 'notifications-button notifications-button-primary';
                link.href = notification.target_path;
                link.textContent = 'Ouvrir';
                actions.append(link);
            }

            if (!notification.is_read) {
                const markRead = document.createElement('button');
                markRead.className = 'notifications-button';
                markRead.type = 'button';
                markRead.textContent = 'Marquer comme lue';
                markRead.addEventListener('click', async () => {
                    markRead.disabled = true;
                    try {
                        await apiFetch(`/api/notifications/${notification.id}/read`, {
                            method: 'PATCH'
                        });
                        await loadNotifications();
                    } catch (error) {
                        notificationStatus.textContent = error.message;
                        markRead.disabled = false;
                    }
                });
                actions.append(markRead);
            }

            if (actions.childElementCount) item.append(actions);
            return item;
        }));

        previousNotifications.disabled = page === 1;
        nextNotifications.disabled = !result.hasMore;
    } catch (error) {
        notificationStatus.textContent = error.message;
    }
}

previousNotifications.addEventListener('click', () => loadNotifications(notificationPage - 1));
nextNotifications.addEventListener('click', () => loadNotifications(notificationPage + 1));
notificationDashboard.addEventListener('click', async () => {
    try {
        const user = getCurrentUser() || await requireAuth();
        if (user.role === 'participant') {
            window.location.href = '/participation/participant.html';
            return;
        }
        redirectToDashboard(user.role);
    } catch (error) {
        notificationStatus.textContent = error.message;
    }
});

if (getToken()) {
    loadNotifications();
} else {
    window.location.replace('/shared/login.html');
}
