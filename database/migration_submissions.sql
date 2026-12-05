BEGIN;

CREATE OR REPLACE FUNCTION public.create_submission(
    p_event_id uuid,
    p_theme_id uuid,
    p_title text,
    p_abstract text,
    p_keywords text[],
    p_file_path text,
    p_authors jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user uuid := auth.uid();
    v_submission_id uuid;
    v_number integer;
    v_author jsonb;
    v_order integer := 0;
    v_email text;
    v_author_email text;
BEGIN
    IF v_user IS NULL THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    SELECT email INTO v_email
    FROM public.profiles
    WHERE id = v_user;

    IF v_email IS NULL THEN
        RAISE EXCEPTION 'Profil introuvable.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.events
        WHERE id = p_event_id
          AND status = 'published'
          AND call_deadline >=
              (now() AT TIME ZONE 'Africa/Algiers')::date
    ) THEN
        RAISE EXCEPTION 'Appel à communications fermé.';
    END IF;

    IF p_theme_id IS NOT NULL AND NOT EXISTS (
        SELECT 1
        FROM public.themes
        WHERE id = p_theme_id
          AND event_id = p_event_id
    ) THEN
        RAISE EXCEPTION 'Thématique invalide.';
    END IF;

    IF p_title IS NULL
       OR length(trim(p_title)) NOT BETWEEN 1 AND 300
       OR p_abstract IS NULL
       OR length(trim(p_abstract)) NOT BETWEEN 1 AND 10000
    THEN
        RAISE EXCEPTION 'Titre ou résumé invalide.';
    END IF;

    IF p_keywords IS NULL
       OR cardinality(p_keywords) NOT BETWEEN 1 AND 10
       OR EXISTS (
           SELECT 1
           FROM unnest(p_keywords) AS k(value)
           WHERE value IS NULL
              OR length(trim(value)) NOT BETWEEN 1 AND 100
       )
    THEN
        RAISE EXCEPTION 'Mots-clés invalides.';
    END IF;

    IF p_file_path IS NULL
       OR split_part(p_file_path, '/', 1) <> v_user::text
       OR lower(right(p_file_path, 4)) <> '.pdf'
       OR NOT EXISTS (
           SELECT 1
           FROM storage.objects
           WHERE bucket_id = 'submissions'
             AND name = p_file_path
       )
    THEN
        RAISE EXCEPTION 'Document PDF introuvable.';
    END IF;

    IF p_authors IS NULL
       OR jsonb_typeof(p_authors) <> 'array'
    THEN
        RAISE EXCEPTION 'Liste des auteurs invalide.';
    END IF;

    IF jsonb_array_length(p_authors) NOT BETWEEN 1 AND 20 THEN
        RAISE EXCEPTION 'Nombre d''auteurs invalide.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM jsonb_array_elements(p_authors) AS a
        WHERE lower(trim(a->>'email')) = lower(v_email)
    ) THEN
        RAISE EXCEPTION
            'Le déposant doit figurer parmi les auteurs.';
    END IF;

    INSERT INTO public.submissions (
        event_id,
        theme_id,
        title,
        abstract,
        keywords,
        file_path,
        submitted_by,
        status
    )
    VALUES (
        p_event_id,
        p_theme_id,
        trim(p_title),
        trim(p_abstract),
        p_keywords,
        p_file_path,
        v_user,
        'submitted'
    )
    RETURNING id, number
    INTO v_submission_id, v_number;

    FOR v_author IN
        SELECT value
        FROM jsonb_array_elements(p_authors)
    LOOP
        v_order := v_order + 1;

        v_author_email :=
            lower(trim(v_author->>'email'));

        IF coalesce(trim(v_author->>'author_name'), '') = ''
           OR coalesce(trim(v_author->>'affiliation'), '') = ''
           OR coalesce(v_author_email, '') = ''
           OR v_author_email !~
              '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
        THEN
            RAISE EXCEPTION 'Informations auteur invalides.';
        END IF;

        INSERT INTO public.submission_authors (
            submission_id,
            user_id,
            author_name,
            email,
            affiliation,
            is_corresponding,
            author_order
        )
        VALUES (
            v_submission_id,
            CASE
                WHEN v_author_email = lower(v_email)
                THEN v_user
                ELSE NULL
            END,
            trim(v_author->>'author_name'),
            v_author_email,
            trim(v_author->>'affiliation'),
            v_author_email = lower(v_email),
            v_order
        );
    END LOOP;

    INSERT INTO public.notifications (
        user_id,
        event_id,
        title,
        message
    )
    VALUES (
        v_user,
        p_event_id,
        'Communication reçue',
        'Votre communication SUB-' ||
        v_number::text || ' a été enregistrée.'
    );

    INSERT INTO public.audit_log (
        actor_id,
        action,
        entity,
        entity_id
    )
    VALUES (
        v_user,
        'submission_created',
        'submissions',
        v_submission_id
    );

    RETURN jsonb_build_object(
        'id', v_submission_id,
        'number', v_number,
        'status', 'submitted',
        'message', 'Communication enregistrée.'
    );
END;
$$;


CREATE OR REPLACE FUNCTION public.my_submissions()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', s.id,
                'number', s.number,
                'title', s.title,
                'event_id', s.event_id,
                'event_title', e.title,
                'status', s.status,
                'decision', s.decision,
                'submitted_at', s.submitted_at,
                'decided_at', s.decided_at,
                'version', s.version
            )
            ORDER BY s.submitted_at DESC
        ),
        '[]'::jsonb
    )
    FROM public.submissions s
    JOIN public.events e
        ON e.id = s.event_id
    WHERE s.submitted_by = auth.uid()
       OR EXISTS (
           SELECT 1
           FROM public.submission_authors a
           WHERE a.submission_id = s.id
             AND a.user_id = auth.uid()
       );
$$;


REVOKE ALL ON FUNCTION public.create_submission(
    uuid, uuid, text, text, text[], text, jsonb
) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.create_submission(
    uuid, uuid, text, text, text[], text, jsonb
) TO authenticated;

REVOKE ALL ON FUNCTION public.my_submissions()
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.my_submissions()
TO authenticated;

COMMIT;