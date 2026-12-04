'use strict';

// Dashboard destinations
const dashboards = {
    organizer: '/events/organizer.html',
    lab_director: '/events/organizer.html',
    dean: '/events/dean.html',
    rectorat: '/events/rector.html',
    department: '/events/organizer.html',
    ats: '/participation/check-in.html',
    participant: '/submissions/index.html'
};

// Login elements
const loginForm = document.getElementById('loginForm');
const emailInput = document.getElementById('email');
const passwordInput = document.getElementById('password');
const toggleButton = document.getElementById('togglePassword');
const loginButton = document.getElementById('loginButton');
const loginMessage = document.getElementById('loginMessage');

// Display messages
function showMessage(message, type) {
    if (loginMessage) {
        loginMessage.textContent = message;
        loginMessage.className = type;
    }
}

// Retrieve authentication token
function getToken() {
    return sessionStorage.getItem('access_token');
}

// Retrieve stored user
function getCurrentUser() {
    try {
        return JSON.parse(sessionStorage.getItem('user'));
    } catch {
        return null;
    }
}

// Clear local session
function clearSession() {
    sessionStorage.removeItem('access_token');
    sessionStorage.removeItem('user');
}

// Logout
function logout() {
    clearSession();
    window.location.href = '/shared/login.html';
}

function registrationDestination(value) {
    if (!value) return null;
    try {
        const target = new URL(value, window.location.origin);
        const paths = [
            '/participation/registration.html', '/submissions/submit-paper.html',
            '/evaluation/reviewer.html', '/evaluation/president.html'
        ];
        return target.origin === window.location.origin && paths.includes(target.pathname)
            ? target.pathname + target.search
            : null;
    } catch {
        return null;
    }
}

function loginPath() {
    const next = registrationDestination(window.location.href);
    return '/shared/login.html' + (next ? '?next=' + encodeURIComponent(next) : '');
}

// Redirect according to role
function redirectToDashboard(role) {
    if (!Object.hasOwn(dashboards, role)) {
        throw new Error('Rôle utilisateur non reconnu.');
    }

    window.location.href = dashboards[role];
}

// Show or hide password
if (toggleButton && passwordInput) {
    toggleButton.addEventListener('click', () => {
        const isHidden = passwordInput.type === 'password';

        passwordInput.type = isHidden ? 'text' : 'password';

        toggleButton.textContent =
            isHidden ? 'Masquer' : 'Afficher';

        toggleButton.setAttribute(
            'aria-pressed',
            String(isHidden)
        );
    });
}

// Login
if (loginForm) {
    const next = registrationDestination(new URLSearchParams(window.location.search).get('next'));
    if (next) document.getElementById('external-signup').href += '?next=' + encodeURIComponent(next);

    loginForm.addEventListener('submit', async (event) => {
        event.preventDefault();

        const email = emailInput.value.trim();
        const password = passwordInput.value;

        if (!email || !password) {
            showMessage(
                'Veuillez remplir tous les champs.',
                'error'
            );
            return;
        }

        loginButton.disabled = true;
        loginButton.textContent = 'Connexion...';

        showMessage('', '');
        clearSession();

        try {
            const response = await fetch('/api/auth/login', {
                method: 'POST',
                headers: {
                    'Content-Type': 'application/json'
                },
                body: JSON.stringify({ email, password })
            });

            const data = await response.json();

            if (!response.ok) {
                throw new Error(
                    data.message || 'Connexion impossible.'
                );
            }

            if (!data.access_token || !data.user?.role) {
                throw new Error('Session invalide.');
            }

            sessionStorage.setItem(
                'access_token',
                data.access_token
            );

            sessionStorage.setItem(
                'user',
                JSON.stringify(data.user)
            );

            passwordInput.value = '';

            showMessage('Connexion réussie !', 'success');

            if (next) {
                window.location.href = next;
            } else {
                redirectToDashboard(data.user.role);
            }

        } catch (error) {
            clearSession();
            showMessage(error.message, 'error');

        } finally {
            loginButton.disabled = false;
            loginButton.textContent = 'Se connecter';
        }
    });
}

// Common authenticated API requests
async function apiFetch(url, options = {}) {
    const token = getToken();

    if (!token) {
        window.location.href = loginPath();
        throw new Error('Authentification requise.');
    }

    // Only allow requests to our own API
    const target = new URL(url, window.location.origin);

    if (
        target.origin !== window.location.origin ||
        !target.pathname.startsWith('/api/')
    ) {
        throw new Error('Adresse API invalide.');
    }

    const headers = new Headers(options.headers || {});

    headers.set('Authorization', `Bearer ${token}`);

    if (
        options.body &&
        !(options.body instanceof FormData) &&
        !headers.has('Content-Type')
    ) {
        headers.set('Content-Type', 'application/json');
    }

    const response = await fetch(target, {
        ...options,
        headers
    });

    if (response.status === 401) {
        clearSession();
        window.location.href = loginPath();
        throw new Error('Session expirée.');
    }

    const contentType =
        response.headers.get('content-type') || '';

    const data = contentType.includes('application/json')
        ? await response.json()
        : await response.text();

    if (!response.ok) {
        throw new Error(
            data?.message || 'Erreur de communication.'
        );
    }

    return data;
}

async function downloadAuthenticatedFile(url, filename, method = 'GET') {
    const target = new URL(url, window.location.origin);
    if (target.origin !== window.location.origin || !target.pathname.startsWith('/api/')) {
        throw new Error('Adresse API invalide.');
    }
    const response = await fetch(target, {
        method,
        headers: { Authorization: `Bearer ${getToken() || ''}` }
    });
    if (response.status === 401) {
        logout();
        throw new Error('Session expirée.');
    }
    if (!response.ok) {
        const data = await response.json();
        throw new Error(data.message || 'Téléchargement indisponible.');
    }
    const objectUrl = URL.createObjectURL(await response.blob());
    const link = document.createElement('a');
    link.href = objectUrl;
    link.download = filename;
    link.click();
    setTimeout(() => URL.revokeObjectURL(objectUrl), 1000);
}

// Verify authentication and permissions
async function requireAuth(allowedRoles = []) {
    const user = await apiFetch('/api/auth/me');

    if (
        allowedRoles.length > 0 &&
        !allowedRoles.includes(user.role)
    ) {
        window.location.href =
            dashboards[user.role] || '/shared/login.html';

        throw new Error('Accès non autorisé.');
    }

    sessionStorage.setItem('user', JSON.stringify(user));

    return user;
}
