BEGIN;

ALTER FUNCTION public.assign_reviewers(uuid, integer)
RENAME TO assign_reviewers_internal;

CREATE OR REPLACE FUNCTION public.assign_reviewers_internal(
    p_submission_id uuid,
    p_n integer DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_event uuid;
    v_status text;
    v_n integer;
    v_due timestamptz;
    v_organizer uuid;
    v_remaining integer;
    v_count integer;
BEGIN
    SELECT event_id
    INTO v_event
    FROM public.submissions
    WHERE id = p_submission_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Soumission introuvable.';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtext(v_event::text));

    SELECT status
    INTO v_status
    FROM public.submissions
    WHERE id = p_submission_id
    FOR UPDATE;

    IF v_status NOT IN ('submitted', 'under_review') THEN
        RAISE EXCEPTION 'Statut de soumission invalide.';
    END IF;

    SELECT
        reviewers_per_submission,
        organizer_id,
        (review_deadline + 1)::timestamp
            AT TIME ZONE 'Africa/Algiers'
    INTO v_n, v_organizer, v_due
    FROM public.events
    WHERE id = v_event;

    IF p_n IS NOT NULL AND p_n <> v_n THEN
        RAISE EXCEPTION 'Nombre de rapporteurs invalide.';
    END IF;

    IF v_due IS NULL OR v_due <= now() THEN
        RETURN 0;
    END IF;

    SELECT GREATEST(v_n - COUNT(*)::integer, 0)
    INTO v_remaining
    FROM public.review_assignments
    WHERE submission_id = p_submission_id
      AND status <> 'declined';

    IF v_remaining = 0 THEN
        RETURN 0;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.submission_authors
        WHERE submission_id = p_submission_id
    )
    OR EXISTS (
        SELECT 1
        FROM public.submission_authors
        WHERE submission_id = p_submission_id
          AND NULLIF(trim(affiliation), '') IS NULL
    ) THEN
        RAISE EXCEPTION 'Affiliations des auteurs requises.';
    END IF;

    INSERT INTO public.review_assignments (
        submission_id,
        reviewer_id,
        assigned_by,
        status,
        due_date
    )
    SELECT
        p_submission_id,
        m.user_id,
        v_organizer,
        'pending',
        v_due
    FROM public.event_members m
    JOIN public.profiles p
        ON p.id = m.user_id
    WHERE m.event_id = v_event
      AND m.role = 'reviewer'
      AND m.invitation_status = 'accepted'

      AND COALESCE(
          NULLIF(trim(m.affiliation), ''),
          NULLIF(trim(p.affiliation), '')
      ) IS NOT NULL

      AND NOT EXISTS (
          SELECT 1
          FROM public.submission_authors sa
          WHERE sa.submission_id = p_submission_id
            AND (
                sa.user_id = m.user_id
                OR lower(sa.email) = lower(p.email)
                OR lower(trim(sa.affiliation))
                    = lower(trim(p.affiliation))
                OR lower(trim(sa.affiliation))
                    = lower(trim(m.affiliation))
            )
      )

      AND NOT EXISTS (
          SELECT 1
          FROM public.review_assignments ra
          WHERE ra.submission_id = p_submission_id
            AND ra.reviewer_id = m.user_id
      )

    ORDER BY (
        SELECT COUNT(*)
        FROM public.review_assignments ra
        JOIN public.submissions s
            ON s.id = ra.submission_id
        WHERE ra.reviewer_id = m.user_id
          AND s.event_id = v_event
          AND ra.status <> 'declined'
    ), m.user_id

    LIMIT v_remaining;

    GET DIAGNOSTICS v_count = ROW_COUNT;

    IF v_count > 0 THEN
        UPDATE public.submissions
        SET status = 'under_review'
        WHERE id = p_submission_id;
    END IF;

    RETURN v_count;
END;
$$;


CREATE OR REPLACE FUNCTION public.assign_reviewers(
    p_submission_id uuid,
    p_n integer DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.submissions s
        JOIN public.events e ON e.id = s.event_id
        WHERE s.id = p_submission_id
          AND (
              e.organizer_id = auth.uid()
              OR EXISTS (
                  SELECT 1
                  FROM public.event_members m
                  WHERE m.event_id = e.id
                    AND m.user_id = auth.uid()
                    AND m.role = 'president'
                    AND m.invitation_status = 'accepted'
              )
          )
    ) THEN
        RAISE EXCEPTION 'Accès non autorisé'
            USING ERRCODE = '42501';
    END IF;

    RETURN public.assign_reviewers_internal(
        p_submission_id,
        p_n
    );
END;
$$;


CREATE OR REPLACE FUNCTION public.auto_assign_submission()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.submissions
        WHERE id = NEW.id
          AND status = 'submitted'
    ) THEN
        PERFORM public.assign_reviewers_internal(
            NEW.id,
            NULL
        );
    END IF;

    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_auto_assign_submission
ON public.submissions;

CREATE CONSTRAINT TRIGGER trg_auto_assign_submission
AFTER INSERT ON public.submissions
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION public.auto_assign_submission();


REVOKE ALL ON FUNCTION
    public.assign_reviewers_internal(uuid, integer)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
    public.auto_assign_submission()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
    public.assign_reviewers(uuid, integer)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.assign_reviewers(uuid, integer)
TO authenticated;

COMMIT;