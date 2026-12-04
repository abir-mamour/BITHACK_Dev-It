-- Supabase repair for the reported schema: README migration 22 and migrations 29?38.

-- Run once on the database that returned these steps as MISSING.

BEGIN;

-- Step 22: migration_v2_validate_event.sql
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

-- Step 29: migration_r6_program.sql
CREATE TABLE public.program_sessions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
    title text NOT NULL CHECK (length(title) BETWEEN 1 AND 200),
    kind text NOT NULL CHECK (kind IN ('oral', 'poster', 'keynote')),
    starts_at timestamptz NOT NULL,
    ends_at timestamptz NOT NULL CHECK (ends_at > starts_at),
    room text CHECK (length(room) <= 200),
    video_url text CHECK (length(video_url) <= 1000),
    chair text NOT NULL CHECK (length(chair) BETWEEN 1 AND 200),
    guest_name text CHECK (length(guest_name) <= 200),
    guest_affiliation text CHECK (length(guest_affiliation) <= 200),
    guest_title text CHECK (length(guest_title) <= 200),
    guest_email text CHECK (length(guest_email) <= 254),
    guest_remote boolean NOT NULL DEFAULT false
);

CREATE INDEX program_sessions_event ON public.program_sessions (event_id, starts_at);
ALTER TABLE public.program_sessions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.program_sessions FROM PUBLIC, anon, authenticated;

CREATE TABLE public.program_communications (
    session_id uuid NOT NULL REFERENCES public.program_sessions(id) ON DELETE CASCADE,
    submission_id uuid PRIMARY KEY REFERENCES public.submissions(id) ON DELETE CASCADE,
    reminder_sent_at timestamptz,
    withdrawn_at timestamptz
);

ALTER TABLE public.program_communications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.program_communications FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.program_author_paid(p_submission_id uuid, p_deadline date)
RETURNS boolean
LANGUAGE sql STABLE SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.submissions s
        JOIN public.registrations r ON r.event_id = s.event_id
        WHERE s.id = p_submission_id
          AND r.payment_status = 'paid'
          AND (
              r.user_id = s.submitted_by OR EXISTS (
                  SELECT 1 FROM public.submission_authors a
                  WHERE a.submission_id = s.id
                    AND (a.user_id = r.user_id OR lower(a.email) = lower(r.email))
              )
          )
          AND EXISTS (
              SELECT 1 FROM public.payment_transactions t
              WHERE t.registration_id = r.id AND t.status = 'success'
                AND (t.created_at AT TIME ZONE 'Africa/Algiers')::date <= p_deadline
          )
    );
$$;

CREATE FUNCTION public.get_event_program(p_event_id uuid, p_manage boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event public.events%ROWTYPE;
    v_today date := (now() AT TIME ZONE 'Africa/Algiers')::date;
BEGIN
    SELECT * INTO v_event FROM public.events WHERE id = p_event_id;
    IF NOT FOUND OR (
        p_manage IS NOT TRUE AND v_event.status NOT IN ('published', 'completed')
    ) THEN
        RETURN NULL;
    END IF;
    IF p_manage IS TRUE AND v_event.organizer_id IS DISTINCT FROM auth.uid() THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;

    RETURN jsonb_build_object(
        'title', v_event.title,
        'format', v_event.format,
        'sessions', coalesce((
            SELECT jsonb_agg(
                (to_jsonb(ps) - 'video_url' - 'guest_email') || jsonb_build_object(
                    'video_url', CASE WHEN p_manage IS TRUE THEN ps.video_url END,
                    'guest_email', CASE WHEN p_manage IS TRUE THEN ps.guest_email END,
                    'has_video', ps.video_url IS NOT NULL,
                    'communications', coalesce((
                        SELECT jsonb_agg(jsonb_build_object(
                            'id', s.id, 'title', s.title, 'abstract', s.abstract,
                            'authors', coalesce((
                                SELECT jsonb_agg(jsonb_build_object(
                                    'name', sa.author_name, 'affiliation', sa.affiliation
                                ) ORDER BY sa.author_order)
                                FROM public.submission_authors sa WHERE sa.submission_id = s.id
                            ), '[]'::jsonb),
                            'withdrawn', pc.withdrawn_at IS NOT NULL OR (
                                v_today > coalesce(v_event.author_registration_deadline, v_event.start_date - 15)
                                AND NOT public.program_author_paid(
                                    s.id, coalesce(v_event.author_registration_deadline, v_event.start_date - 15)
                                )
                            )
                        ) ORDER BY s.number)
                        FROM public.program_communications pc
                        JOIN public.submissions s ON s.id = pc.submission_id AND s.status = 'accepted'
                        WHERE pc.session_id = ps.id
                          AND (p_manage IS TRUE OR (
                            pc.withdrawn_at IS NULL AND (
                                v_today <= coalesce(v_event.author_registration_deadline, v_event.start_date - 15)
                                OR public.program_author_paid(
                                    s.id, coalesce(v_event.author_registration_deadline, v_event.start_date - 15)
                                )
                            )
                          ))
                    ), '[]'::jsonb)
                ) ORDER BY ps.starts_at, ps.id
            )
            FROM public.program_sessions ps WHERE ps.event_id = p_event_id
        ), '[]'::jsonb),
        'accepted', CASE WHEN p_manage IS TRUE THEN coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', s.id, 'title', s.title, 'format', coalesce(s.accepted_format, s.presentation_format),
                'session_id', pc.session_id
            ) ORDER BY s.number)
            FROM public.submissions s
            LEFT JOIN public.program_communications pc ON pc.submission_id = s.id
            WHERE s.event_id = p_event_id AND s.status = 'accepted'
              AND (pc.withdrawn_at IS NULL)
              AND (
                v_today <= coalesce(v_event.author_registration_deadline, v_event.start_date - 15)
                OR public.program_author_paid(
                    s.id, coalesce(v_event.author_registration_deadline, v_event.start_date - 15)
                )
              )
        ), '[]'::jsonb) END
    );
END;
$$;

CREATE FUNCTION public.save_program_session(
    p_event_id uuid, p_session_id uuid, p_session jsonb, p_reason text
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event public.events%ROWTYPE;
    v_previous public.program_sessions%ROWTYPE;
    v_session public.program_sessions%ROWTYPE;
    v_selected uuid[];
    v_previous_ids uuid[];
    v_guest_category uuid;
    v_guest_user uuid;
    v_guest_registration public.registrations%ROWTYPE;
    v_now date := (now() AT TIME ZONE 'Africa/Algiers')::date;
BEGIN
    SELECT * INTO v_event FROM public.events
    WHERE id = p_event_id AND organizer_id = auth.uid() AND status = 'published' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;
    IF nullif(trim(p_reason), '') IS NULL OR length(p_reason) > 500 THEN
        RAISE EXCEPTION 'Indiquez le motif de la modification (500 caractères maximum).';
    END IF;

    -- Serialize program writes so overlapping requests see each other's reservations.
    PERFORM pg_advisory_xact_lock(72613, 1);

    IF p_session_id IS NOT NULL THEN
        SELECT * INTO v_previous FROM public.program_sessions
        WHERE id = p_session_id AND event_id = p_event_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Session introuvable.';
        END IF;
    END IF;

    SELECT coalesce(array_agg(submission_id), ARRAY[]::uuid[])
    INTO v_previous_ids
    FROM public.program_communications
    WHERE session_id = p_session_id AND withdrawn_at IS NULL;

    IF p_session IS NOT NULL THEN
        v_session.id := coalesce(p_session_id, gen_random_uuid());
        v_session.event_id := p_event_id;
        v_session.title := nullif(trim(p_session->>'title'), '');
        v_session.kind := p_session->>'kind';
        v_session.starts_at := (p_session->>'starts_at')::timestamptz;
        v_session.ends_at := (p_session->>'ends_at')::timestamptz;
        v_session.room := nullif(trim(p_session->>'room'), '');
        v_session.video_url := nullif(trim(p_session->>'video_url'), '');
        v_session.chair := nullif(trim(p_session->>'chair'), '');
        v_session.guest_name := nullif(trim(p_session->>'guest_name'), '');
        v_session.guest_affiliation := nullif(trim(p_session->>'guest_affiliation'), '');
        v_session.guest_title := nullif(trim(p_session->>'guest_title'), '');
        v_session.guest_email := nullif(lower(trim(p_session->>'guest_email')), '');
        v_session.guest_remote := coalesce((p_session->>'guest_remote')::boolean, false);

        IF v_session.starts_at IS NULL OR v_session.ends_at IS NULL
            OR v_session.starts_at >= v_session.ends_at
            OR (v_session.starts_at AT TIME ZONE 'Africa/Algiers')::date < v_event.start_date
            OR v_session.ends_at > ((v_event.end_date + 1)::timestamp AT TIME ZONE 'Africa/Algiers')
        THEN
            RAISE EXCEPTION 'Les horaires doivent être compris dans les dates de la manifestation.';
        END IF;

        IF (v_event.format = 'in_person' AND v_session.room IS NULL)
            OR (v_event.format <> 'in_person' AND v_session.video_url IS NULL)
            OR (v_session.video_url IS NOT NULL AND v_session.video_url !~ '^https://[^[:space:]]+$')
            OR (v_event.format = 'online' AND v_session.room IS NOT NULL)
        THEN
            RAISE EXCEPTION 'La salle et le lien HTTPS doivent correspondre au format de la manifestation.';
        END IF;

        IF (v_session.kind = 'keynote' OR v_session.guest_name IS NOT NULL)
            AND (v_session.guest_name IS NULL OR v_session.guest_affiliation IS NULL OR v_session.guest_title IS NULL
              OR v_session.guest_email IS NULL OR v_session.guest_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$')
            OR (v_session.guest_remote AND (v_session.guest_name IS NULL OR v_session.video_url IS NULL))
            OR (v_session.guest_email IS NOT NULL AND v_session.guest_name IS NULL)
        THEN
            RAISE EXCEPTION 'Indiquez le nom, l’affiliation, le titre et l’adresse e-mail de l’invité.';
        END IF;

        IF EXISTS (
            SELECT 1 FROM public.program_sessions ps
            JOIN public.events e ON e.id = ps.event_id
            WHERE ps.id <> v_session.id AND e.status IN ('published', 'completed')
              AND lower(trim(e.location)) = lower(trim(v_event.location))
              AND lower(ps.room) = lower(v_session.room)
              AND ps.starts_at < v_session.ends_at AND ps.ends_at > v_session.starts_at
        ) THEN
            RAISE EXCEPTION 'Cette salle est déjà occupée sur ce créneau.';
        END IF;

        SELECT coalesce(array_agg(DISTINCT id::uuid), ARRAY[]::uuid[])
        INTO v_selected
        FROM jsonb_array_elements_text(coalesce(p_session->'submission_ids', '[]'::jsonb)) AS ids(id);

        IF cardinality(v_selected) <> (
            SELECT count(*) FROM public.submissions s
            WHERE s.id = ANY(v_selected) AND s.event_id = p_event_id AND s.status = 'accepted'
              AND v_session.kind IN ('oral', 'poster')
              AND coalesce(s.accepted_format, s.presentation_format, v_session.kind) = v_session.kind
              AND (
                v_now <= coalesce(v_event.author_registration_deadline, v_event.start_date - 15)
                OR public.program_author_paid(s.id, coalesce(v_event.author_registration_deadline, v_event.start_date - 15))
              )
              AND NOT EXISTS (
                  SELECT 1 FROM public.program_communications pc
                  WHERE pc.submission_id = s.id
                    AND (pc.session_id <> v_session.id OR pc.withdrawn_at IS NOT NULL)
              )
        ) THEN
            RAISE EXCEPTION 'Sélectionnez des communications acceptées, éligibles et libres du même format.';
        END IF;

        IF EXISTS (
            SELECT 1
            FROM public.submission_authors a
            JOIN public.submission_authors other ON lower(other.email) = lower(a.email)
            JOIN public.program_communications pc ON pc.submission_id = other.submission_id
            JOIN public.program_sessions ps ON ps.id = pc.session_id
            JOIN public.events e ON e.id = ps.event_id
            WHERE a.submission_id = ANY(v_selected)
              AND ps.id <> v_session.id
              AND e.status IN ('published', 'completed') AND pc.withdrawn_at IS NULL
              AND (
                v_now <= coalesce(e.author_registration_deadline, e.start_date - 15)
                OR public.program_author_paid(pc.submission_id, coalesce(e.author_registration_deadline, e.start_date - 15))
              )
              AND ps.starts_at < v_session.ends_at AND ps.ends_at > v_session.starts_at
        ) THEN
            RAISE EXCEPTION 'Un auteur intervient déjà dans une autre session sur ce créneau.';
        END IF;

        IF v_session.guest_email IS NOT NULL THEN
            IF v_session.guest_email IS DISTINCT FROM v_previous.guest_email
                AND NOT coalesce((p_session->>'guest_consent')::boolean, false)
            THEN
                RAISE EXCEPTION 'Le consentement du conférencier invité est requis.';
            END IF;

            INSERT INTO public.registration_categories (event_id, category, participation_mode, price)
            VALUES (p_event_id, 'invited', CASE WHEN v_session.guest_remote OR v_event.format = 'online'
                THEN 'online' ELSE 'in_person' END, 0)
            ON CONFLICT (event_id, category, participation_mode) DO NOTHING;

            SELECT c.id INTO v_guest_category FROM public.registration_categories c
            WHERE c.event_id = p_event_id AND c.category = 'invited'
                AND c.participation_mode = CASE WHEN v_session.guest_remote OR v_event.format = 'online'
                    THEN 'online' ELSE 'in_person' END;
            SELECT id INTO v_guest_user FROM public.profiles WHERE lower(email) = v_session.guest_email;

            SELECT * INTO v_guest_registration FROM public.registrations
            WHERE event_id = p_event_id AND lower(email) = v_session.guest_email;
            IF NOT FOUND THEN
                INSERT INTO public.registrations (
                    event_id, user_id, full_name, email, affiliation, category_id,
                    participation_mode, amount_due, consent_given, payment_status
                )
                SELECT p_event_id, v_guest_user, v_session.guest_name, v_session.guest_email,
                    v_session.guest_affiliation, c.id, c.participation_mode, 0, true, 'paid'
                FROM public.registration_categories c WHERE c.id = v_guest_category;

                IF v_guest_user IS NOT NULL THEN
                    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
                    VALUES (v_guest_user, p_event_id, 'Inscription confirmée',
                        'Votre inscription de conférencier invité est confirmée et gratuite.',
                        '/participation/participant.html');
                END IF;
            ELSIF NOT EXISTS (
                SELECT 1 FROM public.registration_categories c
                WHERE c.id = v_guest_registration.category_id AND c.category = 'invited'
            ) THEN
                RAISE EXCEPTION 'Cette personne a déjà une inscription dans une autre catégorie.';
            ELSIF v_guest_registration.attended IS NOT TRUE THEN
                UPDATE public.registrations r
                SET category_id = c.id, participation_mode = c.participation_mode,
                    user_id = coalesce(r.user_id, v_guest_user)
                FROM public.registration_categories c
                WHERE r.id = v_guest_registration.id AND c.id = v_guest_category;
            END IF;
        END IF;

        INSERT INTO public.program_sessions SELECT (v_session).*
        ON CONFLICT (id) DO UPDATE SET
            title = excluded.title, kind = excluded.kind, starts_at = excluded.starts_at,
            ends_at = excluded.ends_at, room = excluded.room, video_url = excluded.video_url,
            chair = excluded.chair, guest_name = excluded.guest_name,
            guest_affiliation = excluded.guest_affiliation, guest_title = excluded.guest_title,
            guest_email = excluded.guest_email,
            guest_remote = excluded.guest_remote;

        DELETE FROM public.program_communications
        WHERE session_id = v_session.id AND withdrawn_at IS NULL AND NOT (submission_id = ANY(v_selected));
        INSERT INTO public.program_communications (session_id, submission_id)
        SELECT v_session.id, id FROM unnest(v_selected) AS items(id)
        ON CONFLICT (submission_id) DO NOTHING;
    ELSE
        IF p_session_id IS NULL THEN
            RAISE EXCEPTION 'Session introuvable.';
        END IF;
        v_selected := ARRAY[]::uuid[];
        DELETE FROM public.program_sessions WHERE id = p_session_id;
    END IF;

    INSERT INTO public.audit_log (actor_id, action, entity, entity_id)
    VALUES (auth.uid(), 'program_updated: ' || trim(p_reason), 'program_sessions', coalesce(p_session_id, v_session.id));

    INSERT INTO public.notifications (user_id, event_id, title, message)
    SELECT DISTINCT recipients.user_id, p_event_id, 'Programme modifié',
        v_event.title || ' : ' || coalesce(v_session.title, v_previous.title) || '. ' || trim(p_reason)
    FROM (
        SELECT r.user_id FROM public.registrations r WHERE r.event_id = p_event_id
        UNION
        SELECT p.id FROM public.submission_authors a
        JOIN public.profiles p ON a.user_id = p.id OR lower(a.email) = lower(p.email)
        WHERE a.submission_id = ANY(v_selected || v_previous_ids)
    ) recipients WHERE recipients.user_id IS NOT NULL AND recipients.user_id <> auth.uid();

    RETURN coalesce(p_session_id, v_session.id);
END;
$$;

CREATE FUNCTION public.process_program_deadlines()
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_today date := (now() AT TIME ZONE 'Africa/Algiers')::date;
BEGIN
    PERFORM pg_advisory_xact_lock(72613, 1);

    WITH due AS (
        SELECT pc.submission_id, e.id AS event_id, e.organizer_id,
            coalesce(e.author_registration_deadline, e.start_date - 15) AS deadline
        FROM public.program_communications pc
        JOIN public.program_sessions ps ON ps.id = pc.session_id
        JOIN public.events e ON e.id = ps.event_id
        WHERE pc.reminder_sent_at IS NULL AND pc.withdrawn_at IS NULL
          AND e.status = 'published'
          AND v_today BETWEEN coalesce(e.author_registration_deadline, e.start_date - 15) - 7
                          AND coalesce(e.author_registration_deadline, e.start_date - 15)
          AND NOT public.program_author_paid(pc.submission_id, coalesce(e.author_registration_deadline, e.start_date - 15))
    ), reminded AS (
        UPDATE public.program_communications pc SET reminder_sent_at = now()
        FROM due WHERE pc.submission_id = due.submission_id
        RETURNING due.*
    )
    INSERT INTO public.notifications (user_id, event_id, title, message)
    SELECT DISTINCT recipient.user_id, r.event_id, 'Inscription obligatoire',
        'Au moins un auteur doit payer avant le ' || r.deadline ||
        ' pour maintenir la communication SUB-' || s.number || '.'
    FROM reminded r
    JOIN public.submissions s ON s.id = r.submission_id
    CROSS JOIN LATERAL (
        SELECT r.organizer_id AS user_id
        UNION SELECT s.submitted_by
        UNION
        SELECT p.id FROM public.submission_authors a
        JOIN public.profiles p ON a.user_id = p.id OR lower(a.email) = lower(p.email)
        WHERE a.submission_id = s.id
    ) recipient WHERE recipient.user_id IS NOT NULL;

    WITH due AS (
        SELECT pc.submission_id, e.id AS event_id, e.organizer_id
        FROM public.program_communications pc
        JOIN public.program_sessions ps ON ps.id = pc.session_id
        JOIN public.events e ON e.id = ps.event_id
        WHERE pc.withdrawn_at IS NULL AND e.status IN ('published', 'completed')
          AND v_today > coalesce(e.author_registration_deadline, e.start_date - 15)
          AND NOT public.program_author_paid(pc.submission_id, coalesce(e.author_registration_deadline, e.start_date - 15))
    ), withdrawn AS (
        UPDATE public.program_communications pc SET withdrawn_at = now()
        FROM due WHERE pc.submission_id = due.submission_id
        RETURNING due.*
    )
    INSERT INTO public.notifications (user_id, event_id, title, message)
    SELECT DISTINCT recipient.user_id, r.event_id, 'Communication retirée du programme',
        'Aucun auteur de la communication SUB-' || s.number || ' n’a payé avant la date limite.'
    FROM withdrawn r
    JOIN public.submissions s ON s.id = r.submission_id
    CROSS JOIN LATERAL (
        SELECT r.organizer_id AS user_id
        UNION SELECT s.submitted_by
        UNION
        SELECT p.id FROM public.submission_authors a
        JOIN public.profiles p ON a.user_id = p.id OR lower(a.email) = lower(p.email)
        WHERE a.submission_id = s.id
    ) recipient WHERE recipient.user_id IS NOT NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.program_author_paid(uuid, date) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_event_program(uuid, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_event_program(uuid, boolean) TO anon, authenticated;
REVOKE ALL ON FUNCTION public.save_program_session(uuid, uuid, jsonb, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_program_session(uuid, uuid, jsonb, text) TO authenticated;
REVOKE ALL ON FUNCTION public.process_program_deadlines() FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        PERFORM cron.schedule('r6-program-deadlines', '5 23 * * *',
            'SELECT public.process_program_deadlines()');
    END IF;
END;
$$;

-- Step 30: migration_r6_event_reporting.sql
CREATE TABLE public.academic_calendar_periods (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    label text NOT NULL,
    kind text NOT NULL CHECK (kind IN ('holiday', 'vacation', 'exam')),
    starts_on date NOT NULL,
    ends_on date NOT NULL CHECK (ends_on >= starts_on),
    UNIQUE (label, kind, starts_on, ends_on)
);

ALTER TABLE public.academic_calendar_periods ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.academic_calendar_periods FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.event_calendar_warnings(p_event_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event public.events%ROWTYPE;
    v_faculty uuid;
BEGIN
    SELECT * INTO v_event FROM public.get_my_events() WHERE id = p_event_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;

    SELECT faculty_id INTO v_faculty FROM public.organizing_entities
    WHERE id = v_event.organizing_entity_id;

    RETURN jsonb_build_object(
        'calendar', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'label', label, 'kind', kind, 'starts_on', starts_on, 'ends_on', ends_on
            ) ORDER BY starts_on, id)
            FROM public.academic_calendar_periods
            WHERE starts_on <= v_event.end_date AND ends_on >= v_event.start_date
        ), '[]'::jsonb),
        'overlaps', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'title', other.title, 'start_date', other.start_date, 'end_date', other.end_date
            ) ORDER BY other.start_date, other.id)
            FROM public.events other
            JOIN public.organizing_entities oe ON oe.id = other.organizing_entity_id
            WHERE v_event.scope IN ('national', 'international')
              AND oe.faculty_id = v_faculty AND other.id <> v_event.id
              AND other.scope IN ('national', 'international')
              AND other.status NOT IN ('draft', 'rejected')
              AND other.start_date <= v_event.end_date AND other.end_date >= v_event.start_date
        ), '[]'::jsonb)
    );
END;
$$;

CREATE FUNCTION public.get_event_reference()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT jsonb_build_object(
        'types', (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.label) FROM public.event_types t),
        'minimum_days', (SELECT jsonb_object_agg(scope, minimum_days) FROM public.event_scope_rules)
    );
$$;

CREATE FUNCTION public.get_event_dashboard()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    WITH viewer AS (
        SELECT id, global_role, faculty_id FROM public.profiles
        WHERE id = auth.uid()
          AND global_role IN ('organizer', 'department', 'lab_director', 'dean', 'rectorat')
    ), visible AS (
        SELECT e.id, e.title, e.type, e.status, e.scope, e.start_date, e.end_date, e.budget_forecast,
            oe.faculty_id, v.id = e.organizer_id AS is_owner
        FROM public.get_my_events() e
        CROSS JOIN viewer v
        LEFT JOIN public.organizing_entities oe ON oe.id = e.organizing_entity_id
    ), counts AS (
        SELECT v.*,
            (SELECT count(*) FROM public.registrations r WHERE r.event_id = v.id) AS registered,
            (SELECT count(*) FROM public.registrations r WHERE r.event_id = v.id AND r.payment_status = 'paid') AS paid,
            (SELECT count(*) FROM public.registrations r WHERE r.event_id = v.id AND r.attended) AS attended,
            (SELECT coalesce(sum(r.amount_due), 0) FROM public.registrations r WHERE r.event_id = v.id AND r.payment_status = 'paid') AS revenue
        FROM visible v
    ), faculty_counts AS (
        SELECT f.id, f.name, count(c.id) AS events,
            count(c.id) FILTER (WHERE c.scope = 'national') AS national,
            count(c.id) FILTER (WHERE c.scope = 'international') AS international,
            coalesce(sum(c.registered), 0) AS registered,
            coalesce(sum(c.budget_forecast), 0) AS budget_forecast
        FROM public.faculties f
        CROSS JOIN viewer v
        LEFT JOIN counts c ON c.faculty_id = f.id
        WHERE v.global_role = 'rectorat' OR (v.global_role = 'dean' AND f.id = v.faculty_id)
        GROUP BY f.id, f.name
    )
    SELECT jsonb_build_object(
        'role', v.global_role,
        'faculties', coalesce((SELECT jsonb_agg(to_jsonb(f) ORDER BY f.name) FROM faculty_counts f), '[]'::jsonb),
        'events', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', c.id, 'title', c.title, 'type', c.type, 'status', c.status,
                'scope', c.scope, 'start_date', c.start_date, 'end_date', c.end_date,
                'faculty_id', c.faculty_id, 'budget_forecast', c.budget_forecast, 'registered', c.registered,
                'organizer_metrics', CASE WHEN c.is_owner THEN jsonb_build_object(
                    'paid', c.paid, 'attended', c.attended, 'revenue', c.revenue,
                    'submissions', coalesce((
                        SELECT jsonb_object_agg(status, total)
                        FROM (
                            SELECT s.status, count(*) AS total FROM public.submissions s
                            WHERE s.event_id = c.id GROUP BY s.status
                        ) per_status
                    ), '{}'::jsonb),
                    'reviews', (
                        SELECT jsonb_build_object('assigned', count(*),
                            'completed', count(*) FILTER (WHERE ra.status = 'completed'))
                        FROM public.review_assignments ra
                        JOIN public.submissions s ON s.id = ra.submission_id
                        WHERE s.event_id = c.id AND ra.status NOT IN ('declined', 'conflict')
                    ),
                    'registration_categories', coalesce((
                        SELECT jsonb_object_agg(category, total)
                        FROM (
                            SELECT rc.category, count(*) AS total
                            FROM public.registrations r
                            JOIN public.registration_categories rc ON rc.id = r.category_id
                            WHERE r.event_id = c.id GROUP BY rc.category
                        ) per_category
                    ), '{}'::jsonb)
                ) END
            ) ORDER BY c.start_date DESC, c.title)
            FROM counts c
        ), '[]'::jsonb)
    )
    FROM viewer v;
$$;

REVOKE ALL ON FUNCTION public.event_calendar_warnings(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_event_reference() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_event_dashboard() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.event_calendar_warnings(uuid), public.get_event_reference(),
    public.get_event_dashboard() TO authenticated;

-- Step 31: migration_r6_notification_delivery.sql
ALTER TABLE public.notifications
    ADD COLUMN target_path text,
    ADD COLUMN email_enabled boolean NOT NULL DEFAULT true;

CREATE FUNCTION public.set_notification_target()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
    IF NEW.target_path IS NULL THEN
        NEW.target_path := CASE
            WHEN NEW.title IN ('Nouvelle manifestation', 'Validation requise')
                OR NEW.title LIKE 'Décision N%' THEN '/events/validation.html?id=' || NEW.event_id
            WHEN NEW.title IN ('Communication reçue', 'Décision scientifique', 'Inscription obligatoire',
                'Communication retirée du programme') THEN '/submissions/my-submissions.html'
            WHEN NEW.title = 'Invitation au comité scientifique' THEN '/evaluation/reviewer.html'
            WHEN NEW.title IN ('Inscription confirmée', 'Paiement échoué') THEN '/participation/participant.html'
            WHEN NEW.title = 'Programme modifié' THEN '/submissions/event-details.html?id=' || NEW.event_id
        END;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER set_notification_target BEFORE INSERT ON public.notifications
FOR EACH ROW EXECUTE FUNCTION public.set_notification_target();

CREATE TABLE public.notification_email_outbox (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    notification_id uuid UNIQUE REFERENCES public.notifications(id) ON DELETE CASCADE,
    invitation_id uuid UNIQUE REFERENCES public.event_members(id) ON DELETE CASCADE,
    email text NOT NULL,
    title text NOT NULL,
    message text NOT NULL,
    target_path text,
    attempts integer NOT NULL DEFAULT 0,
    available_at timestamptz NOT NULL DEFAULT now(),
    claimed_at timestamptz,
    sent_at timestamptz
);
ALTER TABLE public.notification_email_outbox ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notification_email_outbox FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.queue_notification_email()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    IF NEW.email_enabled THEN
        INSERT INTO public.notification_email_outbox (id, notification_id, email, title, message, target_path)
        SELECT NEW.id, NEW.id, p.email, NEW.title, NEW.message, NEW.target_path
        FROM public.profiles p WHERE p.id = NEW.user_id AND p.is_external;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER queue_notification_email
AFTER INSERT ON public.notifications
FOR EACH ROW EXECUTE FUNCTION public.queue_notification_email();

CREATE FUNCTION public.queue_external_committee_invitation()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.notification_email_outbox (invitation_id, email, title, message, target_path)
    SELECT NEW.id, NEW.member_email, 'Invitation au comité scientifique',
        'Vous êtes invité au comité scientifique de « ' || e.title || ' ». Créez votre compte avec cette adresse.',
        '/shared/signup.html?next=' || CASE NEW.role
            WHEN 'president' THEN '/evaluation/president.html' ELSE '/evaluation/reviewer.html' END
    FROM public.events e WHERE e.id = NEW.event_id;
    RETURN NEW;
END;
$$;
CREATE TRIGGER queue_external_committee_invitation AFTER INSERT ON public.event_members
FOR EACH ROW WHEN (
    NEW.is_external AND NEW.user_id IS NULL AND NEW.member_email IS NOT NULL
    AND NEW.role IN ('president', 'reviewer') AND NEW.invitation_status = 'pending'
) EXECUTE FUNCTION public.queue_external_committee_invitation();

CREATE FUNCTION public.attach_external_event_roles()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    WITH attached AS (
        UPDATE public.event_members SET user_id = NEW.id
        WHERE user_id IS NULL AND lower(member_email) = lower(NEW.email)
          AND invitation_status = 'pending'
        RETURNING event_id, role
    )
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path, email_enabled)
    SELECT NEW.id, event_id, 'Invitation au comité scientifique',
        'Votre invitation est disponible dans votre espace.',
        CASE role WHEN 'president' THEN '/evaluation/president.html' ELSE '/evaluation/reviewer.html' END,
        false
    FROM attached;

    UPDATE public.submission_authors SET user_id = NEW.id
    WHERE user_id IS NULL AND lower(email) = lower(NEW.email);

    UPDATE public.registrations r SET user_id = NEW.id
    FROM public.registration_categories c WHERE c.id = r.category_id AND c.category = 'invited'
      AND r.user_id IS NULL AND lower(r.email) = lower(NEW.email);
    RETURN NEW;
END;
$$;
CREATE TRIGGER attach_external_event_roles AFTER INSERT ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.attach_external_event_roles();

CREATE FUNCTION public.claim_notification_emails()
RETURNS TABLE (id uuid, email text, title text, message text, target_path text, lease timestamptz)
LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$
    WITH ready AS (
        SELECT q.id
        FROM public.notification_email_outbox q
        WHERE q.sent_at IS NULL AND q.attempts < 8 AND q.available_at <= now()
          AND (q.claimed_at IS NULL OR q.claimed_at < now() - interval '5 minutes')
        ORDER BY q.available_at, q.id
        LIMIT 10 FOR UPDATE SKIP LOCKED
    ), claimed AS (
        UPDATE public.notification_email_outbox q
        SET claimed_at = now(), attempts = q.attempts + 1
        FROM ready WHERE q.id = ready.id
        RETURNING q.*
    )
    SELECT c.id, c.email, c.title, c.message, c.target_path, c.claimed_at FROM claimed c;
$$;

CREATE FUNCTION public.finish_notification_email(p_id uuid, p_lease timestamptz, p_sent boolean)
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$
    UPDATE public.notification_email_outbox
    SET sent_at = CASE WHEN p_sent THEN now() ELSE NULL END,
        claimed_at = NULL,
        available_at = now() + make_interval(mins => least(60, (1 << attempts)))
    WHERE id = p_id AND claimed_at = p_lease AND sent_at IS NULL;
$$;

CREATE FUNCTION public.notify_review_assignment()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT NEW.reviewer_id, s.event_id, 'Communication à évaluer',
        'Une nouvelle communication vous a été attribuée.', '/evaluation/reviewer.html'
    FROM public.submissions s WHERE s.id = NEW.submission_id;
    RETURN NEW;
END;
$$;
CREATE TRIGGER notify_review_assignment AFTER INSERT ON public.review_assignments
FOR EACH ROW EXECUTE FUNCTION public.notify_review_assignment();

CREATE FUNCTION public.notify_organizer_submission()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT e.organizer_id, e.id, 'Communication reçue',
        'Nouvelle communication SUB-' || NEW.number || '.',
        '/events/reporting.html'
    FROM public.events e WHERE e.id = NEW.event_id AND e.organizer_id IS DISTINCT FROM NEW.submitted_by;
    RETURN NEW;
END;
$$;
CREATE TRIGGER notify_organizer_submission AFTER INSERT ON public.submissions
FOR EACH ROW EXECUTE FUNCTION public.notify_organizer_submission();

CREATE FUNCTION public.notify_attestation()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT r.user_id, r.event_id, 'Attestation disponible',
        'Votre attestation est disponible dans votre espace.', '/participation/participant.html'
    FROM public.registrations r WHERE r.id = NEW.registration_id AND r.user_id IS NOT NULL;
    RETURN NEW;
END;
$$;
CREATE TRIGGER notify_attestation AFTER INSERT ON public.generated_documents
FOR EACH ROW WHEN (NEW.type NOT IN ('receipt', 'badge')) EXECUTE FUNCTION public.notify_attestation();

CREATE FUNCTION public.process_review_deadlines()
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_today date := (now() AT TIME ZONE 'Africa/Algiers')::date;
    v_paper uuid;
BEGIN
    PERFORM pg_advisory_xact_lock(72613, 2);
    FOR v_paper IN
        SELECT s.id FROM public.submissions s JOIN public.events e ON e.id = s.event_id
        WHERE e.status = 'published' AND s.status IN ('submitted', 'under_review')
          AND e.call_deadline < v_today AND e.review_deadline >= v_today
          AND EXISTS (SELECT 1 FROM public.submission_authors a WHERE a.submission_id = s.id)
          AND NOT EXISTS (
              SELECT 1 FROM public.submission_authors a
              WHERE a.submission_id = s.id AND nullif(trim(a.affiliation), '') IS NULL
          )
        ORDER BY e.id, s.id
    LOOP
        PERFORM public.assign_reviewers_internal(v_paper, NULL);
    END LOOP;

    WITH reminders AS (
        UPDATE public.review_assignments ra SET last_reminded_at = now()
        WHERE ra.status IN ('pending', 'accepted')
          AND ra.due_date BETWEEN now() AND now() + interval '3 days'
          AND ra.last_reminded_at IS NULL
        RETURNING ra.reviewer_id, ra.submission_id
    )
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT r.reviewer_id, s.event_id, 'Évaluation à terminer', 'La date limite approche.',
        '/evaluation/reviewer.html'
    FROM reminders r JOIN public.submissions s ON s.id = r.submission_id;
END;
$$;

-- Initial assignment happens after the call closes. Declines release the slot immediately.
DROP TRIGGER trg_auto_assign_submission ON public.submissions;
CREATE FUNCTION public.replace_declined_reviewer()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    PERFORM public.assign_reviewers_internal(NEW.submission_id, NULL);
    RETURN NEW;
END;
$$;
CREATE TRIGGER replace_declined_reviewer AFTER UPDATE OF status ON public.review_assignments
FOR EACH ROW WHEN (OLD.status IN ('pending', 'accepted') AND NEW.status = 'declined')
EXECUTE FUNCTION public.replace_declined_reviewer();

CREATE OR REPLACE FUNCTION public.respond_review_assignment(p_assignment_id uuid, p_response text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event uuid;
BEGIN
    IF p_response IS NULL OR p_response NOT IN ('accepted', 'declined') THEN
        RAISE EXCEPTION 'Réponse invalide.';
    END IF;
    SELECT s.event_id INTO v_event FROM public.review_assignments ra
    JOIN public.submissions s ON s.id = ra.submission_id
    WHERE ra.id = p_assignment_id AND ra.reviewer_id = auth.uid();
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Attribution indisponible.';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtext(v_event::text));

    UPDATE public.review_assignments ra SET status = p_response
    WHERE ra.id = p_assignment_id AND ra.reviewer_id = auth.uid()
      AND (ra.status = 'pending' OR (ra.status = 'accepted' AND p_response = 'declined'))
      AND (ra.due_date IS NULL OR ra.due_date >= now())
      AND EXISTS (
          SELECT 1 FROM public.submissions s JOIN public.event_members m ON m.event_id = s.event_id
          WHERE s.id = ra.submission_id AND s.status = 'under_review'
            AND m.user_id = auth.uid() AND m.role = 'reviewer' AND m.invitation_status = 'accepted'
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Attribution indisponible.';
    END IF;
END;
$$;

CREATE FUNCTION public.remind_submission_reviewers(p_submission_id uuid)
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event uuid;
    v_count integer;
BEGIN
    SELECT s.event_id INTO v_event FROM public.submissions s
    JOIN public.event_members m ON m.event_id = s.event_id
    WHERE s.id = p_submission_id AND m.user_id = auth.uid()
      AND m.role = 'president' AND m.invitation_status = 'accepted';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;
    WITH notified AS (
        UPDATE public.review_assignments SET last_reminded_at = now()
        WHERE submission_id = p_submission_id AND status IN ('pending', 'accepted')
          AND (last_reminded_at IS NULL OR last_reminded_at < now() - interval '1 day')
        RETURNING reviewer_id
    )
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT reviewer_id, v_event, 'Évaluation à terminer',
        'Le président du comité scientifique vous invite à terminer l’évaluation.', '/evaluation/reviewer.html'
    FROM notified;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.remind_submission_reviewers(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.remind_submission_reviewers(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.claim_notification_emails(),
    public.finish_notification_email(uuid, timestamptz, boolean),
    public.process_review_deadlines(), public.notify_review_assignment(), public.notify_attestation(),
    public.notify_organizer_submission(), public.queue_notification_email(),
    public.replace_declined_reviewer(), public.queue_external_committee_invitation(),
    public.attach_external_event_roles()
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_notification_emails(),
    public.finish_notification_email(uuid, timestamptz, boolean) TO service_role;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        PERFORM cron.schedule('r6-review-deadlines', '10 23 * * *',
            'SELECT public.process_review_deadlines()');
    END IF;
END;
$$;

-- Step 32: migration_r6_organization.sql
CREATE TABLE public.event_organization_members (
    event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    role text NOT NULL CHECK (role IN ('president', 'treasurer', 'logistics', 'communication', 'volunteer')),
    PRIMARY KEY (event_id, user_id, role)
);
ALTER TABLE public.event_organization_members ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.event_organization_members FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.get_event_organization(p_event_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event public.events%ROWTYPE;
    v_owner boolean;
BEGIN
    SELECT * INTO v_event FROM public.events WHERE id = p_event_id;
    v_owner := v_event.organizer_id = auth.uid();
    IF auth.uid() IS NULL OR NOT FOUND OR (
        NOT v_owner AND NOT EXISTS (
            SELECT 1 FROM public.event_organization_members m
            WHERE m.event_id = p_event_id AND m.user_id = auth.uid()
        )
    ) THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;
    RETURN jsonb_build_object(
        'title', v_event.title, 'is_owner', v_owner,
        'members', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'user_id', m.user_id, 'name', p.full_name, 'email', CASE WHEN v_owner THEN p.email END, 'role', m.role
            ) ORDER BY m.role, p.full_name)
            FROM public.event_organization_members m JOIN public.profiles p ON p.id = m.user_id
            WHERE m.event_id = p_event_id AND (v_owner OR m.user_id = auth.uid())
        ), '[]'::jsonb)
    );
END;
$$;

CREATE FUNCTION public.set_event_organization_member(
    p_event_id uuid, p_email text, p_role text, p_active boolean
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_user uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.events e WHERE e.id = p_event_id AND e.organizer_id = auth.uid()
    ) THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;
    SELECT id INTO v_user FROM public.profiles WHERE lower(email) = lower(trim(p_email));
    IF v_user IS NULL THEN
        RAISE EXCEPTION 'Compte introuvable.';
    END IF;
    IF p_role NOT IN ('president', 'treasurer', 'logistics', 'communication', 'volunteer')
        OR p_role IS NULL OR p_active IS NULL THEN
        RAISE EXCEPTION 'Rôle invalide.';
    END IF;

    IF p_active THEN
        INSERT INTO public.event_organization_members (event_id, user_id, role)
        VALUES (p_event_id, v_user, p_role) ON CONFLICT DO NOTHING;
        IF FOUND THEN
            INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
            VALUES (v_user, p_event_id, 'Comité d’organisation', 'Un rôle vous a été attribué pour cette manifestation.',
                '/events/organization.html?eventId=' || p_event_id);
        END IF;
    ELSE
        DELETE FROM public.event_organization_members
        WHERE event_id = p_event_id AND user_id = v_user AND role = p_role;
    END IF;

    INSERT INTO public.audit_log (actor_id, action, entity, entity_id)
    VALUES (auth.uid(), CASE WHEN p_active THEN 'organization_role_added' ELSE 'organization_role_removed' END,
        'events', p_event_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.can_manage_attendance(p_event_id uuid, p_user_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.events e
        WHERE e.id = p_event_id AND (
            e.organizer_id = p_user_id
            OR EXISTS (
                SELECT 1 FROM public.event_attendance_staff s
                JOIN public.profiles p ON p.id = s.user_id
                WHERE s.event_id = e.id AND s.user_id = p_user_id AND p.global_role = 'ats'
            )
            OR EXISTS (
                SELECT 1 FROM public.event_organization_members m
                WHERE m.event_id = e.id AND m.user_id = p_user_id AND m.role IN ('logistics', 'volunteer')
            )
        )
    );
$$;

CREATE FUNCTION public.export_event_participants(p_event_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.events e WHERE e.id = p_event_id AND (
            e.organizer_id = auth.uid() OR EXISTS (
                SELECT 1 FROM public.event_organization_members m
                WHERE m.event_id = e.id AND m.user_id = auth.uid() AND m.role = 'treasurer'
            )
        )
    ) THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;
    RETURN (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
            'full_name', r.full_name, 'category', c.category, 'participation_mode', r.participation_mode,
            'payment_status', r.payment_status, 'attended', r.attended
        ) ORDER BY c.category, r.full_name, r.id), '[]'::jsonb)
        FROM public.registrations r
        JOIN public.registration_categories c ON c.id = r.category_id
        WHERE r.event_id = p_event_id
    );
END;
$$;

CREATE FUNCTION public.public_organization_members(p_event_id uuid)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('name', p.full_name, 'role', m.role,
        'affiliation', p.affiliation) ORDER BY m.role, p.full_name), '[]'::jsonb)
    FROM public.event_organization_members m
    JOIN public.events e ON e.id = m.event_id
    JOIN public.profiles p ON p.id = m.user_id
    WHERE e.id = p_event_id AND e.status = 'published' AND m.role <> 'volunteer';
$$;

REVOKE ALL ON FUNCTION public.get_event_organization(uuid),
    public.set_event_organization_member(uuid, text, text, boolean), public.public_organization_members(uuid),
    public.export_event_participants(uuid)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_event_organization(uuid), public.export_event_participants(uuid),
    public.set_event_organization_member(uuid, text, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.public_organization_members(uuid) TO anon, authenticated;

-- Step 33: migration_r6_session_attendance.sql
CREATE TABLE public.program_attendance (
    session_id uuid NOT NULL REFERENCES public.program_sessions(id) ON DELETE CASCADE,
    registration_id uuid NOT NULL REFERENCES public.registrations(id) ON DELETE CASCADE,
    checked_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (session_id, registration_id)
);
ALTER TABLE public.program_attendance ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.program_attendance FROM PUBLIC, anon, authenticated;

ALTER FUNCTION public.check_in_participant(uuid, uuid) RENAME TO check_in_event_registration;
REVOKE ALL ON FUNCTION public.check_in_event_registration(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.check_in_participant(
    p_event_id uuid, p_registration_code uuid, p_session_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_result jsonb;
    v_session_check_in timestamptz;
BEGIN
    v_result := public.check_in_event_registration(p_event_id, p_registration_code);
    IF p_session_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM public.program_sessions ps
            WHERE ps.id = p_session_id AND ps.event_id = p_event_id
                AND now() BETWEEN ps.starts_at - interval '15 minutes' AND ps.ends_at
        ) THEN
            RAISE EXCEPTION 'Le pointage de cette session n’est pas ouvert.';
        END IF;
        INSERT INTO public.program_attendance (session_id, registration_id)
        VALUES (p_session_id, (v_result->>'id')::uuid)
        ON CONFLICT (session_id, registration_id) DO NOTHING;
        SELECT checked_at INTO v_session_check_in FROM public.program_attendance
        WHERE session_id = p_session_id AND registration_id = (v_result->>'id')::uuid;
        RETURN v_result || jsonb_build_object(
            'session_checked_at', v_session_check_in, 'message', 'Présence à la session enregistrée.'
        );
    END IF;
    RETURN v_result;
END;
$$;

CREATE FUNCTION public.get_online_session_links(p_registration_id uuid)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', ps.id, 'title', ps.title, 'starts_at', ps.starts_at
    ) ORDER BY ps.starts_at), '[]'::jsonb)
    FROM public.registrations r
    JOIN public.events e ON e.id = r.event_id
    JOIN public.program_sessions ps ON ps.event_id = r.event_id
    WHERE r.id = p_registration_id AND r.user_id = auth.uid()
      AND r.payment_status = 'paid' AND r.participation_mode = 'online'
      AND r.online_connected_at IS NOT NULL AND e.status = 'published'
      AND (now() AT TIME ZONE 'Africa/Algiers')::date BETWEEN e.start_date AND e.end_date
      AND ps.video_url IS NOT NULL AND ps.ends_at > now();
$$;

CREATE FUNCTION public.join_online_session(p_registration_id uuid, p_session_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_url text;
BEGIN
    SELECT ps.video_url INTO v_url FROM public.program_sessions ps
    JOIN public.events e ON e.id = ps.event_id
    JOIN public.registrations r ON r.event_id = e.id
    WHERE ps.id = p_session_id AND r.id = p_registration_id AND r.user_id = auth.uid()
      AND r.payment_status = 'paid' AND r.participation_mode = 'online' AND r.online_connected_at IS NOT NULL
      AND e.status = 'published' AND now() BETWEEN ps.starts_at - interval '15 minutes' AND ps.ends_at;
    IF v_url IS NULL THEN
        RAISE EXCEPTION 'Le lien de cette session n’est pas disponible.';
    END IF;
    INSERT INTO public.program_attendance (session_id, registration_id)
    VALUES (p_session_id, p_registration_id) ON CONFLICT DO NOTHING;
    RETURN jsonb_build_object('url', v_url);
END;
$$;

CREATE FUNCTION public.export_program_attendance(p_event_id uuid, p_session_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.events e WHERE e.id = p_event_id AND e.organizer_id = auth.uid()
    ) THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;
    RETURN (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
            'full_name', r.full_name, 'category', c.category, 'participation_mode', r.participation_mode,
            'payment_status', r.payment_status, 'attended', true, 'checked_at', pa.checked_at
        ) ORDER BY r.full_name, r.id), '[]'::jsonb)
        FROM public.program_attendance pa
        JOIN public.program_sessions ps ON ps.id = pa.session_id
        JOIN public.registrations r ON r.id = pa.registration_id
        JOIN public.registration_categories c ON c.id = r.category_id
        WHERE ps.event_id = p_event_id AND ps.id = p_session_id
    );
END;
$$;

REVOKE ALL ON FUNCTION public.check_in_participant(uuid, uuid, uuid), public.get_online_session_links(uuid),
    public.join_online_session(uuid, uuid),
    public.export_program_attendance(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_in_participant(uuid, uuid, uuid), public.get_online_session_links(uuid),
    public.join_online_session(uuid, uuid),
    public.export_program_attendance(uuid, uuid) TO authenticated;

-- Step 34: migration_r6_role_certificates.sql
CREATE TABLE public.event_role_certificates (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
    type text NOT NULL CHECK (type IN ('communication_certificate', 'reviewer_certificate', 'committee_certificate', 'volunteer_certificate')),
    subject_id uuid NOT NULL,
    verification_code uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
    issued_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, event_id, type, subject_id)
);
ALTER TABLE public.event_role_certificates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.event_role_certificates FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.eligible_role_certificates_for(p_user_id uuid)
RETURNS TABLE(event_id uuid, event_title text, type text, subject_id uuid, subject_title text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    WITH ended AS (
        SELECT e.id, e.title FROM public.events e
        WHERE e.status IN ('published', 'completed')
          AND e.end_date < (now() AT TIME ZONE 'Africa/Algiers')::date
    )
    SELECT e.id, e.title, 'communication_certificate', s.id, s.title
    FROM ended e
    JOIN public.program_sessions ps ON ps.event_id = e.id AND ps.ends_at <= now()
    JOIN public.program_communications pc ON pc.session_id = ps.id AND pc.withdrawn_at IS NULL
    JOIN public.submissions s ON s.id = pc.submission_id AND s.status = 'accepted'
      AND (s.submitted_by = p_user_id OR EXISTS (
          SELECT 1 FROM public.submission_authors a WHERE a.submission_id = s.id AND a.user_id = p_user_id
      ))
    WHERE EXISTS (
        SELECT 1 FROM public.registrations r
        JOIN public.registration_categories c ON c.id = r.category_id
        JOIN public.program_attendance pa ON pa.registration_id = r.id AND pa.session_id = ps.id
        WHERE r.event_id = e.id AND r.user_id = p_user_id AND c.category = 'presenter'
          AND r.attended AND r.payment_status = 'paid'
    ) AND EXISTS (
        SELECT 1 FROM public.events original WHERE original.id = e.id
          AND public.program_author_paid(s.id, coalesce(original.author_registration_deadline, original.start_date - 15))
    )

    UNION ALL
    SELECT e.id, e.title, 'reviewer_certificate', e.id, e.title
    FROM ended e
    JOIN public.event_members m ON m.event_id = e.id AND m.user_id = p_user_id
        AND m.role = 'reviewer' AND m.invitation_status = 'accepted'
    WHERE EXISTS (
        SELECT 1 FROM public.review_assignments ra
        JOIN public.submissions s ON s.id = ra.submission_id
        WHERE s.event_id = e.id AND ra.reviewer_id = p_user_id AND ra.status = 'completed'
    ) AND NOT EXISTS (
        SELECT 1 FROM public.review_assignments ra
        JOIN public.submissions s ON s.id = ra.submission_id
        WHERE s.event_id = e.id AND ra.reviewer_id = p_user_id AND ra.status IN ('pending', 'accepted')
    )

    UNION
    SELECT e.id, e.title, CASE WHEN m.role = 'volunteer'
        THEN 'volunteer_certificate' ELSE 'committee_certificate' END, e.id, e.title
    FROM ended e JOIN public.event_organization_members m ON m.event_id = e.id AND m.user_id = p_user_id;
$$;

CREATE FUNCTION public.eligible_role_certificates()
RETURNS TABLE(event_id uuid, event_title text, type text, subject_id uuid, subject_title text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT * FROM public.eligible_role_certificates_for(auth.uid());
$$;

CREATE TABLE public.certificate_announcements (
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
    type text NOT NULL,
    subject_id uuid NOT NULL,
    PRIMARY KEY (user_id, event_id, type, subject_id)
);
ALTER TABLE public.certificate_announcements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.certificate_announcements FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.announce_certificate(p_user uuid, p_event uuid, p_type text, p_subject uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.certificate_announcements (user_id, event_id, type, subject_id)
    VALUES (p_user, p_event, p_type, p_subject) ON CONFLICT DO NOTHING;
    IF FOUND THEN
        INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
        VALUES (p_user, p_event, 'Attestation disponible', 'Votre attestation est disponible.',
            CASE WHEN p_type = 'attestation' THEN '/participation/participant.html'
                 ELSE '/shared/certificates.html' END);
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_attestation()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    PERFORM public.announce_certificate(r.user_id, r.event_id, NEW.type, r.id)
    FROM public.registrations r WHERE r.id = NEW.registration_id AND r.user_id IS NOT NULL;
    RETURN NEW;
END;
$$;

CREATE FUNCTION public.process_certificate_availability()
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    PERFORM public.announce_certificate(r.user_id, r.event_id, 'attestation', r.id)
    FROM public.registrations r JOIN public.events e ON e.id = r.event_id
    WHERE e.status IN ('published', 'completed') AND e.end_date < (now() AT TIME ZONE 'Africa/Algiers')::date
      AND r.attended AND r.payment_status = 'paid' AND r.user_id IS NOT NULL;

    PERFORM public.announce_certificate(people.user_id, c.event_id, c.type, c.subject_id)
    FROM (
        SELECT r.user_id FROM public.registrations r WHERE r.user_id IS NOT NULL AND r.attended
        UNION SELECT m.user_id FROM public.event_members m WHERE m.role = 'reviewer' AND m.user_id IS NOT NULL
        UNION SELECT m.user_id FROM public.event_organization_members m
    ) people
    CROSS JOIN LATERAL public.eligible_role_certificates_for(people.user_id) c;
END;
$$;

CREATE FUNCTION public.issue_role_certificate(p_type text, p_subject_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_eligible record;
    v_code uuid;
BEGIN
    SELECT * INTO v_eligible FROM public.eligible_role_certificates() e
    WHERE e.type = p_type AND e.subject_id = p_subject_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Attestation indisponible.' USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.event_role_certificates (user_id, event_id, type, subject_id)
    VALUES (auth.uid(), v_eligible.event_id, p_type, p_subject_id)
    ON CONFLICT (user_id, event_id, type, subject_id) DO NOTHING
    RETURNING verification_code INTO v_code;

    IF FOUND THEN
        PERFORM public.announce_certificate(auth.uid(), v_eligible.event_id, p_type, p_subject_id);
    ELSE
        SELECT verification_code INTO v_code FROM public.event_role_certificates
        WHERE user_id = auth.uid() AND event_id = v_eligible.event_id
          AND type = p_type AND subject_id = p_subject_id;
    END IF;

    RETURN (
        SELECT jsonb_build_object(
            'type', c.type, 'event_title', e.title, 'full_name', p.full_name,
            'subject_title', v_eligible.subject_title, 'start_date', e.start_date, 'end_date', e.end_date,
            'issued_at', c.issued_at, 'verification_code', c.verification_code
        )
        FROM public.event_role_certificates c
        JOIN public.profiles p ON p.id = c.user_id
        JOIN public.events e ON e.id = c.event_id
        WHERE c.verification_code = v_code
    );
END;
$$;

CREATE FUNCTION public.verify_role_certificate(p_code text)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT jsonb_build_object(
        'valid', true, 'type', c.type, 'event_title', e.title, 'full_name', p.full_name,
        'start_date', e.start_date, 'end_date', e.end_date,
        'issued_at', c.issued_at, 'verification_code', c.verification_code
    )
    FROM public.event_role_certificates c
    JOIN public.profiles p ON p.id = c.user_id
    JOIN public.events e ON e.id = c.event_id
    WHERE c.verification_code::text = p_code;
$$;

REVOKE ALL ON FUNCTION public.eligible_role_certificates(), public.issue_role_certificate(text, uuid),
    public.verify_role_certificate(text), public.eligible_role_certificates_for(uuid),
    public.announce_certificate(uuid, uuid, text, uuid), public.process_certificate_availability()
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.eligible_role_certificates(), public.issue_role_certificate(text, uuid)
    TO authenticated;
GRANT EXECUTE ON FUNCTION public.verify_role_certificate(text) TO anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        PERFORM cron.schedule('r6-certificate-availability', '15 23 * * *',
            'SELECT public.process_certificate_availability()');
    END IF;
END;
$$;

-- Step 35: migration_r6_rooms.sql
CREATE TABLE public.event_rooms (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    entity_id uuid NOT NULL REFERENCES public.organizing_entities(id) ON DELETE CASCADE,
    name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 200)
);
CREATE UNIQUE INDEX event_rooms_entity_name ON public.event_rooms (entity_id, lower(trim(name)));
ALTER TABLE public.event_rooms ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.event_rooms FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.list_event_rooms(p_event_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name) ORDER BY r.name), '[]'::jsonb)
    FROM public.event_rooms r
    WHERE r.entity_id = CASE WHEN p_event_id IS NULL THEN (
        SELECT p.entity_id FROM public.profiles p WHERE p.id = auth.uid()
    ) ELSE (
        SELECT e.organizing_entity_id FROM public.events e WHERE e.id = p_event_id AND e.organizer_id = auth.uid()
    ) END;
$$;

CREATE FUNCTION public.check_event_venue()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE
    v_room uuid;
BEGIN
    IF NEW.format = 'online' OR NEW.organizing_entity_id IS NULL
        OR NOT EXISTS (SELECT 1 FROM public.event_rooms WHERE entity_id = NEW.organizing_entity_id)
    THEN
        RETURN NEW;
    END IF;
    SELECT id INTO v_room FROM public.event_rooms
    WHERE entity_id = NEW.organizing_entity_id AND lower(trim(name)) = lower(trim(NEW.location));
    IF v_room IS NULL THEN
        RAISE EXCEPTION 'Sélectionnez une salle du référentiel de votre entité.';
    END IF;

    IF NEW.status NOT IN ('draft', 'rejected') THEN
        PERFORM pg_advisory_xact_lock(72613, hashtext(v_room::text));
        IF EXISTS (
            SELECT 1 FROM public.events e
            WHERE e.id <> NEW.id AND e.organizing_entity_id = NEW.organizing_entity_id
              AND lower(trim(e.location)) = lower(trim(NEW.location)) AND e.format <> 'online'
              AND e.status NOT IN ('draft', 'rejected')
              AND e.start_date <= NEW.end_date AND e.end_date >= NEW.start_date
        ) THEN
            RAISE EXCEPTION 'Le lieu est déjà réservé aux dates demandées.';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER check_event_venue BEFORE INSERT OR UPDATE OF
    status, format, organizing_entity_id, location, start_date, end_date ON public.events
FOR EACH ROW EXECUTE FUNCTION public.check_event_venue();

CREATE FUNCTION public.check_program_room()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE
    v_entity uuid;
BEGIN
    SELECT organizing_entity_id INTO v_entity FROM public.events WHERE id = NEW.event_id;
    IF NEW.room IS NULL OR v_entity IS NULL
        OR NOT EXISTS (SELECT 1 FROM public.event_rooms WHERE entity_id = v_entity)
    THEN
        RETURN NEW;
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.event_rooms WHERE entity_id = v_entity AND lower(trim(name)) = lower(trim(NEW.room))
    ) THEN
        RAISE EXCEPTION 'Sélectionnez une salle du référentiel de votre entité.';
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.program_sessions ps
        JOIN public.events e ON e.id = ps.event_id
        WHERE e.organizing_entity_id = v_entity AND e.status IN ('published', 'completed')
          AND ps.id <> NEW.id AND lower(trim(ps.room)) = lower(trim(NEW.room))
          AND ps.starts_at < NEW.ends_at AND ps.ends_at > NEW.starts_at
    ) THEN
        RAISE EXCEPTION 'Cette salle est déjà occupée sur ce créneau.';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER check_program_room BEFORE INSERT OR UPDATE ON public.program_sessions
FOR EACH ROW EXECUTE FUNCTION public.check_program_room();

REVOKE ALL ON FUNCTION public.list_event_rooms(uuid), public.check_event_venue(),
    public.check_program_room() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.list_event_rooms(uuid) TO authenticated;

-- Step 36: migration_r6_review_documents.sql
CREATE FUNCTION public.reviewer_document_path(p_assignment_id uuid, p_reviewer_id uuid DEFAULT NULL)
RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT s.file_path
    FROM public.review_assignments ra
    JOIN public.submissions s ON s.id = ra.submission_id
    JOIN public.event_members m ON m.event_id = s.event_id AND m.user_id = ra.reviewer_id
    WHERE ra.id = p_assignment_id
      AND p_reviewer_id IS NOT NULL AND ra.reviewer_id = p_reviewer_id
      AND ra.status IN ('accepted', 'completed')
      AND m.role = 'reviewer' AND m.invitation_status = 'accepted';
$$;
REVOKE ALL ON FUNCTION public.reviewer_document_path(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reviewer_document_path(uuid, uuid) TO service_role;

-- Step 37: migration_r6_payment_callback.sql
CREATE TABLE public.cib_payment_callbacks (
    registration_id uuid NOT NULL REFERENCES public.registrations(id) ON DELETE CASCADE,
    attempt_id uuid NOT NULL,
    success boolean NOT NULL,
    result jsonb NOT NULL,
    PRIMARY KEY (registration_id, attempt_id)
);
ALTER TABLE public.cib_payment_callbacks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cib_payment_callbacks FROM PUBLIC, anon, authenticated;

ALTER FUNCTION public.simulate_cib_payment(uuid, boolean) RENAME TO apply_simulated_cib_payment;
REVOKE ALL ON FUNCTION public.apply_simulated_cib_payment(uuid, boolean) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.simulate_cib_payment(
    p_registration_id uuid, p_success boolean, p_attempt_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_result jsonb;
    v_previous public.cib_payment_callbacks%ROWTYPE;
BEGIN
    IF p_attempt_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM public.registrations WHERE id = p_registration_id AND user_id = auth.uid()
        ) THEN
            RAISE EXCEPTION 'Inscription inaccessible.' USING ERRCODE = '42501';
        END IF;

        PERFORM pg_advisory_xact_lock(72614, hashtext(p_registration_id::text || ':' || p_attempt_id::text));
        SELECT * INTO v_previous FROM public.cib_payment_callbacks
        WHERE registration_id = p_registration_id AND attempt_id = p_attempt_id;
        IF FOUND THEN
            IF v_previous.success IS DISTINCT FROM p_success THEN
                RAISE EXCEPTION 'Ce numéro de tentative correspond déjà à un autre résultat.'
                    USING ERRCODE = '23505';
            END IF;
            RETURN v_previous.result;
        END IF;
    END IF;

    v_result := public.apply_simulated_cib_payment(p_registration_id, p_success);

    IF v_result->>'payment_status' = 'failed' THEN
        UPDATE public.registrations
        SET payment_status = 'pending', transaction_ref = NULL
        WHERE id = p_registration_id;
        v_result := v_result || jsonb_build_object('payment_status', 'pending', 'attempt_status', 'failed');
    END IF;

    IF p_attempt_id IS NOT NULL THEN
        INSERT INTO public.cib_payment_callbacks (registration_id, attempt_id, success, result)
        VALUES (p_registration_id, p_attempt_id, p_success, v_result);
    END IF;
    RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.simulate_cib_payment(uuid, boolean, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.simulate_cib_payment(uuid, boolean, uuid) TO authenticated;

-- Step 38: migration_r6_event_proposals.sql
ALTER TABLE public.events
    ADD COLUMN call_opens_on date,
    ADD COLUMN budget_items jsonb CHECK (budget_items IS NULL OR jsonb_typeof(budget_items) = 'array'),
    ADD CONSTRAINT event_call_opens_before_deadline CHECK (
        call_opens_on IS NULL OR (
            call_opens_on <= start_date AND (call_deadline IS NULL OR call_opens_on <= call_deadline)
        )
    );

ALTER FUNCTION public.save_event_draft(jsonb, uuid) RENAME TO save_event_draft_record;
REVOKE ALL ON FUNCTION public.save_event_draft_record(jsonb, uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.save_event_draft(p_data jsonb, p_event_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_id uuid;
    v_items jsonb := p_data->'budget_items';
    v_budget numeric;
BEGIN
    IF v_items IS NOT NULL AND v_items <> 'null'::jsonb THEN
        IF jsonb_typeof(v_items) <> 'array' THEN
            RAISE EXCEPTION 'Le budget doit être une liste de postes.';
        END IF;
        IF jsonb_array_length(v_items) > 50 THEN
            RAISE EXCEPTION 'Le budget doit contenir au maximum 50 postes.';
        END IF;
        IF EXISTS (
            SELECT 1 FROM jsonb_array_elements(v_items) item
            WHERE jsonb_typeof(item) <> 'object'
                OR jsonb_typeof(item->'label') IS DISTINCT FROM 'string'
                OR length(trim(item->>'label')) NOT BETWEEN 1 AND 150
                OR jsonb_typeof(item->'amount') IS DISTINCT FROM 'number'
        ) THEN
            RAISE EXCEPTION 'Chaque poste doit avoir un libellé et un montant.';
        END IF;
        IF EXISTS (
            SELECT 1 FROM jsonb_array_elements(v_items) item
            WHERE (item->>'amount')::numeric < 0 OR (item->>'amount')::numeric > 999999999
        ) THEN
            RAISE EXCEPTION 'Le montant d’un poste budgétaire est invalide.';
        END IF;
        IF jsonb_array_length(v_items) > 0 THEN
            SELECT sum((item->>'amount')::numeric) INTO v_budget FROM jsonb_array_elements(v_items) item;
            p_data := p_data || jsonb_build_object('budget_forecast', v_budget);
        END IF;
    END IF;

    v_id := public.save_event_draft_record(p_data, p_event_id);
    UPDATE public.events
    SET budget_items = CASE WHEN p_data ? 'budget_items' THEN nullif(v_items, 'null'::jsonb) ELSE budget_items END,
        call_opens_on = CASE WHEN p_data ? 'call_opens_on'
            THEN nullif(p_data->>'call_opens_on', '')::date ELSE call_opens_on END
    WHERE id = v_id;
    RETURN v_id;
END;
$$;

CREATE FUNCTION public.check_call_open_date()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public.events e WHERE e.id = NEW.event_id
          AND e.call_opens_on > (now() AT TIME ZONE 'Africa/Algiers')::date
    ) THEN
        RAISE EXCEPTION 'L’appel à communications n’est pas encore ouvert.';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER check_call_open_date BEFORE INSERT ON public.submissions
FOR EACH ROW EXECUTE FUNCTION public.check_call_open_date();

CREATE OR REPLACE VIEW public.public_events WITH (security_barrier = true) AS
SELECT e.id, e.type, e.title, e.entity, e.start_date, e.end_date, e.location, e.objectives,
    e.call_deadline, e.review_deadline, e.program, e.slug, e.format, e.scope,
    e.author_registration_deadline, f.name AS faculty, e.call_opens_on
FROM public.events e
LEFT JOIN public.organizing_entities oe ON oe.id = e.organizing_entity_id
LEFT JOIN public.faculties f ON f.id = oe.faculty_id
WHERE e.status = 'published';

CREATE FUNCTION public.set_event_minimum_days(p_scope text, p_days integer)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    IF public.current_user_role() IS DISTINCT FROM 'rectorat' THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;
    IF p_days IS NULL OR p_days NOT BETWEEN 0 AND 730 THEN
        RAISE EXCEPTION 'Le délai doit être compris entre 0 et 730 jours.';
    END IF;

    UPDATE public.event_scope_rules SET minimum_days = p_days WHERE scope = p_scope;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Portée invalide.';
    END IF;
    INSERT INTO public.audit_log (actor_id, action, entity)
    VALUES (auth.uid(), 'event_minimum_days: ' || p_scope || ' = ' || p_days, 'event_scope_rules');
END;
$$;

REVOKE ALL ON FUNCTION public.save_event_draft(jsonb, uuid), public.check_call_open_date(),
    public.set_event_minimum_days(text, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_event_draft(jsonb, uuid), public.set_event_minimum_days(text, integer)
    TO authenticated;

COMMIT;
