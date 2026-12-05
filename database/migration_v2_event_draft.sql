BEGIN;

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
    v_entity public.organizing_entities%ROWTYPE;
    v_type text := p_data->>'type';
    v_scope text := p_data->>'scope';
    v_format text := COALESCE(
        p_data->>'format', 'in_person'
    );
    v_scopes text[];
BEGIN
    IF v_user IS NULL OR
       COALESCE(public.current_user_role(), '') NOT IN (
           'organizer',
           'department',
           'lab_director',
           'dean',
           'rectorat'
       ) THEN
        RAISE EXCEPTION 'Accès non autorisé'
            USING ERRCODE = '42501';
    END IF;

    SELECT e.*
    INTO v_entity
    FROM public.organizing_entities e
    JOIN public.profiles p ON p.entity_id = e.id
    WHERE p.id = v_user;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Entité organisatrice non configurée.';
    END IF;

    SELECT scopes
    INTO v_scopes
    FROM public.event_types
    WHERE code = v_type;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Type de manifestation invalide.';
    END IF;

    IF v_scope IS NULL AND cardinality(v_scopes) = 1 THEN
        v_scope := v_scopes[1];
    END IF;

    IF v_scope IS NULL OR NOT (v_scope = ANY(v_scopes)) THEN
        RAISE EXCEPTION 'Portée incompatible avec le type.';
    END IF;

    IF v_format NOT IN (
        'in_person', 'hybrid', 'online'
    ) THEN
        RAISE EXCEPTION 'Format invalide.';
    END IF;

    IF NULLIF(trim(p_data->>'title'), '') IS NULL THEN
        RAISE EXCEPTION 'Titre obligatoire.';
    END IF;

    IF p_event_id IS NULL THEN

        INSERT INTO public.events (
            type,
            scope,
            format,
            title,
            organizer_id,
            entity,
            organizing_entity_id,
            start_date,
            end_date,
            location,
            objectives,
            budget_forecast,
            call_deadline,
            review_deadline,
            author_registration_deadline,
            capacity,
            program,
            status
        )
        VALUES (
            v_type,
            v_scope,
            v_format,
            trim(p_data->>'title'),
            v_user,
            v_entity.name,
            v_entity.id,
            (p_data->>'start_date')::date,
            (p_data->>'end_date')::date,
            trim(p_data->>'location'),
            p_data->>'objectives',
            NULLIF(p_data->>'budget_forecast', '')::numeric,
            NULLIF(p_data->>'call_deadline', '')::date,
            NULLIF(p_data->>'review_deadline', '')::date,
            NULLIF(p_data->>'author_registration_deadline', '')::date,
            NULLIF(p_data->>'capacity', '')::integer,
            p_data->>'program',
            'draft'
        )
        RETURNING id INTO v_id;

    ELSE

        UPDATE public.events
        SET
            type = v_type,
            scope = v_scope,
            format = v_format,
            title = trim(p_data->>'title'),
            entity = v_entity.name,
            organizing_entity_id = v_entity.id,
            start_date = (p_data->>'start_date')::date,
            end_date = (p_data->>'end_date')::date,
            location = trim(p_data->>'location'),
            objectives = p_data->>'objectives',
            budget_forecast =
                NULLIF(p_data->>'budget_forecast', '')::numeric,
            call_deadline =
                NULLIF(p_data->>'call_deadline', '')::date,
            review_deadline =
                NULLIF(p_data->>'review_deadline', '')::date,
            author_registration_deadline =
                NULLIF(p_data->>'author_registration_deadline', '')::date,
            capacity =
                NULLIF(p_data->>'capacity', '')::integer,
            program = p_data->>'program',
            status = 'draft'
        WHERE id = p_event_id
          AND organizer_id = v_user
          AND status IN ('draft', 'rejected')
        RETURNING id INTO v_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Modification non autorisée'
                USING ERRCODE = '42501';
        END IF;

    END IF;

    RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION
    public.save_event_draft(jsonb, uuid)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.save_event_draft(jsonb, uuid)
TO authenticated;

COMMIT;