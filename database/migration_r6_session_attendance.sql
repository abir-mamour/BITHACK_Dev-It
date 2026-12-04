BEGIN;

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

COMMIT;
