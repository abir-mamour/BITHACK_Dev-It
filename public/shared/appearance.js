'use strict';

(() => {
    const storageKey = 'ubma-theme';
    const systemTheme = window.matchMedia('(prefers-color-scheme: dark)');
    let preference;

    function validPreference(value) {
        return value === 'dark' || value === 'light' ? value : null;
    }

    function applyTheme() {
        const theme = preference || (systemTheme.matches ? 'dark' : 'light');
        document.documentElement.dataset.theme = theme;
        window.dispatchEvent(new CustomEvent('ubma:themechange', { detail: theme }));
    }

    try {
        preference = validPreference(localStorage.getItem(storageKey));
    } catch {
        preference = null;
    }

    window.ubmaAppearance = {
        toggle() {
            preference = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
            try {
                localStorage.setItem(storageKey, preference);
            } catch {
                // The current tab can still switch when storage is unavailable.
            }
            applyTheme();
        }
    };

    systemTheme.addEventListener('change', () => {
        if (!preference) applyTheme();
    });
    window.addEventListener('storage', event => {
        if (event.key !== null && event.key !== storageKey) return;
        preference = validPreference(event.newValue);
        applyTheme();
    });
    applyTheme();
})();
