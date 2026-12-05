BEGIN;

CREATE TABLE IF NOT EXISTS public.event_validation_reminders (
    validation_id uuid NOT NULL REFERENCES public.event_validations(id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    sent_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (validation_id, user_id)
);

ALTER TABLE public.event_validation_reminders ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.event_validation_reminders FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.process_dean_validation_reminders()
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$
    WITH overdue AS (
        SELECT e.id, e.title, v.id AS validation_id
        FROM public.events e
        JOIN public.organizing_entities entity ON entity.id = e.organizing_entity_id
        JOIN public.event_validations v ON v.event_id = e.id AND v.level = 'N2'
        LEFT JOIN public.event_validations previous ON previous.event_id = e.id
            AND previous.decision = 'approved'
            AND previous.level = CASE entity.type WHEN 'department' THEN 'N1' WHEN 'laboratory' THEN 'N4' END
        LEFT JOIN LATERAL (
            SELECT max(h.created_at) AS reached_at
            FROM public.event_validation_history h
            WHERE h.event_id = e.id AND h.new_status = 'pending_N2'
              AND h.previous_status IS DISTINCT FROM 'pending_N2'
              AND (e.submitted_at IS NULL OR h.created_at >= e.submitted_at)
        ) history ON true
        WHERE e.status = 'pending_N2' AND v.decision = 'pending'
          AND coalesce(history.reached_at, previous.decided_at,
                CASE WHEN entity.type = 'faculty' THEN e.submitted_at END)
                <= now() - interval '72 hours'
        FOR UPDATE OF e SKIP LOCKED
    ), sent AS (
        INSERT INTO public.event_validation_reminders (validation_id, user_id)
        SELECT o.validation_id, p.id
        FROM overdue o
        JOIN public.profiles p ON p.global_role = 'dean'
            AND public.can_validate_event(o.id, p.id, 'N2')
        ON CONFLICT (validation_id, user_id) DO NOTHING
        RETURNING validation_id, user_id
    )
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT s.user_id, o.id, 'Relance de validation N2',
        'La manifestation « ' || o.title || ' » attend votre validation depuis au moins trois jours.',
        '/events/validation.html?id=' || o.id
    FROM sent s
    JOIN overdue o ON o.validation_id = s.validation_id;
$$;

REVOKE ALL ON FUNCTION public.process_dean_validation_reminders() FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        PERFORM cron.schedule('r6-dean-validation-reminders', '15 * * * *',
            'SELECT public.process_dean_validation_reminders()');
    END IF;
END;
$$;

COMMIT;
