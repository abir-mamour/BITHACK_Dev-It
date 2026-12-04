'use strict';

(function () {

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

            const parent = footer.parentElement;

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