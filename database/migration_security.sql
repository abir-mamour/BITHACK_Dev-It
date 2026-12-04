BEGIN;

-- ============================================
-- 1. ENABLE ROW LEVEL SECURITY
-- ============================================

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_validations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.themes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.submission_authors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.evaluation_criteria ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.review_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.evaluations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.registration_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.registrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.generated_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;


-- ============================================
-- 2. AUTOMATIC PROFILE CREATION
-- ============================================

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.profiles (
        id,
        full_name,
        email,
        global_role,
        is_external
    )
    VALUES (
        NEW.id,
        COALESCE(
            NULLIF(NEW.raw_user_meta_data ->> 'full_name', ''),
            split_part(NEW.email, '@', 1)
        ),
        NEW.email,
        'participant',
        TRUE
    )
    ON CONFLICT (id) DO NOTHING;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_ms_create_profile ON auth.users;

CREATE TRIGGER trg_ms_create_profile
AFTER INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.handle_new_user();

REVOKE ALL ON FUNCTION public.handle_new_user()
FROM PUBLIC, anon, authenticated;


-- ============================================
-- 3. SECURE ROLE RETRIEVAL
-- ============================================

CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT global_role
    FROM public.profiles
    WHERE id = auth.uid();
$$;

REVOKE ALL ON FUNCTION public.current_user_role()
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.current_user_role()
TO authenticated;

GRANT SELECT ON public.profiles TO authenticated;

REVOKE INSERT, UPDATE, DELETE ON public.profiles
FROM PUBLIC, anon, authenticated;


-- ============================================
-- 4. EVENT SECURITY
-- ============================================

ALTER TABLE public.events
ADD COLUMN IF NOT EXISTS updated_at timestamptz
DEFAULT now();

ALTER TABLE public.events
ADD COLUMN IF NOT EXISTS program text;

ALTER TABLE public.events
DROP CONSTRAINT IF EXISTS events_positive_budget;

ALTER TABLE public.events
ADD CONSTRAINT events_positive_budget
CHECK (budget_forecast >= 0);

ALTER TABLE public.event_validations
DROP CONSTRAINT IF EXISTS validation_positive_resources;

ALTER TABLE public.event_validations
ADD CONSTRAINT validation_positive_resources
CHECK (resources_allocated >= 0);


-- ============================================
-- 5. VALIDATION HISTORY
-- ============================================

CREATE TABLE IF NOT EXISTS public.event_validation_history (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    event_id uuid NOT NULL
        REFERENCES public.events(id)
        ON DELETE CASCADE,

    actor_id uuid
        REFERENCES public.profiles(id),

    previous_status text,

    new_status text NOT NULL,

    comment text,

    created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.event_validation_history
ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS validation_history_read
ON public.event_validation_history;

CREATE POLICY validation_history_read
ON public.event_validation_history
FOR SELECT
TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.events e
        WHERE e.id = event_id
        AND e.organizer_id = auth.uid()
    )
    OR public.current_user_role() IN (
        'dean',
        'rectorat'
    )
);

REVOKE ALL ON public.event_validation_history
FROM PUBLIC, anon, authenticated;


-- ============================================
-- 6. EVENT WORKFLOW PROTECTION
-- ============================================

CREATE OR REPLACE FUNCTION public.check_event_transition()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at := now();

    IF OLD.status = NEW.status THEN
        RETURN NEW;
    END IF;

    IF NOT (
        (OLD.status = 'draft'
            AND NEW.status = 'pending_N2')

        OR (OLD.status = 'pending_N2'
            AND NEW.status IN ('pending_N3', 'rejected'))

        OR (OLD.status = 'pending_N3'
            AND NEW.status IN ('published', 'rejected'))

        OR (OLD.status = 'rejected'
            AND NEW.status IN ('draft', 'pending_N2'))

        OR (OLD.status = 'published'
            AND NEW.status = 'completed')
    ) THEN
        RAISE EXCEPTION 'Transition de statut interdite';
    END IF;

    IF NEW.status = 'pending_N3' AND NOT EXISTS (
        SELECT 1
        FROM public.event_validations
        WHERE event_id = NEW.id
          AND level = 'N2'
          AND decision = 'approved'
    ) THEN
        RAISE EXCEPTION 'Validation N2 obligatoire';
    END IF;

    IF NEW.status = 'published' AND (
        NOT EXISTS (
            SELECT 1
            FROM public.event_validations
            WHERE event_id = NEW.id
              AND level = 'N2'
              AND decision = 'approved'
        )
        OR NOT EXISTS (
            SELECT 1
            FROM public.event_validations
            WHERE event_id = NEW.id
              AND level = 'N3'
              AND decision = 'approved'
              AND resources_allocated IS NOT NULL
              AND NULLIF(trim(budget_code), '') IS NOT NULL
        )
    ) THEN
        RAISE EXCEPTION 'Validations N2 et N3 obligatoires';
    END IF;

    IF NEW.status = 'completed'
       AND CURRENT_DATE <= NEW.end_date THEN
        RAISE EXCEPTION 'Manifestation non terminée';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_check_event_transition
ON public.events;

CREATE TRIGGER trg_check_event_transition
BEFORE UPDATE ON public.events
FOR EACH ROW
EXECUTE FUNCTION public.check_event_transition();


-- ============================================
-- 7. AUTOMATIC EVENT HISTORY
-- ============================================

CREATE OR REPLACE FUNCTION public.log_event_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF OLD.status IS DISTINCT FROM NEW.status THEN

        INSERT INTO public.event_validation_history (
            event_id,
            actor_id,
            previous_status,
            new_status
        )
        VALUES (
            NEW.id,
            auth.uid(),
            OLD.status,
            NEW.status
        );

        INSERT INTO public.audit_log (
            actor_id,
            action,
            entity,
            entity_id
        )
        VALUES (
            auth.uid(),
            OLD.status || ' -> ' || NEW.status,
            'events',
            NEW.id
        );

    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_event_transition
ON public.events;

CREATE TRIGGER trg_log_event_transition
AFTER UPDATE ON public.events
FOR EACH ROW
EXECUTE FUNCTION public.log_event_transition();


-- ============================================
-- 8. PROTECT PUBLIC EVENT INFORMATION
-- ============================================

REVOKE ALL ON public.events
FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE VIEW public.public_events
WITH (security_barrier = true)
AS
SELECT
    id,
    type,
    title,
    entity,
    start_date,
    end_date,
    location,
    objectives,
    call_deadline,
    review_deadline,
    program,
    slug
FROM public.events
WHERE status = 'published';

REVOKE ALL ON public.public_events
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON public.public_events
TO anon, authenticated;


-- ============================================
-- 9. SUBMISSION DEADLINE
-- ============================================

CREATE OR REPLACE FUNCTION public.check_call_deadline()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    v_deadline date;
    v_status text;
BEGIN
    SELECT call_deadline, status
    INTO v_deadline, v_status
    FROM public.events
    WHERE id = NEW.event_id;

    IF NOT FOUND OR v_status <> 'published' THEN
        RAISE EXCEPTION 'Manifestation non publiée';
    END IF;

    IF v_deadline IS NULL THEN
        RAISE EXCEPTION 'Appel à communications non ouvert';
    END IF;

    IF (now() AT TIME ZONE 'Africa/Algiers')::date
       > v_deadline THEN
        RAISE EXCEPTION 'Appel à communications clôturé';
    END IF;

    RETURN NEW;
END;
$$;


-- ============================================
-- 10. SECURE SUBMISSION NUMBER
-- ============================================

CREATE OR REPLACE FUNCTION public.set_submission_number()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    PERFORM pg_advisory_xact_lock(
        hashtext(NEW.event_id::text)
    );

    SELECT COALESCE(MAX(number), 0) + 1
    INTO NEW.number
    FROM public.submissions
    WHERE event_id = NEW.event_id;

    RETURN NEW;
END;
$$;


-- ============================================
-- 11. SECURE AUTOMATIC REVIEWER ASSIGNMENT
-- ============================================

CREATE OR REPLACE FUNCTION public.assign_reviewers(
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
    v_n integer;
    v_due timestamptz;
    v_count integer;
    v_existing integer;
    v_remaining integer;
    v_status text;
BEGIN
    SELECT event_id, status
    INTO v_event, v_status
    FROM public.submissions
    WHERE id = p_submission_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Soumission introuvable';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.events
        WHERE id = v_event
          AND organizer_id = auth.uid()
    )
    AND NOT EXISTS (
        SELECT 1
        FROM public.event_members
        WHERE event_id = v_event
          AND user_id = auth.uid()
          AND role = 'president'
          AND invitation_status = 'accepted'
    ) THEN
        RAISE EXCEPTION 'Accès non autorisé';
    END IF;

    IF v_status NOT IN ('submitted', 'under_review') THEN
        RAISE EXCEPTION 'Statut de soumission invalide';
    END IF;

    -- Serialize assignments for this event.
    PERFORM pg_advisory_xact_lock(
        hashtext(v_event::text)
    );

    SELECT
        COALESCE(p_n, reviewers_per_submission),
        (review_deadline + 1)::timestamp
            AT TIME ZONE 'Africa/Algiers'
    INTO v_n, v_due
    FROM public.events
    WHERE id = v_event;

    IF v_n IS NULL OR v_n < 1 THEN
        RAISE EXCEPTION 'Nombre de rapporteurs invalide';
    END IF;

    SELECT COUNT(*)
    INTO v_existing
    FROM public.review_assignments
    WHERE submission_id = p_submission_id
      AND status <> 'declined';

    v_remaining := GREATEST(v_n - v_existing, 0);

    IF v_remaining = 0 THEN
        RETURN 0;
    END IF;

    -- Refuse assignment if author affiliations are unknown.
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
        RAISE EXCEPTION 'Affiliations des auteurs requises';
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
        auth.uid(),
        'pending',
        v_due

    FROM public.event_members m

    JOIN public.profiles p
        ON p.id = m.user_id

    WHERE m.event_id = v_event
      AND m.role = 'reviewer'
      AND m.invitation_status = 'accepted'

      AND NULLIF(trim(p.affiliation), '') IS NOT NULL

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

REVOKE ALL ON FUNCTION public.assign_reviewers(uuid, integer)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE
ON FUNCTION public.assign_reviewers(uuid, integer)
TO authenticated;


-- ============================================
-- 12. PROTECT REGISTRATION CATEGORIES
-- ============================================

CREATE UNIQUE INDEX IF NOT EXISTS
registration_categories_id_event_unique
ON public.registration_categories(id, event_id);

ALTER TABLE public.registrations
DROP CONSTRAINT IF EXISTS registrations_category_event_fk;

ALTER TABLE public.registrations
ADD CONSTRAINT registrations_category_event_fk
FOREIGN KEY (category_id, event_id)
REFERENCES public.registration_categories(id, event_id);


-- ============================================
-- 13. PREVENT DUPLICATE SUCCESSFUL PAYMENTS
-- ============================================

CREATE UNIQUE INDEX IF NOT EXISTS
one_successful_payment_per_registration
ON public.payment_transactions(registration_id)
WHERE status = 'success';

CREATE UNIQUE INDEX IF NOT EXISTS
unique_registration_transaction_ref
ON public.registrations(transaction_ref)
WHERE transaction_ref IS NOT NULL;


-- ============================================
-- 14. PROTECT DOCUMENT GENERATION
-- ============================================

CREATE UNIQUE INDEX IF NOT EXISTS
one_document_per_registration_type
ON public.generated_documents(registration_id, type);

CREATE OR REPLACE FUNCTION public.check_document_eligibility()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    v_payment text;
    v_attended boolean;
    v_end_date date;
BEGIN
    SELECT
        r.payment_status,
        r.attended,
        e.end_date
    INTO
        v_payment,
        v_attended,
        v_end_date
    FROM public.registrations r
    JOIN public.events e
        ON e.id = r.event_id
    WHERE r.id = NEW.registration_id;

    IF NOT FOUND OR v_payment <> 'paid' THEN
        RAISE EXCEPTION 'Paiement non confirmé';
    END IF;

    IF NEW.type = 'attestation' THEN

        IF v_attended IS DISTINCT FROM TRUE THEN
            RAISE EXCEPTION 'Présence non confirmée';
        END IF;

        IF (now() AT TIME ZONE 'Africa/Algiers')::date
           <= v_end_date THEN
            RAISE EXCEPTION 'Manifestation non terminée';
        END IF;

    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_check_document_eligibility
ON public.generated_documents;

CREATE TRIGGER trg_check_document_eligibility
BEFORE INSERT OR UPDATE
ON public.generated_documents
FOR EACH ROW
EXECUTE FUNCTION public.check_document_eligibility();


-- ============================================
-- 15. NOTIFICATION PERMISSIONS
-- ============================================

DROP POLICY IF EXISTS notifications_update_own
ON public.notifications;

CREATE POLICY notifications_update_own
ON public.notifications
FOR UPDATE
TO authenticated
USING (user_id = auth.uid())
WITH CHECK (user_id = auth.uid());

GRANT SELECT ON public.notifications
TO authenticated;

REVOKE UPDATE ON public.notifications
FROM PUBLIC, anon, authenticated;

GRANT UPDATE (is_read)
ON public.notifications
TO authenticated;


-- ============================================
-- 16. RESTRICT INTERNAL TRIGGER FUNCTIONS
-- ============================================

REVOKE ALL ON FUNCTION public.set_submission_number()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.check_call_deadline()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.compute_total_score()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.complete_review_assignment()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.link_member_on_profile()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.check_event_transition()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.log_event_transition()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.check_document_eligibility()
FROM PUBLIC, anon, authenticated;


-- ============================================
-- FINISH
-- ============================================

COMMIT;