BEGIN;

CREATE OR REPLACE FUNCTION public.get_dean_event_committee(p_event_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    IF NOT public.can_validate_event(p_event_id, auth.uid(), 'N2')
        OR NOT EXISTS (
            SELECT 1 FROM public.events WHERE id = p_event_id AND status <> 'draft'
        ) THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;

    RETURN (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
            'member_name', coalesce(p.full_name, m.member_name),
            'affiliation', coalesce(m.affiliation, p.affiliation),
            'role', m.role,
            'is_external', m.is_external,
            'invitation_status', m.invitation_status
        ) ORDER BY m.created_at), '[]'::jsonb)
        FROM public.event_members m
        LEFT JOIN public.profiles p ON p.id = m.user_id
        WHERE m.event_id = p_event_id AND m.role IN ('president', 'reviewer')
    );
END;
$$;

REVOKE ALL ON FUNCTION public.get_dean_event_committee(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_dean_event_committee(uuid) TO authenticated;

COMMIT;
