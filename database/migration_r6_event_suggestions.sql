BEGIN;

ALTER TABLE public.event_rooms
    ADD COLUMN IF NOT EXISTS capacity integer CHECK (capacity > 0);

CREATE OR REPLACE FUNCTION public.suggest_event_slots(
    p_scope text, p_format text, p_capacity integer, p_duration integer,
    p_not_before date DEFAULT NULL, p_event_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_entity uuid;
    v_faculty uuid;
    v_delay integer;
    v_start date;
    v_limit date;
BEGIN
    SELECT oe.id, oe.faculty_id INTO v_entity, v_faculty
    FROM public.profiles p JOIN public.organizing_entities oe ON oe.id = p.entity_id
    WHERE p.id = auth.uid()
      AND p.global_role IN ('organizer', 'department', 'lab_director', 'dean', 'rectorat');

    IF NOT FOUND OR (p_event_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.events e
        WHERE e.id = p_event_id AND e.organizer_id = auth.uid()
          AND e.organizing_entity_id = v_entity AND e.status IN ('draft', 'rejected')
    )) THEN
        RAISE EXCEPTION 'Entité organisatrice ou dossier inaccessible.' USING ERRCODE = '42501';
    END IF;

    SELECT minimum_days INTO v_delay FROM public.event_scope_rules WHERE scope = p_scope;
    IF NOT FOUND OR p_format IS NULL OR p_format NOT IN ('in_person', 'hybrid', 'online')
       OR p_duration IS NULL OR p_duration NOT BETWEEN 1 AND 366
       OR (p_format <> 'online' AND (p_capacity IS NULL OR p_capacity < 1))
       OR (p_not_before IS NOT NULL AND NOT isfinite(p_not_before)) THEN
        RAISE EXCEPTION 'Indiquez la portée, le format, la durée et la capacité si une salle est nécessaire.';
    END IF;

    v_start := greatest((now() AT TIME ZONE 'Africa/Algiers')::date + v_delay, p_not_before);
    v_limit := v_start + 89;

    RETURN (
        WITH dates AS (
            SELECT v_start + offset_day AS starts_on,
                   v_start + offset_day + p_duration - 1 AS ends_on
            FROM generate_series(0, 89) AS days(offset_day)
        ), available_days AS (
            SELECT d.* FROM dates d
            WHERE NOT EXISTS (
                SELECT 1 FROM public.academic_calendar_periods c
                WHERE c.starts_on <= d.ends_on AND c.ends_on >= d.starts_on
            )
        ), available_slots AS (
            SELECT d.starts_on, d.ends_on, room.name AS room, room.capacity,
                conflicts.faculty_events, conflicts.campus_events
            FROM available_days d
            LEFT JOIN LATERAL (
                SELECT r.name, r.capacity
                FROM public.event_rooms r
                WHERE p_format <> 'online' AND r.entity_id = v_entity AND r.capacity >= p_capacity
                  AND NOT EXISTS (
                      SELECT 1 FROM public.events e
                      WHERE e.id IS DISTINCT FROM p_event_id AND e.organizing_entity_id = v_entity
                        AND e.status NOT IN ('draft', 'rejected') AND e.format <> 'online'
                        AND lower(trim(e.location)) = lower(trim(r.name))
                        AND e.start_date <= d.ends_on AND e.end_date >= d.starts_on
                  )
                  AND NOT EXISTS (
                      SELECT 1 FROM public.program_sessions s JOIN public.events e ON e.id = s.event_id
                      WHERE e.id IS DISTINCT FROM p_event_id AND e.organizing_entity_id = v_entity
                        AND e.status IN ('published', 'completed')
                        AND lower(trim(s.room)) = lower(trim(r.name))
                        AND s.starts_at < ((d.ends_on + 1)::timestamp AT TIME ZONE 'Africa/Algiers')
                        AND s.ends_at > (d.starts_on::timestamp AT TIME ZONE 'Africa/Algiers')
                  )
                ORDER BY r.capacity, r.name, r.id LIMIT 1
            ) room ON true
            CROSS JOIN LATERAL (
                SELECT count(*) FILTER (WHERE oe.faculty_id = v_faculty
                                             OR oe.id = v_entity) AS faculty_events,
                       count(*) FILTER (WHERE e.status = 'published') AS campus_events
                FROM public.events e
                LEFT JOIN public.organizing_entities oe ON oe.id = e.organizing_entity_id
                WHERE e.id IS DISTINCT FROM p_event_id AND e.status NOT IN ('draft', 'rejected')
                  AND e.start_date <= d.ends_on AND e.end_date >= d.starts_on
            ) conflicts
            WHERE p_format = 'online' OR room.name IS NOT NULL
        ), ranked AS (
            SELECT * FROM available_slots
            ORDER BY faculty_events, campus_events, starts_on LIMIT 5
        )
        SELECT jsonb_build_object(
            'from_date', v_start, 'through_date', v_limit,
            'has_calendar_periods', EXISTS (SELECT 1 FROM public.academic_calendar_periods),
            'eligible_rooms', CASE WHEN p_format <> 'online' THEN (
                SELECT count(*) FROM public.event_rooms
                WHERE entity_id = v_entity AND capacity >= p_capacity
            ) END,
            'suggestions', coalesce((SELECT jsonb_agg(to_jsonb(r)
                ORDER BY r.faculty_events, r.campus_events, r.starts_on) FROM ranked r), '[]'::jsonb)
        )
    );
END;
$$;

REVOKE ALL ON FUNCTION public.suggest_event_slots(text, text, integer, integer, date, uuid)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.suggest_event_slots(text, text, integer, integer, date, uuid)
    TO authenticated;

COMMIT;
