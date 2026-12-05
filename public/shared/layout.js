'use strict';

(function () {

    function installAccountControls(header) {
        if (!sessionStorage.getItem('access_token')) return;

        let actions = header.querySelector('.ubma-header-actions');
        if (!actions) {
            actions = document.createElement('div');
            actions.className = 'ubma-header-actions';
            (header.querySelector('.profile') || header).append(actions);
        }
        if (actions.querySelector('.ubma-notification-bell')) return;

        const bell = document.createElement('a');
        bell.href = '/shared/notifications.html';
        bell.className = 'ubma-header-button ubma-notification-bell';
        bell.setAttribute('aria-label', 'Notifications');
        bell.title = 'Notifications';

        const svgNamespace = 'http://www.w3.org/2000/svg';
        const icon = document.createElementNS(svgNamespace, 'svg');
        icon.setAttribute('viewBox', '0 0 24 24');
        icon.setAttribute('aria-hidden', 'true');
        icon.setAttribute('focusable', 'false');
        const outline = document.createElementNS(svgNamespace, 'path');
        outline.setAttribute('d', 'M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9m-8 12a2 2 0 0 0 4 0');
        icon.append(outline);
        bell.append(icon);
        actions.append(bell);

        if (typeof logout === 'function') {
            const signOut = document.createElement('button');
            signOut.type = 'button';
            signOut.className = 'ubma-header-button ubma-sign-out';
            const label = document.createElement('span');
            label.className = 'ubma-sign-out-label';
            label.textContent = 'Déconnexion';
            const signOutIcon = document.createElementNS(svgNamespace, 'svg');
            signOutIcon.setAttribute('viewBox', '0 0 24 24');
            signOutIcon.setAttribute('aria-hidden', 'true');
            const signOutPath = document.createElementNS(svgNamespace, 'path');
            signOutPath.setAttribute('d', 'M10 17l5-5-5-5m5 5H3m9-8h7a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-7');
            signOutIcon.append(signOutPath);
            signOut.append(signOutIcon, label);
            signOut.addEventListener('click', logout);
            actions.append(signOut);
        }
    }

    function installDashboardLinks(sidebar) {
        if (!sessionStorage.getItem('access_token')) return;
        const navigation = sidebar.querySelector('nav');
        if (!navigation) return;

        const links = [
            ['Notifications', '/shared/notifications.html'],
            ['Attestations', '/shared/certificates.html']
        ];
        if (['organizer', 'dean', 'rector'].includes(document.body.dataset.page)) {
            links.push(['Agenda et indicateurs', '/events/reporting.html']);
        }

        for (const [label, href] of links) {
            if (navigation.querySelector(`a[href="${href}"]`)) continue;
            const link = document.createElement('a');
            link.className = 'menu-item';
            link.href = href;
            link.textContent = label;
            navigation.append(link);
        }
    }

    function initLayout() {

        if (document.body.dataset.layoutInitialized) {
            return;
        }

        document.body.dataset.layoutInitialized = 'true';


        // =========================================
        // LOAD GLOBAL STYLESHEET
        // =========================================

        if (!document.querySelector(
            'link[href="/shared/layout.css"]'
        )) {

            const stylesheet = document.createElement('link');

            stylesheet.rel = 'stylesheet';
            stylesheet.href = '/shared/layout.css';

            document.head.appendChild(stylesheet);
        }


        // =========================================
        // FIXED HEADER
        // =========================================

        const header = document.querySelector(
            '.dashboard-header, #navbar'
        );

        if (header) {

            document.body.classList.add('ubma-layout');

            header.classList.add('ubma-fixed-header');

            installAccountControls(header);

            function updateHeaderHeight() {

                const height = header.getBoundingClientRect().height;

                if (height > 0) {

                    document.documentElement.style.setProperty(
                        '--header-height',
                        Math.ceil(height) + 'px'
                    );
                }
            }

            updateHeaderHeight();

            window.addEventListener(
                'resize',
                updateHeaderHeight
            );

            if ('ResizeObserver' in window) {

                const observer = new ResizeObserver(
                    updateHeaderHeight
                );

                observer.observe(header);
            }
        }


        // =========================================
        // UNIVERSITY LOGO
        // =========================================

        function installLogo() {

            if (!header) return;

            if (header.querySelector('.ubma-university-logo')) {
                return;
            }

            const existing = header.querySelector(
                'img[src*="university-logo"]'
            );

            if (existing) {

                existing.classList.add(
                    'ubma-university-logo'
                );

                return;
            }

            const brand = header.querySelector(
                '.dashboard-logo, .logo-area, ' +
                '.navbar-brand, .nav-brand, .brand, .logo'
            );

            if (!brand) return;

            const logo = document.createElement('img');

            logo.src = '/shared/images/university-logo.png';

            logo.alt = 'Université Badji Mokhtar - Annaba';

            logo.className = 'ubma-university-logo';

            logo.width = 44;
            logo.height = 44;

            logo.addEventListener('load', () => {

                if (brand.classList.contains('dashboard-logo')) {

                    brand.replaceChildren(logo);

                } else if (
                    !brand.querySelector(
                        'img[src*="university-logo"]'
                    )
                ) {

                    brand.prepend(logo);
                }
            });
        }

        installLogo();

        if (header && 'MutationObserver' in window) {

            const observer = new MutationObserver(() => {
                installLogo();
            });

            observer.observe(header, {
                childList: true,
                subtree: true
            });
        }


        // =========================================
        // FIXED DASHBOARD SIDEBAR
        // =========================================

        const sidebar = document.querySelector(
            '.event-page-body > .sidebar, ' +
            '.dashboard-body > .sidebar, ' +
            '.dashboard-layout > .sidebar, ' +
            '.dashboard-sidebar'
        );

        if (sidebar && header) {

            sidebar.classList.add('ubma-fixed-sidebar');
            installDashboardLinks(sidebar);

            const shell = sidebar.parentElement;

            const content = Array.from(shell.children).find(
                el => el !== sidebar && (
                    el.tagName === 'MAIN' ||
                    el.matches(
                        '.event-main, ' +
                        '.dashboard-main, ' +
                        '.dashboard-content, ' +
                        '.main-content'
                    )
                )
            );

            if (content) {

                shell.classList.add('ubma-dashboard-shell');

                content.classList.add(
                    'ubma-dashboard-content'
                );

            } else {

                sidebar.classList.remove(
                    'ubma-fixed-sidebar'
                );
            }


            // =====================================
            // MOBILE NAVIGATION
            // =====================================

            if (content) {

                const toggle = document.createElement('button');

                toggle.type = 'button';

                toggle.className = 'ubma-menu-toggle';

                toggle.textContent = '☰';

                toggle.setAttribute(
                    'aria-label',
                    'Ouvrir le menu'
                );

                toggle.setAttribute(
                    'aria-expanded',
                    'false'
                );

                if (!sidebar.id) {
                    sidebar.id = 'ubmaSidebar';
                }

                toggle.setAttribute(
                    'aria-controls',
                    sidebar.id
                );

                const overlay = document.createElement('div');

                overlay.className = 'ubma-sidebar-overlay';

                document.body.appendChild(overlay);

                const logoArea = header.querySelector(
                    '.logo-area'
                );

                if (logoArea) {

                    logoArea.prepend(toggle);

                } else {

                    header.prepend(toggle);
                }

                function closeSidebar() {

                    document.body.classList.remove(
                        'ubma-sidebar-open'
                    );

                    toggle.setAttribute(
                        'aria-expanded',
                        'false'
                    );

                    toggle.setAttribute(
                        'aria-label',
                        'Ouvrir le menu'
                    );
                }

                toggle.addEventListener('click', () => {

                    const opened =
                        document.body.classList.toggle(
                            'ubma-sidebar-open'
                        );

                    toggle.setAttribute(
                        'aria-expanded',
                        String(opened)
                    );

                    toggle.setAttribute(
                        'aria-label',
                        opened
                            ? 'Fermer le menu'
                            : 'Ouvrir le menu'
                    );
                });

                overlay.addEventListener(
                    'click',
                    closeSidebar
                );

                sidebar.querySelectorAll('a')
                    .forEach(link => {

                        link.addEventListener(
                            'click',
                            closeSidebar
                        );
                    });

                document.addEventListener('keydown', event => {

                    if (event.key === 'Escape') {

                        closeSidebar();
                    }
                });

                window.addEventListener('resize', () => {

                    if (window.innerWidth > 900) {

                        closeSidebar();
                    }
                });
            }
        }


        // =========================================
        // GLOBAL FOOTER
        // =========================================

        if (!document.querySelector('.site-footer')) {

            const footer = document.createElement('footer');

            footer.className = 'site-footer';

            const copyright = document.createElement('p');

            copyright.textContent =
                '© ' + new Date().getFullYear() +
                ' Université Badji Mokhtar - Annaba';

            const description = document.createElement('p');

            description.textContent =
                'Plateforme de gestion des manifestations scientifiques';

            footer.append(
                copyright,
                description
            );

            const dashboardContent = document.querySelector(
                '.ubma-dashboard-content'
            );

            if (dashboardContent) {

                dashboardContent.appendChild(footer);

            } else {

                document.body.appendChild(footer);
            }
        }


        // =========================================
        // KEEP FOOTER AT THE END
        // =========================================

        const footer = document.querySelector('.site-footer');

        if (footer && footer.parentElement) {
            if (!footer.querySelector('.site-footer-contact')) {
                const contact = document.createElement('address');
                contact.className = 'site-footer-contact';
                for (const [label, href] of [
                    ['contact@univ-annaba.dz', 'mailto:contact@univ-annaba.dz'],
                    ['+213 38 57 02 05', 'tel:+21338570205']
                ]) {
                    const link = document.createElement('a');
                    link.href = href;
                    link.textContent = label;
                    contact.append(link);
                }
                footer.append(contact);
            }

            const parent = footer.parentElement;
            if (parent.matches('.dashboard-main, .event-main, .ubma-dashboard-content') && 'ResizeObserver' in window) {
                const reserveFootroom = () => {
                    if (footer.offsetHeight) {
                        parent.style.setProperty('--footer-reserve', (footer.offsetHeight + 32) + 'px');
                    }
                };
                new ResizeObserver(reserveFootroom).observe(footer);
                reserveFootroom();
            }

            const observer = new MutationObserver(() => {

                if (parent.lastElementChild !== footer) {

                    parent.appendChild(footer);
                }
            });

            observer.observe(parent, {
                childList: true
            });
        }

    }


    // =========================================
    // INITIALIZATION
    // =========================================

    if (document.readyState === 'loading') {

        document.addEventListener(
            'DOMContentLoaded',
            initLayout,
            { once: true }
        );

    } else {

        initLayout();
    }

})();
