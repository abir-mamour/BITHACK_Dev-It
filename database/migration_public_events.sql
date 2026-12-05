BEGIN;

CREATE OR REPLACE FUNCTION public.get_public_event(
    p_event_id uuid
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT jsonb_build_object(
        'id', e.id,
        'title', e.title,
        'type', e.type,
        'entity', e.entity,
        'location', e.location,
        'objectives', e.objectives,
        'start_date', e.start_date,
        'end_date', e.end_date,
        'call_deadline', e.call_deadline,
        'review_deadline', e.review_deadline,
        'program', e.program,
        'slug', e.slug,

        'themes', COALESCE(
            (
                SELECT jsonb_agg(
                    jsonb_build_object(
                        'id', t.id,
                        'title', t.title
                    )
                    ORDER BY t.title
                )
                FROM public.themes t
                WHERE t.event_id = e.id
            ),
            '[]'::jsonb
        ),

        'committee', COALESCE(
            (
                SELECT jsonb_agg(
                    jsonb_build_object(
                        'name', COALESCE(
                            p.full_name,
                            m.member_name
                        ),
                        'role', m.role,
                        'affiliation', COALESCE(
                            m.affiliation,
                            p.affiliation
                        )
                    )
                    ORDER BY m.role, m.member_name
                )
                FROM public.event_members m
                LEFT JOIN public.profiles p
                    ON p.id = m.user_id
                WHERE m.event_id = e.id
                  AND m.invitation_status = 'accepted'
                  AND m.role IN ('president', 'reviewer')
            ),
            '[]'::jsonb
        )
    )
    FROM public.events e
    WHERE e.id = p_event_id
      AND e.status = 'published';
$$;

REVOKE ALL ON FUNCTION public.get_public_event(uuid)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.get_public_event(uuid)
TO anon, authenticated;

COMMIT;