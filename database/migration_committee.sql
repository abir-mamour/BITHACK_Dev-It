BEGIN;

-- Only the event owner can manage its scientific committee.
CREATE OR REPLACE FUNCTION public.can_manage_committee(
    p_event_id uuid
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
        JOIN public.profiles p ON p.id = auth.uid()
        WHERE e.id = p_event_id
          AND e.organizer_id = auth.uid()
          AND p.global_role IN ('organizer', 'lab_director')
    );
$$;

-- Retrieve committee members.
CREATE OR REPLACE FUNCTION public.get_event_committee(
    p_event_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF NOT public.can_manage_committee(p_event_id) THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    RETURN (
        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'id', m.id,
                    'member_name', COALESCE(
                        p.full_name, m.member_name
                    ),
                    'member_email', COALESCE(
                        p.email, m.member_email
                    ),
                    'affiliation', COALESCE(
                        m.affiliation, p.affiliation
                    ),
                    'role', m.role,
                    'is_external', m.is_external,
                    'invitation_status', m.invitation_status
                )
                ORDER BY m.created_at
            ),
            '[]'::jsonb
        )
        FROM public.event_members m
        LEFT JOIN public.profiles p ON p.id = m.user_id
        WHERE m.event_id = p_event_id
          AND m.role IN ('president', 'reviewer')
    );
END;
$$;

-- Add a committee member.
CREATE OR REPLACE FUNCTION public.add_committee_member(
    p_event_id uuid,
    p_name text,
    p_email text,
    p_affiliation text,
    p_role text,
    p_external boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_member_id uuid;
    v_user_id uuid;
    v_email text;
BEGIN
    IF NOT public.can_manage_committee(p_event_id) THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    PERFORM 1
    FROM public.events
    WHERE id = p_event_id
    FOR UPDATE;

    v_email := lower(trim(p_email));

    IF COALESCE(trim(p_name), '') = ''
       OR COALESCE(trim(p_affiliation), '') = ''
       OR COALESCE(v_email, '') = ''
       OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    THEN
        RAISE EXCEPTION 'Informations du membre invalides.';
    END IF;

    IF p_role IS NULL
       OR p_role NOT IN ('president', 'reviewer')
    THEN
        RAISE EXCEPTION 'Rôle invalide.';
    END IF;

    SELECT id INTO v_user_id
    FROM public.profiles
    WHERE lower(email) = v_email;

    IF NOT COALESCE(p_external, false)
       AND v_user_id IS NULL
    THEN
        RAISE EXCEPTION
            'Le membre interne doit posséder un compte.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.event_members
        WHERE event_id = p_event_id
          AND role IN ('president', 'reviewer')
          AND (
              lower(member_email) = v_email
              OR user_id = v_user_id
          )
    ) THEN
        RAISE EXCEPTION
            'Ce membre appartient déjà au comité.';
    END IF;

    IF p_role = 'president' AND EXISTS (
        SELECT 1
        FROM public.event_members
        WHERE event_id = p_event_id
          AND role = 'president'
          AND invitation_status IS DISTINCT FROM 'rejected'
    ) THEN
        RAISE EXCEPTION
            'Un président est déjà désigné.';
    END IF;

    INSERT INTO public.event_members (
        event_id,
        user_id,
        member_name,
        member_email,
        affiliation,
        role,
        is_external,
        invitation_status
    )
    VALUES (
        p_event_id,
        v_user_id,
        trim(p_name),
        v_email,
        trim(p_affiliation),
        p_role,
        COALESCE(p_external, false),
        'pending'
    )
    RETURNING id INTO v_member_id;

    IF v_user_id IS NOT NULL THEN
        INSERT INTO public.notifications (
            user_id,
            event_id,
            title,
            message
        )
        VALUES (
            v_user_id,
            p_event_id,
            'Invitation au comité scientifique',
            'Vous êtes invité à rejoindre le comité scientifique.'
        );
    END IF;

    INSERT INTO public.audit_log (
        actor_id, action, entity, entity_id
    )
    VALUES (
        auth.uid(),
        'committee_member_added',
        'event_members',
        v_member_id
    );

    RETURN v_member_id;
END;
$$;

-- Remove a member who has no evaluation assignments.
CREATE OR REPLACE FUNCTION public.remove_committee_member(
    p_event_id uuid,
    p_member_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_member public.event_members%ROWTYPE;
BEGIN
    IF NOT public.can_manage_committee(p_event_id) THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    PERFORM 1
    FROM public.events
    WHERE id = p_event_id
    FOR UPDATE;

    SELECT * INTO v_member
    FROM public.event_members
    WHERE id = p_member_id
      AND event_id = p_event_id
      AND role IN ('president', 'reviewer')
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Membre introuvable.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.review_assignments r
        JOIN public.submissions s
          ON s.id = r.submission_id
        WHERE s.event_id = p_event_id
          AND r.reviewer_id = v_member.user_id
    ) OR EXISTS (
        SELECT 1
        FROM public.submissions s
        WHERE s.event_id = p_event_id
          AND s.decided_by = v_member.user_id
    ) THEN
        RAISE EXCEPTION
            'Ce membre possède des évaluations ou décisions associées.';
    END IF;

    DELETE FROM public.event_members
    WHERE id = p_member_id;

    INSERT INTO public.audit_log (
        actor_id, action, entity, entity_id
    )
    VALUES (
        auth.uid(),
        'committee_member_removed',
        'event_members',
        p_member_id
    );
END;
$$;

-- Prevent direct modifications that bypass the RPC functions.
REVOKE INSERT, UPDATE, DELETE
ON public.event_members
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.can_manage_committee(uuid)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.get_event_committee(uuid)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.add_committee_member(uuid, text, text, text, text, boolean)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.remove_committee_member(uuid, uuid)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.get_event_committee(uuid)
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.add_committee_member(uuid, text, text, text, text, boolean)
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.remove_committee_member(uuid, uuid)
TO authenticated;

COMMIT;