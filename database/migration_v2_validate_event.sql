BEGIN;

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
    v_entity_type text;
    v_circuit text[];
    v_level text;
    v_position integer;
    v_status text;
    v_final boolean;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    IF p_decision IS NULL OR
       p_decision NOT IN ('approved', 'rejected') THEN
        RAISE EXCEPTION 'Décision invalide.';
    END IF;

    IF NULLIF(trim(p_opinion), '') IS NULL THEN
        RAISE EXCEPTION 'Avis motivé obligatoire.';
    END IF;

    IF p_resources IS NOT NULL AND p_resources < 0 THEN
        RAISE EXCEPTION 'Montant invalide.';
    END IF;

    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = p_event_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Manifestation introuvable.';
    END IF;

    IF v_event.status NOT IN (
        'pending_N1',
        'pending_N4',
        'pending_N2',
        'pending_N3'
    ) THEN
        RAISE EXCEPTION 'Validation impossible.';
    END IF;

    v_level := replace(v_event.status, 'pending_', '');

    IF NOT public.can_validate_event(
        p_event_id,
        auth.uid(),
        v_level
    ) THEN
        RAISE EXCEPTION 'Validation non autorisée.';
    END IF;

    SELECT type
    INTO v_entity_type
    FROM public.organizing_entities
    WHERE id = v_event.organizing_entity_id;

    v_circuit := public.event_validation_circuit(
        v_entity_type,
        v_event.scope
    );

    v_position := array_position(v_circuit, v_level);

    IF v_position IS NULL THEN
        RAISE EXCEPTION 'Circuit de validation invalide.';
    END IF;

    v_final := v_position = cardinality(v_circuit);

    -- Determine the next status.

    IF p_decision = 'rejected' THEN

        v_status := 'rejected';

    ELSIF v_final THEN

        IF p_resources IS NULL
           OR NULLIF(trim(p_budget_code), '') IS NULL THEN
            RAISE EXCEPTION
                'Budget et code budgétaire obligatoires.';
        END IF;

        v_status := 'published';

    ELSE

        v_status :=
            'pending_' || v_circuit[v_position + 1];

    END IF;

    -- Record the decision.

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
        trim(p_opinion),
        CASE
            WHEN p_decision = 'approved'
            THEN p_resources
        END,
        CASE
            WHEN p_decision = 'approved' AND v_final
            THEN trim(p_budget_code)
        END,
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

    -- Update the event.

    UPDATE public.events
    SET
        status = v_status,
        budget_code = CASE
            WHEN v_status = 'published'
            THEN trim(p_budget_code)
            ELSE NULL
        END,
        slug = CASE
            WHEN v_status = 'published'
            THEN COALESCE(slug, 'event-' || id::text)
            ELSE slug
        END
    WHERE id = p_event_id;

    -- Preserve the decision reason.

    UPDATE public.event_validation_history
    SET comment = trim(p_opinion)
    WHERE event_id = p_event_id
      AND actor_id = auth.uid()
      AND new_status = v_status
      AND created_at = now();

    -- Notify the organizer.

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
        CASE
            WHEN p_decision = 'rejected'
            THEN 'Dossier refusé : ' || p_opinion

            WHEN v_status = 'published'
            THEN 'Votre manifestation est publiée.'

            ELSE 'Dossier approuvé par ' || v_level
                 || ' : ' || p_opinion
        END
    );

    -- Notify the next authorized validators.

    IF p_decision = 'approved' AND NOT v_final THEN

        INSERT INTO public.notifications (
            user_id,
            event_id,
            title,
            message
        )
        SELECT
            p.id,
            p_event_id,
            'Validation requise',
            'Un dossier attend votre validation '
                || v_circuit[v_position + 1] || '.'
        FROM public.profiles p
        WHERE public.can_validate_event(
            p_event_id,
            p.id,
            v_circuit[v_position + 1]
        );

    END IF;

    RETURN v_status;
END;
$$;

REVOKE ALL ON FUNCTION public.validate_event(
    uuid, text, text, numeric, text
)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.validate_event(
    uuid, text, text, numeric, text
)
TO authenticated;

COMMIT;