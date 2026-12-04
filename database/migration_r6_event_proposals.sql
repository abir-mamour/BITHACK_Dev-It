BEGIN;

ALTER TABLE public.events
    ADD COLUMN call_opens_on date,
    ADD COLUMN budget_items jsonb CHECK (budget_items IS NULL OR jsonb_typeof(budget_items) = 'array'),
    ADD CONSTRAINT event_call_opens_before_deadline CHECK (
        call_opens_on IS NULL OR (
            call_opens_on <= start_date AND (call_deadline IS NULL OR call_opens_on <= call_deadline)
        )
    );

ALTER FUNCTION public.save_event_draft(jsonb, uuid) RENAME TO save_event_draft_record;
REVOKE ALL ON FUNCTION public.save_event_draft_record(jsonb, uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.save_event_draft(p_data jsonb, p_event_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_id uuid;
    v_items jsonb := p_data->'budget_items';
    v_budget numeric;
BEGIN
    IF v_items IS NOT NULL AND v_items <> 'null'::jsonb THEN
        IF jsonb_typeof(v_items) <> 'array' THEN
            RAISE EXCEPTION 'Le budget doit être une liste de postes.';
        END IF;
        IF jsonb_array_length(v_items) > 50 THEN
            RAISE EXCEPTION 'Le budget doit contenir au maximum 50 postes.';
        END IF;
        IF EXISTS (
            SELECT 1 FROM jsonb_array_elements(v_items) item
            WHERE jsonb_typeof(item) <> 'object'
                OR jsonb_typeof(item->'label') IS DISTINCT FROM 'string'
                OR length(trim(item->>'label')) NOT BETWEEN 1 AND 150
                OR jsonb_typeof(item->'amount') IS DISTINCT FROM 'number'
        ) THEN
            RAISE EXCEPTION 'Chaque poste doit avoir un libellé et un montant.';
        END IF;
        IF EXISTS (
            SELECT 1 FROM jsonb_array_elements(v_items) item
            WHERE (item->>'amount')::numeric < 0 OR (item->>'amount')::numeric > 999999999
        ) THEN
            RAISE EXCEPTION 'Le montant d’un poste budgétaire est invalide.';
        END IF;
        IF jsonb_array_length(v_items) > 0 THEN
            SELECT sum((item->>'amount')::numeric) INTO v_budget FROM jsonb_array_elements(v_items) item;
            p_data := p_data || jsonb_build_object('budget_forecast', v_budget);
        END IF;
    END IF;

    v_id := public.save_event_draft_record(p_data, p_event_id);
    UPDATE public.events
    SET budget_items = CASE WHEN p_data ? 'budget_items' THEN nullif(v_items, 'null'::jsonb) ELSE budget_items END,
        call_opens_on = CASE WHEN p_data ? 'call_opens_on'
            THEN nullif(p_data->>'call_opens_on', '')::date ELSE call_opens_on END
    WHERE id = v_id;
    RETURN v_id;
END;
$$;

CREATE FUNCTION public.check_call_open_date()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public.events e WHERE e.id = NEW.event_id
          AND e.call_opens_on > (now() AT TIME ZONE 'Africa/Algiers')::date
    ) THEN
        RAISE EXCEPTION 'L’appel à communications n’est pas encore ouvert.';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER check_call_open_date BEFORE INSERT ON public.submissions
FOR EACH ROW EXECUTE FUNCTION public.check_call_open_date();

CREATE OR REPLACE VIEW public.public_events WITH (security_barrier = true) AS
SELECT e.id, e.type, e.title, e.entity, e.start_date, e.end_date, e.location, e.objectives,
    e.call_deadline, e.review_deadline, e.program, e.slug, e.format, e.scope,
    e.author_registration_deadline, f.name AS faculty, e.call_opens_on
FROM public.events e
LEFT JOIN public.organizing_entities oe ON oe.id = e.organizing_entity_id
LEFT JOIN public.faculties f ON f.id = oe.faculty_id
WHERE e.status = 'published';

CREATE FUNCTION public.set_event_minimum_days(p_scope text, p_days integer)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    IF public.current_user_role() IS DISTINCT FROM 'rectorat' THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;
    IF p_days IS NULL OR p_days NOT BETWEEN 0 AND 730 THEN
        RAISE EXCEPTION 'Le délai doit être compris entre 0 et 730 jours.';
    END IF;

    UPDATE public.event_scope_rules SET minimum_days = p_days WHERE scope = p_scope;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Portée invalide.';
    END IF;
    INSERT INTO public.audit_log (actor_id, action, entity)
    VALUES (auth.uid(), 'event_minimum_days: ' || p_scope || ' = ' || p_days, 'event_scope_rules');
END;
$$;

REVOKE ALL ON FUNCTION public.save_event_draft(jsonb, uuid), public.check_call_open_date(),
    public.set_event_minimum_days(text, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_event_draft(jsonb, uuid), public.set_event_minimum_days(text, integer)
    TO authenticated;

COMMIT;
