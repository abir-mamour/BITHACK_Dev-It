BEGIN;

-- 1. Create or edit an event draft

CREATE OR REPLACE FUNCTION public.save_event_draft(
    p_data jsonb,
    p_event_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_id uuid;
    v_user uuid := auth.uid();
BEGIN
    IF v_user IS NULL OR
       COALESCE(public.current_user_role(), '') NOT IN
       ('organizer', 'lab_director') THEN
        RAISE EXCEPTION 'Accès non autorisé';
    END IF;

    IF p_event_id IS NULL THEN

        INSERT INTO public.events (
            type,
            title,
            organizer_id,
            entity,
            start_date,
            end_date,
            location,
            objectives,
            budget_forecast,
            call_deadline,
            review_deadline,
            program,
            status
        )
        VALUES (
            p_data->>'type',
            trim(p_data->>'title'),
            v_user,
            p_data->>'entity',
            (p_data->>'start_date')::date,
            (p_data->>'end_date')::date,
            p_data->>'location',
            p_data->>'objectives',
            (p_data->>'budget_forecast')::numeric,
            (p_data->>'call_deadline')::date,
            (p_data->>'review_deadline')::date,
            p_data->>'program',
            'draft'
        )
        RETURNING id INTO v_id;

    ELSE

        UPDATE public.events
        SET
            type = p_data->>'type',
            title = trim(p_data->>'title'),
            entity = p_data->>'entity',
            start_date = (p_data->>'start_date')::date,
            end_date = (p_data->>'end_date')::date,
            location = p_data->>'location',
            objectives = p_data->>'objectives',
            budget_forecast =
                (p_data->>'budget_forecast')::numeric,
            call_deadline =
                (p_data->>'call_deadline')::date,
            review_deadline =
                (p_data->>'review_deadline')::date,
            program = p_data->>'program',
            status = 'draft'
        WHERE id = p_event_id
          AND organizer_id = v_user
          AND status IN ('draft', 'rejected')
        RETURNING id INTO v_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Modification non autorisée';
        END IF;

    END IF;

    RETURN v_id;
END;
$$;


-- 2. Submit an event for N2 approval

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
BEGIN
    IF auth.uid() IS NULL OR
       COALESCE(public.current_user_role(), '') NOT IN
       ('organizer', 'lab_director') THEN
        RAISE EXCEPTION 'Accès non autorisé';
    END IF;

    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = p_event_id
      AND organizer_id = auth.uid()
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Manifestation introuvable';
    END IF;

    IF v_event.status NOT IN ('draft', 'rejected') THEN
        RAISE EXCEPTION 'Statut invalide';
    END IF;

    IF NULLIF(trim(v_event.title), '') IS NULL
       OR NULLIF(trim(v_event.entity), '') IS NULL
       OR NULLIF(trim(v_event.location), '') IS NULL
       OR NULLIF(trim(v_event.objectives), '') IS NULL
       OR v_event.budget_forecast IS NULL THEN
        RAISE EXCEPTION 'Dossier incomplet';
    END IF;

    IF v_event.start_date <
       (now() AT TIME ZONE 'Africa/Algiers')::date THEN
        RAISE EXCEPTION 'Date de début invalide';
    END IF;

    IF v_event.call_deadline > v_event.start_date
       OR v_event.review_deadline > v_event.start_date
       OR v_event.review_deadline < v_event.call_deadline THEN
        RAISE EXCEPTION 'Dates limites invalides';
    END IF;

    -- Reset previous decisions for resubmission.

    INSERT INTO public.event_validations (
        event_id,
        level,
        decision
    )
    VALUES
        (p_event_id, 'N2', 'pending'),
        (p_event_id, 'N3', 'pending')
    ON CONFLICT (event_id, level)
    DO UPDATE SET
        decision = 'pending',
        opinion = NULL,
        resources_allocated = NULL,
        budget_code = NULL,
        decided_by = NULL,
        decided_at = NULL;

    UPDATE public.events
    SET status = 'pending_N2',
        budget_code = NULL
    WHERE id = p_event_id;

    INSERT INTO public.notifications (
        user_id,
        event_id,
        title,
        message
    )
    SELECT
        id,
        p_event_id,
        'Nouvelle manifestation',
        'Un dossier attend votre validation N2.'
    FROM public.profiles
    WHERE global_role = 'dean';

    RETURN p_event_id;
END;
$$;


-- 3. N2 / N3 approval and rejection

CREATE OR REPLACE FUNCTION public.validate_event(
    p_event_id uuid,
    p_decision text,
    p_opinion text DEFAULT NULL,
    p_resources numeric DEFAULT NULL,
    p_budget_code text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_event public.events%ROWTYPE;
    v_role text;
    v_level text;
    v_status text;
BEGIN
    v_role := public.current_user_role();

    IF auth.uid() IS NULL OR
       COALESCE(v_role, '') NOT IN ('dean', 'rectorat') THEN
        RAISE EXCEPTION 'Accès non autorisé';
    END IF;

    IF p_decision IS NULL OR
       p_decision NOT IN ('approved', 'rejected') THEN
        RAISE EXCEPTION 'Décision invalide';
    END IF;

    IF NULLIF(trim(p_opinion), '') IS NULL THEN
        RAISE EXCEPTION 'Avis motivé obligatoire';
    END IF;

    IF p_resources IS NOT NULL AND p_resources < 0 THEN
        RAISE EXCEPTION 'Montant invalide';
    END IF;

    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = p_event_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Manifestation introuvable';
    END IF;

    IF v_role = 'dean' THEN

        IF v_event.status <> 'pending_N2' THEN
            RAISE EXCEPTION 'Validation N2 impossible';
        END IF;

        v_level := 'N2';

        IF p_decision = 'approved' THEN
            v_status := 'pending_N3';
        ELSE
            v_status := 'rejected';
        END IF;

    ELSE

        IF v_event.status <> 'pending_N3' THEN
            RAISE EXCEPTION 'Validation N3 impossible';
        END IF;

        v_level := 'N3';

        IF p_decision = 'approved' THEN

            IF p_resources IS NULL
               OR NULLIF(trim(p_budget_code), '') IS NULL THEN
                RAISE EXCEPTION
                    'Budget et code budgétaire obligatoires';
            END IF;

            v_status := 'published';

        ELSE
            v_status := 'rejected';
        END IF;

    END IF;

    INSERT INTO public.event_validations (
        event_id,
        level,
        decision,
        opinion,
        resources_allocated,
        budget_code,
        decided_by,
        decided_at
    )
    VALUES (
        p_event_id,
        v_level,
        p_decision,
        p_opinion,
        CASE WHEN p_decision = 'approved'
             THEN p_resources END,
        CASE WHEN v_level = 'N3'
                  AND p_decision = 'approved'
             THEN trim(p_budget_code) END,
        auth.uid(),
        now()
    )
    ON CONFLICT (event_id, level)
    DO UPDATE SET
        decision = EXCLUDED.decision,
        opinion = EXCLUDED.opinion,
        resources_allocated = EXCLUDED.resources_allocated,
        budget_code = EXCLUDED.budget_code,
        decided_by = EXCLUDED.decided_by,
        decided_at = EXCLUDED.decided_at;

    UPDATE public.events
    SET
        status = v_status,
        budget_code = CASE
            WHEN v_status = 'published'
            THEN trim(p_budget_code)
            ELSE budget_code
        END,
        slug = CASE
            WHEN v_status = 'published'
            THEN COALESCE(slug, 'event-' || id::text)
            ELSE slug
        END
    WHERE id = p_event_id;

    -- Preserve the decision reason in the history.

    UPDATE public.event_validation_history
    SET comment = p_opinion
    WHERE event_id = p_event_id
      AND actor_id = auth.uid()
      AND new_status = v_status
      AND created_at = now();

    INSERT INTO public.notifications (
        user_id,
        event_id,
        title,
        message
    )
    VALUES (
        v_event.organizer_id,
        p_event_id,
        'Décision ' || v_level,
        p_decision || ' : ' || p_opinion
    );

    IF v_status = 'pending_N3' THEN

        INSERT INTO public.notifications (
            user_id,
            event_id,
            title,
            message
        )
        SELECT
            id,
            p_event_id,
            'Validation N3 requise',
            'Une manifestation approuvée par N2 attend votre décision.'
        FROM public.profiles
        WHERE global_role = 'rectorat';

    END IF;

    RETURN v_status;
END;
$$;


-- 4. Retrieve authorized private events

CREATE OR REPLACE FUNCTION public.get_my_events()
RETURNS SETOF public.events
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT e.*
    FROM public.events e
    WHERE auth.uid() IS NOT NULL
      AND (
          e.organizer_id = auth.uid()

          OR (
              public.current_user_role() = 'dean'
              AND e.status IN (
                  'pending_N2',
                  'pending_N3',
                  'published',
                  'rejected',
                  'completed'
              )
          )

          OR (
              public.current_user_role() = 'rectorat'
              AND e.status IN (
                  'pending_N3',
                  'published',
                  'completed'
              )
          )
      )
    ORDER BY e.created_at DESC;
$$;


-- 5. Retrieve an authorized event dossier

CREATE OR REPLACE FUNCTION public.get_event_dossier(
    p_event_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_event public.events%ROWTYPE;
BEGIN
    SELECT *
    INTO v_event
    FROM public.get_my_events()
    WHERE id = p_event_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Accès non autorisé';
    END IF;

    RETURN jsonb_build_object(
        'event', to_jsonb(v_event),

        'validations', (
            SELECT COALESCE(
                jsonb_agg(to_jsonb(v) ORDER BY v.level),
                '[]'::jsonb
            )
            FROM public.event_validations v
            WHERE v.event_id = p_event_id
        ),

        'history', (
            SELECT COALESCE(
                jsonb_agg(to_jsonb(h) ORDER BY h.created_at),
                '[]'::jsonb
            )
            FROM public.event_validation_history h
            WHERE h.event_id = p_event_id
        )
    );
END;
$$;


-- 6. Restrict function permissions

REVOKE ALL ON FUNCTION
public.save_event_draft(jsonb, uuid)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.submit_event(uuid)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.validate_event(uuid, text, text, numeric, text)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.get_my_events()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.get_event_dossier(uuid)
FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION
public.save_event_draft(jsonb, uuid)
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.submit_event(uuid)
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.validate_event(uuid, text, text, numeric, text)
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.get_my_events()
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.get_event_dossier(uuid)
TO authenticated;

COMMIT;