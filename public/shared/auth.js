
// Login elements
const loginForm = document.getElementById('loginForm');
const emailInput = document.getElementById('email');
const passwordInput = document.getElementById('password');
const toggleButton = document.getElementById('togglePassword');
const loginButton = document.getElementById('loginButton');
const loginMessage = document.getElementById('loginMessage');


// Display a message
function showMessage(message, type) {
    loginMessage.textContent = message;
    loginMessage.className = type;
}


// Show or hide password
if (toggleButton) {
    toggleButton.addEventListener('click', () => {
        const isHidden = passwordInput.type === 'password';

        passwordInput.type = isHidden ? 'text' : 'password';
        toggleButton.textContent = isHidden ? 'Masquer' : 'Afficher';
        toggleButton.setAttribute('aria-pressed', String(isHidden));
    });
}


// Login
if (loginForm) {
    loginForm.addEventListener('submit', async (event) => {
        event.preventDefault();

        const email = emailInput.value.trim();
        const password = passwordInput.value;

        if (!email || !password) {
            showMessage('Veuillez remplir tous les champs.', 'error');
            return;
        }

        loginButton.disabled = true;
        loginButton.textContent = 'Connexion...';
        showMessage('', '');

        sessionStorage.removeItem('access_token');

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
                throw new Error(data.message || 'Connexion impossible.');
            }

            if (!data.access_token) {
                throw new Error('Session invalide.');
            }

            sessionStorage.setItem(
                'access_token',
                data.access_token
            );

            showMessage('Connexion réussie !', 'success');

            passwordInput.value = '';

            // Dashboard redirection will be added
            // after the database roles are defined.

        } catch (error) {
            showMessage(error.message, 'error');

        } finally {
            loginButton.disabled = false;
            loginButton.textContent = 'Se connecter';
        }
    });
}


// Retrieve authentication token
function getToken() {
    return sessionStorage.getItem('access_token');
}


// Logout from the local application
function logout() {
    sessionStorage.removeItem('access_token');
    window.location.href = '/shared/login.html';
}
