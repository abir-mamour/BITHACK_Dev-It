-- Read-only. Run in Supabase SQL Editor to identify missing schema prerequisites.
WITH checks(step, file, present) AS (
    VALUES
    (1, 'shared.sql', to_regclass('public.profiles') IS NOT NULL),
    (2, 'events.sql', to_regclass('public.events') IS NOT NULL),
    (3, 'submissions.sql', to_regclass('public.submission_authors') IS NOT NULL),
    (4, 'evaluation.sql', to_regclass('public.evaluations') IS NOT NULL),
    (5, 'participation.sql', to_regclass('public.registrations') IS NOT NULL),
    (6, 'migration_security.sql', to_regprocedure('public.handle_new_user()') IS NOT NULL AND to_regclass('public.public_events') IS NOT NULL),
    (7, 'events_workflow.sql', to_regprocedure('public.get_event_dossier(uuid)') IS NOT NULL),
    (8, 'migration_committee.sql', to_regprocedure('public.get_event_committee(uuid)') IS NOT NULL),
    (9, 'migration_invitations.sql', to_regprocedure('public.get_my_invitations()') IS NOT NULL),
    (10, 'migration_evaluation.sql', to_regprocedure('public.president_submissions()') IS NOT NULL),
    (11, 'migration_auto_assignment.sql', to_regprocedure('public.assign_reviewers_internal(uuid,integer)') IS NOT NULL),
    (12, 'migration_public_events.sql', to_regprocedure('public.get_public_event(uuid)') IS NOT NULL),
    (13, 'migration_storage.sql', EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects'
          AND policyname = 'submission_pdf_upload'
    )),
    (14, 'migration_storage_access.sql', to_regprocedure('public.can_read_review_pdf(text)') IS NOT NULL),
    (15, 'migration_submissions.sql', to_regprocedure('public.my_submissions()') IS NOT NULL),
    (16, 'migration_v2_structure.sql', to_regclass('public.event_scope_rules') IS NOT NULL),
    (17, 'migration_v2_entities.sql', CASE WHEN to_regclass('public.organizing_entities') IS NULL THEN false
        ELSE NULL END),
    (18, 'migration_v2_workflow.sql', to_regprocedure('public.event_validation_circuit(text,text)') IS NOT NULL),
    (19, 'migration_v2_event_draft.sql', EXISTS (
        SELECT 1 FROM pg_proc WHERE oid IN (to_regprocedure('public.save_event_draft(jsonb,uuid)'),
            to_regprocedure('public.save_event_draft_record(jsonb,uuid)'))
          AND prosrc LIKE '%v_entity%'
    )),
    (20, 'migration_v2_event_access.sql', EXISTS (
        SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.get_my_events()')
          AND prosrc LIKE '%organizing_entities%'
    )),
    (21, 'migration_v2_submit_event.sql', to_regprocedure('public.can_validate_event(uuid,uuid,text)') IS NOT NULL),
    (22, 'migration_v2_validate_event.sql', EXISTS (
        SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.validate_event(uuid,text,text,numeric,text)')
          AND prosrc LIKE '%v_circuit%'
    )),
    (23, 'migration_v2_participation.sql', EXISTS (
        SELECT 1 FROM information_schema.columns WHERE table_schema = 'public'
          AND table_name = 'registrations' AND column_name = 'amount_due'
    )),
    (24, 'migration_participation_rpc.sql', to_regprocedure('public.my_registrations()') IS NOT NULL),
    (25, 'migration_participation_tariffs.sql', to_regclass('public.registration_tariff_history') IS NOT NULL),
    (26, 'migration_participation_attendance.sql', to_regclass('public.event_attendance_staff') IS NOT NULL),
    (27, 'migration_participation_documents.sql', to_regprocedure('public.verify_participation_document(text)') IS NOT NULL),
    (28, 'migration_r6_submissions.sql', to_regprocedure('public.get_author_decision_report(uuid)') IS NOT NULL),
    (29, 'migration_r6_program.sql', to_regclass('public.program_sessions') IS NOT NULL),
    (30, 'migration_r6_event_reporting.sql', to_regclass('public.academic_calendar_periods') IS NOT NULL),
    (31, 'migration_r6_notification_delivery.sql', to_regclass('public.notification_email_outbox') IS NOT NULL),
    (32, 'migration_r6_organization.sql', to_regclass('public.event_organization_members') IS NOT NULL),
    (33, 'migration_r6_session_attendance.sql', to_regprocedure('public.check_in_participant(uuid,uuid,uuid)') IS NOT NULL
        AND to_regclass('public.program_attendance') IS NOT NULL),
    (34, 'migration_r6_role_certificates.sql', to_regclass('public.event_role_certificates') IS NOT NULL),
    (35, 'migration_r6_rooms.sql', to_regclass('public.event_rooms') IS NOT NULL),
    (36, 'migration_r6_review_documents.sql', to_regprocedure('public.reviewer_document_path(uuid,uuid)') IS NOT NULL),
    (37, 'migration_r6_payment_callback.sql', to_regclass('public.cib_payment_callbacks') IS NOT NULL),
    (38, 'migration_r6_event_proposals.sql', to_regprocedure('public.set_event_minimum_days(text,integer)') IS NOT NULL),
    (39, 'migration_r6_dean_reminders.sql', to_regprocedure('public.process_dean_validation_reminders()') IS NOT NULL
        AND to_regclass('public.event_validation_reminders') IS NOT NULL),
    (40, 'migration_r6_dean_committee.sql', to_regprocedure('public.get_dean_event_committee(uuid)') IS NOT NULL),
    (41, 'migration_r6_event_suggestions.sql', to_regprocedure('public.suggest_event_slots(text,text,integer,integer,date,uuid)') IS NOT NULL),
    (42, 'migration_r6_budget_optimizer.sql', to_regprocedure('public.optimize_event_budget(text,text,text,integer,integer,jsonb,uuid)') IS NOT NULL),
    (43, 'migration_r6_budget_review.sql', to_regprocedure('public.review_event_budget(uuid)') IS NOT NULL
        AND to_regprocedure('public.review_event_budget_items(uuid,jsonb)') IS NOT NULL
        AND to_regprocedure('public.list_own_final_event_budgets()') IS NOT NULL)
)
SELECT step, file, CASE
    WHEN present IS TRUE THEN 'PRESENT'
    WHEN present IS FALSE THEN 'MISSING'
    ELSE 'CHECK SEED DATA'
END AS schema_status
FROM checks ORDER BY step;
