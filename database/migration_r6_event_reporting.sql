BEGIN;

CREATE TABLE public.academic_calendar_periods (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    label text NOT NULL,
    kind text NOT NULL CHECK (kind IN ('holiday', 'vacation', 'exam')),
    starts_on date NOT NULL,
    ends_on date NOT NULL CHECK (ends_on >= starts_on),
    UNIQUE (label, kind, starts_on, ends_on)
);

ALTER TABLE public.academic_calendar_periods ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.academic_calendar_periods FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.event_calendar_warnings(p_event_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event public.events%ROWTYPE;
    v_faculty uuid;
BEGIN
    SELECT * INTO v_event FROM public.get_my_events() WHERE id = p_event_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;

    SELECT faculty_id INTO v_faculty FROM public.organizing_entities
    WHERE id = v_event.organizing_entity_id;

    RETURN jsonb_build_object(
        'calendar', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'label', label, 'kind', kind, 'starts_on', starts_on, 'ends_on', ends_on
            ) ORDER BY starts_on, id)
            FROM public.academic_calendar_periods
            WHERE starts_on <= v_event.end_date AND ends_on >= v_event.start_date
        ), '[]'::jsonb),
        'overlaps', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'title', other.title, 'start_date', other.start_date, 'end_date', other.end_date
            ) ORDER BY other.start_date, other.id)
            FROM public.events other
            JOIN public.organizing_entities oe ON oe.id = other.organizing_entity_id
            WHERE v_event.scope IN ('national', 'international')
              AND oe.faculty_id = v_faculty AND other.id <> v_event.id
              AND other.scope IN ('national', 'international')
              AND other.status NOT IN ('draft', 'rejected')
              AND other.start_date <= v_event.end_date AND other.end_date >= v_event.start_date
        ), '[]'::jsonb)
    );
END;
$$;

CREATE FUNCTION public.get_event_reference()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT jsonb_build_object(
        'types', (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.label) FROM public.event_types t),
        'minimum_days', (SELECT jsonb_object_agg(scope, minimum_days) FROM public.event_scope_rules)
    );
$$;

CREATE FUNCTION public.get_event_dashboard()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    WITH viewer AS (
        SELECT id, global_role, faculty_id FROM public.profiles
        WHERE id = auth.uid()
          AND global_role IN ('organizer', 'department', 'lab_director', 'dean', 'rectorat')
    ), visible AS (
        SELECT e.id, e.title, e.type, e.status, e.scope, e.start_date, e.end_date, e.budget_forecast,
            oe.faculty_id, v.id = e.organizer_id AS is_owner
        FROM public.get_my_events() e
        CROSS JOIN viewer v
        LEFT JOIN public.organizing_entities oe ON oe.id = e.organizing_entity_id
    ), counts AS (
        SELECT v.*,
            (SELECT count(*) FROM public.registrations r WHERE r.event_id = v.id) AS registered,
            (SELECT count(*) FROM public.registrations r WHERE r.event_id = v.id AND r.payment_status = 'paid') AS paid,
            (SELECT count(*) FROM public.registrations r WHERE r.event_id = v.id AND r.attended) AS attended,
            (SELECT coalesce(sum(r.amount_due), 0) FROM public.registrations r WHERE r.event_id = v.id AND r.payment_status = 'paid') AS revenue
        FROM visible v
    ), faculty_counts AS (
        SELECT f.id, f.name, count(c.id) AS events,
            count(c.id) FILTER (WHERE c.scope = 'national') AS national,
            count(c.id) FILTER (WHERE c.scope = 'international') AS international,
            coalesce(sum(c.registered), 0) AS registered,
            coalesce(sum(c.budget_forecast), 0) AS budget_forecast
        FROM public.faculties f
        CROSS JOIN viewer v
        LEFT JOIN counts c ON c.faculty_id = f.id
        WHERE v.global_role = 'rectorat' OR (v.global_role = 'dean' AND f.id = v.faculty_id)
        GROUP BY f.id, f.name
    )
    SELECT jsonb_build_object(
        'role', v.global_role,
        'faculties', coalesce((SELECT jsonb_agg(to_jsonb(f) ORDER BY f.name) FROM faculty_counts f), '[]'::jsonb),
        'events', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', c.id, 'title', c.title, 'type', c.type, 'status', c.status,
                'scope', c.scope, 'start_date', c.start_date, 'end_date', c.end_date,
                'faculty_id', c.faculty_id, 'budget_forecast', c.budget_forecast, 'registered', c.registered,
                'organizer_metrics', CASE WHEN c.is_owner THEN jsonb_build_object(
                    'paid', c.paid, 'attended', c.attended, 'revenue', c.revenue,
                    'submissions', coalesce((
                        SELECT jsonb_object_agg(status, total)
                        FROM (
                            SELECT s.status, count(*) AS total FROM public.submissions s
                            WHERE s.event_id = c.id GROUP BY s.status
                        ) per_status
                    ), '{}'::jsonb),
                    'reviews', (
                        SELECT jsonb_build_object('assigned', count(*),
                            'completed', count(*) FILTER (WHERE ra.status = 'completed'))
                        FROM public.review_assignments ra
                        JOIN public.submissions s ON s.id = ra.submission_id
                        WHERE s.event_id = c.id AND ra.status NOT IN ('declined', 'conflict')
                    ),
                    'registration_categories', coalesce((
                        SELECT jsonb_object_agg(category, total)
                        FROM (
                            SELECT rc.category, count(*) AS total
                            FROM public.registrations r
                            JOIN public.registration_categories rc ON rc.id = r.category_id
                            WHERE r.event_id = c.id GROUP BY rc.category
                        ) per_category
                    ), '{}'::jsonb)
                ) END
            ) ORDER BY c.start_date DESC, c.title)
            FROM counts c
        ), '[]'::jsonb)
    )
    FROM viewer v;
$$;

REVOKE ALL ON FUNCTION public.event_calendar_warnings(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_event_reference() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_event_dashboard() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.event_calendar_warnings(uuid), public.get_event_reference(),
    public.get_event_dashboard() TO authenticated;

COMMIT;
