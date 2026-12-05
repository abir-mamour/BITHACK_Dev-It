'use strict';

(function () {

    function initNavbar() {

        const container = document.getElementById('navbar');

        if (!container) return;

        if (container.dataset.navbarInitialized) return;

        container.dataset.navbarInitialized = 'true';

        container.classList.add('dashboard-header');

        const brand = document.createElement('div');
        brand.className = 'logo-area';

        const logo = document.createElement('img');

        logo.src = '/shared/images/university-logo.png';
        logo.alt = 'Université Badji Mokhtar - Annaba';
        logo.className = 'ubma-university-logo';

        const title = document.createElement('div');

        title.className = 'platform-name';
        title.textContent = 'Manifestations scientifiques';

        brand.append(logo, title);

        const navigation = document.createElement('nav');
        navigation.className = 'ubma-header-actions';
        navigation.setAttribute('aria-label', 'Navigation principale');

        const events = document.createElement('a');

        events.href = '/submissions/index.html';
        events.textContent = 'Manifestations';
        events.className = 'ubma-header-button';

        const account = document.createElement('a');

        account.href = '/shared/login.html';
        account.className = 'ubma-header-button ubma-account-button';
        const accountIcon = document.createElement('span');
        accountIcon.className = 'ubma-account-icon';
        accountIcon.setAttribute('aria-hidden', 'true');
        const accountLabel = document.createElement('span');
        accountLabel.className = 'ubma-account-label';
        accountLabel.textContent = 'Mon espace';
        account.append(accountIcon, accountLabel);

        navigation.append(events);
        if (!sessionStorage.getItem('access_token')) {
            navigation.append(account);
        } else if (!document.querySelector('.ubma-fixed-sidebar')) {
            const role = typeof getCurrentUser === 'function' ? getCurrentUser()?.role : null;
            if (role && typeof dashboards !== 'undefined' && Object.hasOwn(dashboards, role)) {
                account.href = role === 'participant' ? '/participation/participant.html' : dashboards[role];
                navigation.append(account);
            }
        }

        container.replaceChildren(brand, navigation);
    }

    if (document.readyState === 'loading') {

        document.addEventListener(
            'DOMContentLoaded',
            initNavbar,
            { once: true }
        );

    } else {

        initNavbar();
    }

})();
