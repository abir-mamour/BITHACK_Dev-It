'use strict';

(() => {
    const form = document.getElementById('signup-form');
    const status = document.getElementById('signup-status');
    const login = document.getElementById('signup-login');
    const next = registrationDestination(new URLSearchParams(location.search).get('next'));
    if (next) login.href += '?next=' + encodeURIComponent(next);

    form.addEventListener('submit', async event => {
        event.preventDefault();
        const button = form.querySelector('button[type="submit"]');
        button.disabled = true;
        status.textContent = 'Création du compte…';
        try {
            const response = await fetch('/api/auth/signup', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(Object.fromEntries(new FormData(form)))
            });
            const result = await response.json();
            if (!response.ok) throw new Error(result.message);
            form.reset();
            form.hidden = true;
            status.textContent = result.message;
            login.focus();
        } catch (error) {
            status.textContent = error.message;
        } finally {
            button.disabled = false;
        }
    });
})();
