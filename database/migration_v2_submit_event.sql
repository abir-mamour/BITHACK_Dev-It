BEGIN;

-- 1. Protect the new status transitions.

CREATE OR REPLACE FUNCTION public.check_event_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_entity_type text;
    v_circuit text[];
    v_level text;
    v_position integer;
    v_expected text;
BEGIN
    NEW.updated_at := now();

    IF OLD.status = NEW.status THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'rejected'
       AND NEW.status = 'draft' THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'published'
       AND NEW.status = 'completed' THEN

        IF (now() AT TIME ZONE 'Africa/Algiers')::date
           <= NEW.end_date THEN
            RAISE EXCEPTION 'Manifestation non terminée.';
        END IF;

        RETURN NEW;
    END IF;

    SELECT type INTO v_entity_type
    FROM public.organizing_entities
    WHERE id = NEW.organizing_entity_id;

    v_circuit := public.event_validation_circuit(
        v_entity_type,
        NEW.scope
    );

    IF OLD.status IN ('draft', 'rejected') THEN

        IF NEW.status <> 'pending_' || v_circuit[1] THEN
            RAISE EXCEPTION 'Circuit de validation invalide.';
        END IF;

        RETURN NEW;
    END IF;

    v_level := replace(OLD.status, 'pending_', '');
    v_position := array_position(v_circuit, v_level);

    IF v_position IS NULL THEN
        RAISE EXCEPTION 'Transition interdite.';
    END IF;

    IF NEW.status = 'rejected' THEN

        IF NOT EXISTS (
            SELECT 1
            FROM public.event_validations
            WHERE event_id = NEW.id
              AND level = v_level
              AND decision = 'rejected'
              AND NULLIF(trim(opinion), '') IS NOT NULL
        ) THEN
            RAISE EXCEPTION 'Refus motivé obligatoire.';
        END IF;

        RETURN NEW;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM unnest(v_circuit[1:v_position]) AS c(level)
        WHERE NOT EXISTS (
            SELECT 1
            FROM public.event_validations v
            WHERE v.event_id = NEW.id
              AND v.level = c.level
              AND v.decision = 'approved'
        )
    ) THEN
        RAISE EXCEPTION 'Validation préalable obligatoire.';
    END IF;

    IF v_position = cardinality(v_circuit) THEN

        v_expected := 'published';

        IF NOT EXISTS (
            SELECT 1
            FROM public.event_validations
            WHERE event_id = NEW.id
              AND level = v_level
              AND decision = 'approved'
              AND resources_allocated IS NOT NULL
              AND NULLIF(trim(budget_code), '') IS NOT NULL
              AND budget_code = NEW.budget_code
        ) THEN
            RAISE EXCEPTION 'Budget et code budgétaire obligatoires.';
        END IF;

    ELSE
        v_expected := 'pending_' || v_circuit[v_position + 1];
    END IF;

    IF NEW.status <> v_expected THEN
        RAISE EXCEPTION 'Transition de statut interdite.';
    END IF;

    RETURN NEW;
END;
$$;


-- 2. Identify authorized validators.

CREATE OR REPLACE FUNCTION public.can_validate_event(
    p_event_id uuid,
    p_user_id uuid,
    p_level text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.events e
        JOIN public.organizing_entities oe
            ON oe.id = e.organizing_entity_id
        JOIN public.profiles p
            ON p.id = p_user_id
        WHERE e.id = p_event_id
          AND (
              (
                  p_level = 'N1'
                  AND p.global_role = 'department'
                  AND p.entity_id = oe.id
                  AND oe.type = 'department'
              )
              OR (
                  p_level = 'N4'
                  AND p.global_role = 'lab_director'
                  AND p.entity_id = oe.id
                  AND oe.type = 'laboratory'
              )
              OR (
                  p_level = 'N2'
                  AND p.global_role = 'dean'
                  AND p.faculty_id = oe.faculty_id
              )
              OR (
                  p_level = 'N3'
                  AND p.global_role = 'rectorat'
              )
          )
    );
$$;

REVOKE ALL ON FUNCTION
    public.can_validate_event(uuid, uuid, text)
FROM PUBLIC, anon, authenticated;


-- 3. Submit an event using the correct circuit.

CREATE OR REPLACE FUNCTION public.submit_event(
    p_event_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_event public.events%ROWTYPE;
    v_entity public.organizing_entities%ROWTYPE;
    v_circuit text[];
    v_minimum integer;
    v_today date :=
        (now() AT TIME ZONE 'Africa/Algiers')::date;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = p_event_id
      AND organizer_id = auth.uid()
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Manifestation introuvable.';
    END IF;

    IF v_event.status NOT IN ('draft', 'rejected') THEN
        RAISE EXCEPTION 'Statut invalide.';
    END IF;

    SELECT oe.*
    INTO v_entity
    FROM public.organizing_entities oe
    JOIN public.profiles p ON p.entity_id = oe.id
    WHERE oe.id = v_event.organizing_entity_id
      AND p.id = auth.uid()
      AND p.global_role IN (
          'organizer', 'department',
          'lab_director', 'dean', 'rectorat'
      );

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Entité organisatrice invalide.';
    END IF;

    IF NULLIF(trim(v_event.title), '') IS NULL
       OR NULLIF(trim(v_event.location), '') IS NULL
       OR NULLIF(trim(v_event.objectives), '') IS NULL
       OR v_event.budget_forecast IS NULL
       OR v_event.start_date IS NULL
       OR v_event.end_date IS NULL THEN

        RAISE EXCEPTION 'Dossier incomplet.';
    END IF;

    IF v_event.end_date < v_event.start_date THEN
        RAISE EXCEPTION 'Dates invalides.';
    END IF;

    SELECT minimum_days
    INTO v_minimum
    FROM public.event_scope_rules
    WHERE scope = v_event.scope;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Portée invalide.';
    END IF;

    IF v_event.start_date - v_today < v_minimum THEN
        RAISE EXCEPTION
            'Délai minimum de dépôt : % jours.',
            v_minimum;
    END IF;

    IF v_event.call_deadline > v_event.start_date
       OR v_event.review_deadline > v_event.start_date
       OR v_event.review_deadline < v_event.call_deadline THEN

        RAISE EXCEPTION 'Dates limites invalides.';
    END IF;

    v_circuit := public.event_validation_circuit(
        v_entity.type,
        v_event.scope
    );

    -- Reset previous validation decisions.

    DELETE FROM public.event_validations
    WHERE event_id = p_event_id;

    INSERT INTO public.event_validations (
        event_id,
        level,
        decision
    )
    SELECT
        p_event_id,
        c.level,
        'pending'
    FROM unnest(v_circuit) AS c(level);

    UPDATE public.events
    SET
        status = 'pending_' || v_circuit[1],
        submitted_at = now(),
        budget_code = NULL,
        author_registration_deadline = COALESCE(
            author_registration_deadline,
            start_date - 15
        )
    WHERE id = p_event_id;

    -- Notify only the authorized validators.

    INSERT INTO public.notifications (
        user_id,
        event_id,
        title,
        message
    )
    SELECT
        p.id,
        p_event_id,
        'Nouvelle manifestation',
        'Un dossier attend votre validation '
            || v_circuit[1] || '.'
    FROM public.profiles p
    WHERE public.can_validate_event(
        p_event_id,
        p.id,
        v_circuit[1]
    );

    RETURN p_event_id;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_event(uuid)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.submit_event(uuid)
TO authenticated;

COMMIT;