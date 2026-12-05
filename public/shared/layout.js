'use strict';

(function () {

    function installThemeToggle(container) {
        if (!window.ubmaAppearance) return;
        const toggle = document.createElement('button');
        toggle.type = 'button';
        toggle.className = 'ubma-theme-toggle ubma-pastel-icon';
        toggle.setAttribute('aria-label', 'Mode sombre');
        for (const [side, glyph] of [['sun', '☀︎'], ['moon', '☾']]) {
            const icon = document.createElement('span');
            icon.className = `ubma-theme-${side}`;
            icon.setAttribute('aria-hidden', 'true');
            icon.textContent = glyph;
            toggle.append(icon);
        }
        function renderThemeToggle() {
            const dark = document.documentElement.dataset.theme === 'dark';
            toggle.setAttribute('aria-pressed', String(dark));
            toggle.title = dark ? 'Passer au mode clair' : 'Passer au mode sombre';
        }
        renderThemeToggle();
        window.addEventListener('ubma:themechange', renderThemeToggle);
        toggle.addEventListener('click', window.ubmaAppearance.toggle);
        container.append(toggle);
    }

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
        bell.className = 'ubma-header-button ubma-notification-bell ubma-pastel-icon';
        bell.dataset.iconTone = 'lilac';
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

        const main = document.querySelector('main');
        if (main) {
            main.id ||= 'ubmaMain';
            if (!main.hasAttribute('tabindex')) main.tabIndex = -1;
            const skip = document.createElement('a');
            skip.className = 'ubma-skip-link';
            skip.href = '#' + main.id;
            skip.textContent = 'Aller au contenu';
            document.body.prepend(skip);
        }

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
            const headerActions = header.querySelector('.ubma-header-actions') || header.querySelector('.profile');
            installThemeToggle(headerActions || header);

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
        } else if (window.ubmaAppearance) {
            const appearanceHeader = document.createElement('header');
            appearanceHeader.className = 'ubma-appearance-header';
            installThemeToggle(appearanceHeader);
            document.body.prepend(appearanceHeader);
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
            // COLLAPSIBLE SIDEBAR
            // =====================================

            if (content) {

                const toggle = document.createElement('button');

                toggle.type = 'button';

                toggle.className = 'ubma-menu-toggle ubma-pastel-icon';
                toggle.dataset.iconTone = 'blue';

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

                const mobileLayout = window.matchMedia('(max-width: 900px)');
                const classes = document.body.classList;
                const sidebarPreference = 'ubma-desktop-sidebar-collapsed';
                classes.toggle('ubma-sidebar-collapsed', sessionStorage.getItem(sidebarPreference) === 'true');

                function updateToggle() {
                    const expanded = mobileLayout.matches
                        ? classes.contains('ubma-sidebar-open')
                        : !classes.contains('ubma-sidebar-collapsed');
                    toggle.setAttribute('aria-expanded', String(expanded));
                    const label = expanded ? 'Masquer le menu' : 'Afficher le menu';
                    toggle.setAttribute('aria-label', label);
                    toggle.title = label;
                }

                function closeMobileSidebar() {
                    if (mobileLayout.matches && classes.contains('ubma-sidebar-open')) {
                        classes.remove('ubma-sidebar-open');
                        updateToggle();
                    }
                }

                toggle.addEventListener('click', () => {
                    if (mobileLayout.matches) {
                        classes.toggle('ubma-sidebar-open');
                    } else {
                        const collapsed = classes.toggle('ubma-sidebar-collapsed');
                        sessionStorage.setItem(sidebarPreference, String(collapsed));
                    }
                    updateToggle();
                });

                overlay.addEventListener('click', () => {
                    closeMobileSidebar();
                    toggle.focus();
                });
                sidebar.addEventListener('click', event => {
                    if (event.target.closest('a')) closeMobileSidebar();
                });

                document.addEventListener('keydown', event => {
                    if (event.key === 'Escape' && classes.contains('ubma-sidebar-open')) {
                        closeMobileSidebar();
                        toggle.focus();
                    }
                });

                mobileLayout.addEventListener('change', () => {
                    classes.remove('ubma-sidebar-open');
                    updateToggle();
                });
                updateToggle();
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
                for (const [title, value, href, tone, outline] of [
                    ['Adresse', 'Université Badji Mokhtar – Annaba, Algérie', null, 'peach',
                        'M20 10c0 5-8 11-8 11S4 15 4 10a8 8 0 1 1 16 0Z M15 10a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z'],
                    ['Téléphone', '+213 38 57 02 05', 'tel:+21338570205', 'mint',
                        'M8 3 5 3 3 5c0 8 8 16 16 16l2-2v-3l-5-2-2 2a12 12 0 0 1-6-6l2-2-2-5Z'],
                    ['E-mail', 'contact@univ-annaba.dz', 'mailto:contact@univ-annaba.dz', 'blue',
                        'M3 5h18v14H3z M3 6l9 7 9-7']
                ]) {
                    const column = document.createElement('div');
                    column.className = 'site-footer-contact-item';
                    const iconBox = document.createElement('span');
                    iconBox.className = 'site-footer-contact-icon ubma-pastel-icon';
                    iconBox.dataset.iconTone = tone;
                    iconBox.setAttribute('aria-hidden', 'true');
                    const svgNamespace = 'http://www.w3.org/2000/svg';
                    const icon = document.createElementNS(svgNamespace, 'svg');
                    icon.setAttribute('viewBox', '0 0 24 24');
                    icon.setAttribute('focusable', 'false');
                    const path = document.createElementNS(svgNamespace, 'path');
                    path.setAttribute('d', outline);
                    icon.append(path);
                    iconBox.append(icon);

                    const details = document.createElement('div');
                    const label = document.createElement('strong');
                    label.textContent = title;
                    const info = document.createElement(href ? 'a' : 'span');
                    if (href) info.href = href;
                    info.textContent = value;
                    details.append(label, info);
                    column.append(iconBox, details);
                    contact.append(column);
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
