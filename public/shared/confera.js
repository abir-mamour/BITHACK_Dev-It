'use strict';

(() => {
    const agenda = ['Ouvrir l’agenda', '/submissions/index.html'];
    const eventId = new URLSearchParams(location.search).get('id');
    const currentEvent = location.pathname === '/submissions/event-details.html' &&
        /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(eventId || '')
        ? location.pathname + '?id=' + encodeURIComponent(eventId)
        : null;

    const topics = [
        {
            label: 'Trouver un événement', terms: ['agenda', 'evenement', 'manifestation', 'conference', 'schedule', 'event'],
            reply: 'Dans l’agenda, filtrez les manifestations par faculté, type ou date. Ouvrez une fiche pour voir le programme et les dates clés.',
            link: agenda
        },
        {
            label: 'Soumettre un article', terms: ['soumission', 'soumettre', 'article', 'communication', 'resume', 'paper', 'abstract'],
            reply: 'Ouvrez la fiche d’une manifestation dont l’appel à communications est ouvert, puis cliquez sur « Soumettre une communication ». Préparez un PDF anonymisé et un résumé de 300 mots maximum.',
            link: currentEvent ? ['Voir la manifestation', currentEvent] : agenda
        },
        {
            label: 'S’inscrire', terms: ['inscription', 'inscrire', 'tarif', 'register', 'registration'],
            reply: 'Ouvrez une manifestation puis « Inscriptions et tarifs ». Choisissez votre catégorie et votre mode de participation. Connectez-vous pour terminer l’inscription.',
            link: currentEvent ? ['Voir les tarifs', currentEvent + '#eventRegistration'] : agenda
        },
        {
            label: 'Paiement', terms: ['paiement', 'payer', 'cib', 'payment', 'recu', 'receipt'],
            reply: 'Accédez à votre inscription depuis l’espace participant. Vous pouvez reprendre un paiement CIB simulé qui a échoué et récupérer le reçu après confirmation.',
            link: ['Espace participant', '/participation/participant.html']
        },
        {
            label: 'Vérifier un document', terms: ['verification', 'verifier', 'badge', 'attestation', 'qr', 'certificat', 'document', 'certificate'],
            reply: 'Scannez le QR code imprimé sur le document ou saisissez son code de vérification. Comparez le résultat aux informations du document.',
            link: ['Vérifier un document', '/participation/verify.html']
        },
        {
            label: 'Créer un événement', terms: ['creer', 'organiser', 'organisateur', 'salle', 'creneau', 'validation', 'create', 'room'],
            reply: 'Depuis votre espace organisateur, ouvrez « Nouvel événement ». Indiquez la portée, le format et la capacité pour obtenir des suggestions de dates et de salles. La plateforme détermine le circuit de validation.',
            link: ['Créer une manifestation', '/events/create-event.html']
        },
        {
            label: 'Connexion', terms: ['connexion', 'connecter', 'compte', 'login', 'password', 'mot de passe'],
            reply: 'Connectez-vous avec votre adresse e-mail. Si vous êtes un participant externe, utilisez « Créer un compte » sur la page de connexion.',
            link: ['Connexion', '/shared/login.html']
        },
        {
            label: 'Notifications', terms: ['notification', 'rappel', 'relance', 'notification bell'],
            reply: 'Après connexion, utilisez la cloche ou le lien « Notifications » dans votre tableau de bord pour consulter votre boîte personnelle.',
            link: ['Notifications', '/shared/notifications.html']
        },
        {
            label: 'Suivre mes soumissions', terms: ['mes soumissions', 'statut', 'decision', 'evaluation', 'review'],
            reply: 'Ouvrez « Mes soumissions » pour suivre l’avancement de vos communications et consulter les rapports d’évaluation disponibles.',
            link: ['Mes soumissions', '/submissions/my-submissions.html']
        }
    ];

    function normalize(text) {
        const words = text.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '').match(/[a-z0-9]+/g) || [];
        return words.map(word => word.length > 4 ? word.replace(/s$/, '') : word).join(' ');
    }

    function answer(question) {
        const query = ' ' + normalize(question) + ' ';
        const ranked = topics.map((topic, index) => ({
            topic, index,
            score: topic.terms.reduce((score, term) => {
                return score + (query.includes(' ' + normalize(term) + ' ') ? term.split(' ').length + 1 : 0);
            }, 0)
        }));
        const best = ranked.sort((a, b) => b.score - a.score || b.index - a.index)[0];
        return best.score ? best.topic : {
            reply: 'Je peux vous orienter sur les manifestations, les inscriptions, les soumissions et les documents. Essayez l’un des sujets proposés ou contactez l’université.',
            link: ['Contacter l’université', 'mailto:contact@univ-annaba.dz']
        };
    }

    const widget = document.createElement('div');
    widget.className = 'confera';
    widget.innerHTML = `
        <section class="confera-panel" id="confera-panel" aria-labelledby="confera-title" hidden>
            <header class="confera-header">
                <h2 id="confera-title">Demander à Confera</h2>
                <button type="button" class="confera-close" aria-label="Fermer Confera">×</button>
            </header>
            <div class="confera-log" role="log" aria-label="Conversation avec Confera"></div>
            <div class="confera-topics" aria-label="Sujets proposés"></div>
            <form class="confera-form">
                <label for="confera-input">Votre question</label>
                <div class="confera-input-row">
                    <input id="confera-input" type="text" maxlength="300" autocomplete="off" required>
                    <button type="submit">Envoyer</button>
                </div>
            </form>
        </section>
        <button type="button" class="confera-launcher" aria-expanded="false" aria-controls="confera-panel">
            <span class="confera-chat-icon" aria-hidden="true"></span> Demander à Confera
        </button>
    `;
    document.body.append(widget);

    const launcher = widget.querySelector('.confera-launcher');
    const panel = widget.querySelector('.confera-panel');
    const log = widget.querySelector('.confera-log');
    const input = widget.querySelector('input');

    function addMessage(text, sender, link) {
        const message = document.createElement('p');
        message.className = 'confera-message confera-' + sender;
        const author = document.createElement('strong');
        author.className = 'confera-sender';
        author.textContent = sender === 'user' ? 'Vous' : 'Confera';
        message.append(author, text);
        if (link) {
            const anchor = document.createElement('a');
            anchor.href = link[1];
            anchor.textContent = link[0];
            message.append(anchor);
        }
        log.append(message);
        log.scrollTop = log.scrollHeight;
    }

    function reply(question, topic = answer(question)) {
        addMessage(question, 'user');
        addMessage(topic.reply, 'bot', topic.link);
    }

    function toggle(open) {
        panel.hidden = !open;
        launcher.setAttribute('aria-expanded', String(open));
        (open ? input : launcher).focus();
    }

    addMessage('Bonjour, je suis Confera. Posez-moi une question sur la plateforme ou choisissez un sujet.', 'bot');
    const suggestions = widget.querySelector('.confera-topics');
    for (const topic of [topics[0], topics[1], topics[2], topics[4]]) {
        const button = document.createElement('button');
        button.type = 'button';
        button.textContent = topic.label;
        button.addEventListener('click', () => reply(topic.label, topic));
        suggestions.append(button);
    }
    launcher.addEventListener('click', () => toggle(panel.hidden));
    widget.querySelector('.confera-close').addEventListener('click', () => toggle(false));
    widget.addEventListener('keydown', event => {
        if (event.key === 'Escape' && !panel.hidden) toggle(false);
    });
    widget.querySelector('form').addEventListener('submit', event => {
        event.preventDefault();
        const question = input.value.trim();
        if (!question) return;
        reply(question);
        input.value = '';
        input.focus();
    });
})();
