BEGIN;

CREATE OR REPLACE FUNCTION public.get_my_invitations()
RETURNS TABLE (
    id uuid,
    event_id uuid,
    event_title text,
    role text,
    invitation_status text,
    start_date date,
    end_date date
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT
        m.id,
        m.event_id,
        e.title,
        m.role,
        m.invitation_status,
        e.start_date,
        e.end_date
    FROM public.event_members m
    JOIN public.events e ON e.id = m.event_id
    WHERE m.user_id = auth.uid()
      AND m.role IN ('president', 'reviewer')
    ORDER BY m.created_at DESC;
$$;

CREATE OR REPLACE FUNCTION public.respond_to_invitation(
    p_member_id uuid,
    p_accept boolean
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_status text;
    v_event_id uuid;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentification requise.';
    END IF;

    IF p_accept IS NULL THEN
        RAISE EXCEPTION 'Décision invalide.';
    END IF;

    v_status := CASE
        WHEN p_accept THEN 'accepted'
        ELSE 'rejected'
    END;

    UPDATE public.event_members
    SET invitation_status = v_status
    WHERE id = p_member_id
      AND user_id = auth.uid()
      AND role IN ('president', 'reviewer')
      AND invitation_status = 'pending'
    RETURNING event_id INTO v_event_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Invitation introuvable ou déjà traitée.';
    END IF;

    INSERT INTO public.audit_log (
        actor_id,
        action,
        entity,
        entity_id
    )
    VALUES (
        auth.uid(),
        'invitation_' || v_status,
        'event_members',
        p_member_id
    );

    INSERT INTO public.notifications (
        user_id,
        event_id,
        title,
        message
    )
    SELECT
        organizer_id,
        id,
        'Réponse à une invitation',
        CASE
            WHEN p_accept
            THEN 'Un membre a accepté son invitation.'
            ELSE 'Un membre a refusé son invitation.'
        END
    FROM public.events
    WHERE id = v_event_id;

    RETURN v_status;
END;
$$;

REVOKE ALL ON FUNCTION
    public.get_my_invitations()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
    public.respond_to_invitation(uuid, boolean)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.get_my_invitations()
TO authenticated;

GRANT EXECUTE ON FUNCTION
    public.respond_to_invitation(uuid, boolean)
TO authenticated;

COMMIT;