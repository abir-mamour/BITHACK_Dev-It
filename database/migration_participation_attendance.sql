BEGIN;

-- =====================================================
-- 1. AUTHORIZED ATTENDANCE STAFF
-- =====================================================

CREATE TABLE IF NOT EXISTS public.event_attendance_staff (

    event_id uuid NOT NULL
        REFERENCES public.events(id)
        ON DELETE CASCADE,

    user_id uuid NOT NULL
        REFERENCES public.profiles(id)
        ON DELETE CASCADE,

    assigned_by uuid
        REFERENCES public.profiles(id)
        ON DELETE SET NULL,

    created_at timestamptz NOT NULL DEFAULT now(),

    PRIMARY KEY (event_id, user_id)

);

ALTER TABLE public.event_attendance_staff
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
    public.event_attendance_staff
FROM PUBLIC, anon, authenticated;


-- =====================================================
-- 2. ATTENDANCE PERMISSION HELPER
-- =====================================================

CREATE OR REPLACE FUNCTION public.can_manage_attendance(
    p_event_id uuid,
    p_user_id uuid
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
        WHERE e.id = p_event_id
        AND (

            e.organizer_id = p_user_id

            OR EXISTS (

                SELECT 1
                FROM public.event_attendance_staff s
                JOIN public.profiles p
                    ON p.id = s.user_id

                WHERE s.event_id = e.id
                AND s.user_id = p_user_id
                AND p.global_role = 'ats'

            )

        )

    );

$$;

REVOKE ALL ON FUNCTION
    public.can_manage_attendance(uuid, uuid)
FROM PUBLIC, anon, authenticated;


-- =====================================================
-- 3. ASSIGN ATTENDANCE STAFF
-- =====================================================

CREATE OR REPLACE FUNCTION public.assign_attendance_staff(
    p_event_id uuid,
    p_email text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_staff_id uuid;
    v_staff_name text;

BEGIN

    IF auth.uid() IS NULL OR NOT EXISTS (

        SELECT 1
        FROM public.events
        WHERE id = p_event_id
        AND organizer_id = auth.uid()

    ) THEN

        RAISE EXCEPTION 'Accès non autorisé.'
        USING ERRCODE = '42501';

    END IF;


    SELECT id, full_name
    INTO v_staff_id, v_staff_name
    FROM public.profiles
    WHERE lower(email) = lower(btrim(p_email))
    AND global_role = 'ats';

    IF NOT FOUND THEN

        RAISE EXCEPTION 'Compte ATS introuvable.';

    END IF;


    INSERT INTO public.event_attendance_staff (
        event_id,
        user_id,
        assigned_by
    )
    VALUES (
        p_event_id,
        v_staff_id,
        auth.uid()
    )
    ON CONFLICT (event_id, user_id)
    DO NOTHING;


    INSERT INTO public.audit_log (
        actor_id,
        action,
        entity,
        entity_id
    )
    VALUES (
        auth.uid(),
        'attendance_staff_assigned',
        'event',
        p_event_id
    );


    RETURN jsonb_build_object(
        'user_id', v_staff_id,
        'full_name', v_staff_name,
        'message', 'Agent ATS autorisé.'
    );

END;
$$;


-- =====================================================
-- 4. GET EVENTS MANAGED BY ATTENDANCE STAFF
-- =====================================================

CREATE OR REPLACE FUNCTION public.my_attendance_events()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$

    SELECT COALESCE(

        jsonb_agg(

            jsonb_build_object(
                'id', e.id,
                'title', e.title,
                'start_date', e.start_date,
                'end_date', e.end_date,
                'location', e.location,
                'format', e.format,
                'status', e.status
            )

            ORDER BY e.start_date DESC

        ),

        '[]'::jsonb

    )

    FROM public.events e

    WHERE auth.uid() IS NOT NULL

    AND e.status IN ('published', 'completed')

    AND public.can_manage_attendance(
        e.id,
        auth.uid()
    );

$$;


-- =====================================================
-- 5. GET EVENT PARTICIPANTS
-- =====================================================

CREATE OR REPLACE FUNCTION public.get_attendance_participants(
    p_event_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN

    IF auth.uid() IS NULL OR NOT
        public.can_manage_attendance(
            p_event_id,
            auth.uid()
        )
    THEN

        RAISE EXCEPTION 'Accès non autorisé.'
        USING ERRCODE = '42501';

    END IF;


    RETURN (

        SELECT COALESCE(

            jsonb_agg(

                jsonb_build_object(
                    'id', r.id,
                    'full_name', r.full_name,
                    'affiliation', r.affiliation,
                    'category', c.category,
                    'participation_mode',
                        r.participation_mode,
                    'attended', r.attended,
                    'attended_at', r.attended_at,
                    'online_connected_at',
                        r.online_connected_at
                )

                ORDER BY r.full_name

            ),

            '[]'::jsonb

        )

        FROM public.registrations r

        JOIN public.registration_categories c
            ON c.id = r.category_id

        WHERE r.event_id = p_event_id
        AND r.payment_status = 'paid'

    );

END;
$$;


-- =====================================================
-- 6. GET PERSONAL QR BADGE CODE
-- =====================================================

CREATE OR REPLACE FUNCTION public.get_registration_badge(
    p_registration_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_result jsonb;

BEGIN

    IF auth.uid() IS NULL THEN

        RAISE EXCEPTION 'Authentification requise.'
        USING ERRCODE = '42501';

    END IF;


    SELECT jsonb_build_object(
        'registration_id', r.id,
        'registration_code', r.registration_code,
        'full_name', r.full_name,
        'affiliation', r.affiliation,
        'event_title', e.title,
        'event_id', e.id,
        'category', c.category,
        'participation_mode', r.participation_mode,
        'start_date', e.start_date,
        'end_date', e.end_date,
        'location', e.location
    )

    INTO v_result

    FROM public.registrations r

    JOIN public.events e
        ON e.id = r.event_id

    JOIN public.registration_categories c
        ON c.id = r.category_id

    WHERE r.id = p_registration_id
    AND r.user_id = auth.uid()
    AND r.payment_status = 'paid';


    IF v_result IS NULL THEN

        RAISE EXCEPTION 'Badge indisponible.'
        USING ERRCODE = '42501';

    END IF;


    RETURN v_result;

END;
$$;


-- =====================================================
-- 7. IN-PERSON QR CHECK-IN
-- =====================================================

CREATE OR REPLACE FUNCTION public.check_in_participant(
    p_event_id uuid,
    p_registration_code uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_registration public.registrations%ROWTYPE;
    v_event public.events%ROWTYPE;

    v_today date :=
        (now() AT TIME ZONE 'Africa/Algiers')::date;

BEGIN

    IF auth.uid() IS NULL OR NOT
        public.can_manage_attendance(
            p_event_id,
            auth.uid()
        )
    THEN

        RAISE EXCEPTION 'Accès non autorisé.'
        USING ERRCODE = '42501';

    END IF;


    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = p_event_id
    FOR UPDATE;


    IF NOT FOUND
       OR v_event.status <> 'published'
       OR v_event.start_date IS NULL
       OR v_event.end_date IS NULL
       OR v_today < v_event.start_date
       OR v_today > v_event.end_date THEN

        RAISE EXCEPTION
            'Le contrôle de présence est indisponible.';

    END IF;


    SELECT *
    INTO v_registration
    FROM public.registrations
    WHERE event_id = p_event_id
    AND registration_code = p_registration_code
    FOR UPDATE;


    IF NOT FOUND THEN

        RAISE EXCEPTION 'Badge invalide.';

    END IF;


    IF v_registration.payment_status <> 'paid' THEN

        RAISE EXCEPTION 'Inscription non confirmée.';

    END IF;


    IF v_registration.participation_mode <> 'in_person' THEN

        RAISE EXCEPTION
            'Ce participant est inscrit à distance.';

    END IF;


    -- Prevent duplicate check-ins.

    IF v_registration.attended IS TRUE THEN

        RETURN jsonb_build_object(
            'id', v_registration.id,
            'full_name', v_registration.full_name,
            'attended', true,
            'already_checked_in', true,
            'attended_at', v_registration.attended_at,
            'message', 'Présence déjà enregistrée.'
        );

    END IF;


    UPDATE public.registrations
    SET
        attended = true,
        attended_at = now(),
        updated_at = now()
    WHERE id = v_registration.id

    RETURNING *
    INTO v_registration;


    INSERT INTO public.audit_log (
        actor_id,
        action,
        entity,
        entity_id
    )
    VALUES (
        auth.uid(),
        'participant_checked_in',
        'registration',
        v_registration.id
    );


    RETURN jsonb_build_object(
        'id', v_registration.id,
        'full_name', v_registration.full_name,
        'attended', true,
        'already_checked_in', false,
        'attended_at', v_registration.attended_at,
        'message', 'Présence enregistrée.'
    );

END;
$$;


-- =====================================================
-- 8. ONLINE PARTICIPATION
-- =====================================================

CREATE OR REPLACE FUNCTION public.record_online_connection(
    p_registration_code uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_registration public.registrations%ROWTYPE;
    v_event public.events%ROWTYPE;
    v_event_id uuid;

    v_today date :=
        (now() AT TIME ZONE 'Africa/Algiers')::date;

BEGIN

    IF auth.uid() IS NULL THEN

        RAISE EXCEPTION 'Authentification requise.'
        USING ERRCODE = '42501';

    END IF;


    SELECT event_id
    INTO v_event_id
    FROM public.registrations
    WHERE registration_code = p_registration_code
    AND user_id = auth.uid();


    IF NOT FOUND THEN

        RAISE EXCEPTION 'Lien personnel invalide.'
        USING ERRCODE = '42501';

    END IF;


    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = v_event_id
    FOR UPDATE;


    IF NOT FOUND
       OR v_event.status <> 'published'
       OR v_event.start_date IS NULL
       OR v_event.end_date IS NULL
       OR v_today < v_event.start_date
       OR v_today > v_event.end_date THEN

        RAISE EXCEPTION
            'La participation en ligne est indisponible.';

    END IF;


    SELECT *
    INTO v_registration
    FROM public.registrations
    WHERE registration_code = p_registration_code
    AND user_id = auth.uid()
    FOR UPDATE;


    IF NOT FOUND THEN

        RAISE EXCEPTION 'Inscription inaccessible.'
        USING ERRCODE = '42501';

    END IF;


    IF v_registration.payment_status <> 'paid' THEN

        RAISE EXCEPTION 'Inscription non confirmée.';

    END IF;


    IF v_registration.participation_mode <> 'online' THEN

        RAISE EXCEPTION
            'Inscription en ligne requise.';

    END IF;


    IF v_registration.online_connected_at IS NOT NULL THEN

        RETURN jsonb_build_object(
            'event_id', v_event.id,
            'event_title', v_event.title,
            'attended', true,
            'connected_at',
                v_registration.online_connected_at,
            'message', 'Connexion déjà enregistrée.'
        );

    END IF;


    UPDATE public.registrations
    SET
        attended = true,
        attended_at = now(),
        online_connected_at = now(),
        updated_at = now()
    WHERE id = v_registration.id

    RETURNING *
    INTO v_registration;


    INSERT INTO public.audit_log (
        actor_id,
        action,
        entity,
        entity_id
    )
    VALUES (
        auth.uid(),
        'online_connection_recorded',
        'registration',
        v_registration.id
    );


    RETURN jsonb_build_object(
        'event_id', v_event.id,
        'event_title', v_event.title,
        'attended', true,
        'connected_at',
            v_registration.online_connected_at,
        'message', 'Connexion enregistrée.'
    );

END;
$$;


-- =====================================================
-- 9. FUNCTION PERMISSIONS
-- =====================================================

REVOKE ALL ON FUNCTION
    public.assign_attendance_staff(uuid, text),
    public.my_attendance_events(),
    public.get_attendance_participants(uuid),
    public.get_registration_badge(uuid),
    public.check_in_participant(uuid, uuid),
    public.record_online_connection(uuid)
FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION
    public.assign_attendance_staff(uuid, text),
    public.my_attendance_events(),
    public.get_attendance_participants(uuid),
    public.get_registration_badge(uuid),
    public.check_in_participant(uuid, uuid),
    public.record_online_connection(uuid)
TO authenticated;


COMMIT;