BEGIN;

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

COMMIT;
