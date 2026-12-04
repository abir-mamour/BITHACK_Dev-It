BEGIN;

CREATE OR REPLACE FUNCTION public.get_my_events()
RETURNS SETOF public.events
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT e.*
    FROM public.events e

    JOIN public.profiles p
        ON p.id = auth.uid()

    LEFT JOIN public.organizing_entities oe
        ON oe.id = e.organizing_entity_id

    WHERE
        -- Organizer: own events only.
        e.organizer_id = p.id

        -- N1: own department.
        OR (
            p.global_role = 'department'
            AND p.entity_id = oe.id
            AND oe.type = 'department'
            AND e.status <> 'draft'
        )

        -- N4: own laboratory.
        OR (
            p.global_role = 'lab_director'
            AND p.entity_id = oe.id
            AND oe.type = 'laboratory'
            AND e.status <> 'draft'
        )

        -- N2: own faculty.
        OR (
            p.global_role = 'dean'
            AND p.faculty_id = oe.faculty_id
            AND e.status <> 'draft'
        )

        -- N3: all submitted events.
        OR (
            p.global_role = 'rectorat'
            AND e.status <> 'draft'
        )

    ORDER BY e.created_at DESC;
$$;

REVOKE ALL ON FUNCTION public.get_my_events()
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.get_my_events()
TO authenticated;

COMMIT;