const notificationStatus = document.getElementById('notification-status');
const notificationItems = document.getElementById('notification-items');
const previousNotifications = document.getElementById('previous-notifications');
const nextNotifications = document.getElementById('next-notifications');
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
            const title = document.createElement('strong');
            const message = document.createElement('p');
            title.textContent = notification.title;
            message.textContent = notification.message;
            item.append(title, message);

            if (notification.target_path?.startsWith('/') &&
                new URL(notification.target_path, location.origin).origin === location.origin) {
                const link = document.createElement('a');
                link.href = notification.target_path;
                link.textContent = 'Ouvrir';
                item.append(link, ' ');
            }

            if (!notification.is_read) {
                const markRead = document.createElement('button');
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
                item.append(markRead);
            }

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

if (getToken()) {
    loadNotifications();
} else {
    window.location.replace('/shared/login.html');
}
