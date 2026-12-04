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

        navigation.className = 'profile';
        navigation.setAttribute('aria-label', 'Navigation principale');

        const events = document.createElement('a');

        events.href = '/submissions/index.html';
        events.textContent = 'Manifestations';
        events.className = 'secondary-button';

        const account = document.createElement('a');

        account.href = '/shared/login.html';
        account.textContent = 'Mon espace';
        account.className = 'secondary-button';

        navigation.append(events, account);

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