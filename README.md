# R6 — Manifestations scientifiques

Application Node.js et Supabase pour la validation des manifestations, les soumissions scientifiques, les évaluations et les inscriptions.

## Démarrage

1. Installez Node.js 22 ou une version ultérieure.
2. Copiez `.env.example` vers `.env`. Renseignez l’URL et la clé publique de votre projet Supabase. Les comptes utilisés par l’application doivent exister dans Supabase Auth et dans `public.profiles`.
3. Pour une base existante qui utilise les migrations de la branche `feature/events-integration`, appliquez les migrations préfixées `migration_r6_` dans l’ordre ci-dessous. Pour une nouvelle base Supabase, exécutez les scripts dans l’ordre indiqué.
4. Exécutez `npm ci`, puis `npm start`. Ouvrez `http://localhost:3000/submissions/` pour le catalogue ou `http://localhost:3000/shared/login.html` pour les espaces privés.

Dans Supabase Auth, autorisez l’inscription par e-mail et configurez l’URL de retour des confirmations vers la page de connexion de votre instance.

## Base Supabase neuve

Exécutez ces fichiers dans le même projet Supabase. Créez au préalable le bucket privé `submissions` dans Supabase Storage. Activez Supabase Cron avant la migration du programme pour installer la tâche quotidienne de rappel et de retrait. Si Cron est activé après la migration, planifiez `SELECT public.process_program_deadlines()` avec l’expression `5 23 * * *` (UTC).

```text
shared.sql
events.sql
submissions.sql
evaluation.sql
participation.sql
migration_security.sql
events_workflow.sql
migration_committee.sql
migration_invitations.sql
migration_evaluation.sql
migration_auto_assignment.sql
migration_public_events.sql
migration_storage.sql
migration_storage_access.sql
migration_submissions.sql
migration_v2_structure.sql
migration_v2_entities.sql
migration_v2_workflow.sql
migration_v2_event_draft.sql
migration_v2_event_access.sql
migration_v2_submit_event.sql
migration_v2_validate_event.sql
migration_v2_participation.sql
migration_participation_rpc.sql
migration_participation_tariffs.sql
migration_participation_attendance.sql
migration_participation_documents.sql
migration_r6_submissions.sql
migration_r6_program.sql
migration_r6_event_reporting.sql
migration_r6_notification_delivery.sql
migration_r6_organization.sql
migration_r6_session_attendance.sql
migration_r6_role_certificates.sql
migration_r6_rooms.sql
migration_r6_review_documents.sql
migration_r6_payment_callback.sql
migration_r6_event_proposals.sql
migration_r6_dean_reminders.sql
migration_r6_dean_committee.sql
migration_r6_event_suggestions.sql
migration_r6_budget_optimizer.sql
migration_r6_budget_review.sql
```

Sur une base déjà utilisée, exécutez d’abord [`database/check_migrations.sql`](database/check_migrations.sql) dans le SQL Editor. Cette requête en lecture seule vérifie les principaux objets de chaque étape. `PRESENT` signifie que l’objet témoin existe, `MISSING` qu’il manque, et `CHECK SEED DATA` que l’étape charge des données à vérifier séparément. Si les objets d’une migration sont déjà présents, ne rejouez pas son script. Une migration ancienne peut remplacer une fonction plus récente même quand PostgreSQL accepte le script.

Le [guide de démonstration R6](database/DEMO.md) décrit la création des comptes, le chargement des données et les scénarios de vérification. L’ancien script `database/seed.sql` charge un exemple de conférence et suppose qu’au moins un compte Supabase Auth dispose d’un profil.

Importez le calendrier R2 dans `academic_calendar_periods` avec les colonnes `label`, `kind` (`holiday`, `vacation` ou `exam`), `starts_on` et `ends_on`. Les périodes sont inclusives.

Importez le référentiel des salles dans `event_rooms` avec `entity_id`, `name` et `capacity` (nombre entier de places). Les suggestions excluent les salles dont la capacité est inconnue ou insuffisante. Le formulaire recherche cinq créneaux au maximum sur 90 jours, écarte les périodes du calendrier R2 et les réservations de salles, puis privilégie les dates où moins de manifestations se chevauchent.

Depuis un dossier en attente, le doyen ou le rectorat compare le budget transmis à des manifestations passées de la même faculté et de profil comparable. La comparaison propose un prix médian pour un poste négociable retrouvé dans au moins trois budgets. Les postes essentiels sont protégés. Le doyen peut transmettre un montant recommandé au rectorat. Le dernier validateur fixe le montant final, visible par l’organisateur après publication.

Pour la démo SMTP, configurez un serveur de test (par exemple MailHog sur le port 1025) dans `.env` avec `SMTP_HOST`, `SMTP_FROM`, `PUBLIC_ORIGIN` et la clé serveur `SUPABASE_SERVICE_ROLE_KEY`. La clé doit rester dans l’environnement du serveur. Les notifications créées pour les comptes externes sont mises en file et les tentatives échouées sont relancées.

La même clé serveur permet la livraison du PDF aux évaluateurs par une URL signée valable deux minutes. La copie retire les métadonnées du document et les annotations. Les auteurs doivent retirer les noms et affiliations du texte visible.

Si vous activez Supabase Cron après les migrations, planifiez aussi `SELECT public.process_review_deadlines()` avec `10 23 * * *` (UTC) pour attribuer les communications après clôture et relancer les évaluateurs.
Planifiez `SELECT public.process_certificate_availability()` avec `15 23 * * *` (UTC) pour annoncer les attestations après la manifestation.
Planifiez `SELECT public.process_dean_validation_reminders()` avec `15 * * * *` (UTC) pour relancer les doyens après 72 heures en validation N2. Chaque doyen habilité reçoit une relance par dossier et par cycle de validation.

## Vérification manuelle

Exécutez `npm test` pour vérifier les routes HTTP et la génération des PDF avec un serveur Supabase simulé.

Les éditions PDF côté serveur utilisent la police [Amiri](https://github.com/google/fonts/tree/main/ofl/amiri) pour les textes français, anglais et arabes. Sa licence est incluse dans `backend/fonts/Amiri-OFL.txt`.

- Envoyez une soumission avec une langue, un format et un résumé de 300 mots. Vérifiez le refus d’un résumé de 301 mots et d’une quatrième soumission du même auteur pour la même manifestation.
- Ouvrez **Notifications** après une action qui en crée une, marquez-la comme lue et vérifiez que le compteur diminue.
- Avec une inscription en attente, simulez un paiement CIB échoué puis réussi sur la même inscription. L’API attend un booléen `success`. Consultez [la description OpenAPI](openapi.yaml).
- Depuis la gestion d’une manifestation publiée, ouvrez **Gérer le programme**, ajoutez une session et consultez la page publique. Vérifiez qu’un créneau déjà occupé par la même salle est refusé et que les PDF reflètent le programme publié.
- Depuis l’espace organisateur, utilisez **Participants CSV** et **Participants PDF** pour exporter la liste et les statuts de paiement et de présence.
