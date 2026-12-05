BEGIN;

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

COMMIT;
