BEGIN;

CREATE TABLE public.event_rooms (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    entity_id uuid NOT NULL REFERENCES public.organizing_entities(id) ON DELETE CASCADE,
    name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 200)
);
CREATE UNIQUE INDEX event_rooms_entity_name ON public.event_rooms (entity_id, lower(trim(name)));
ALTER TABLE public.event_rooms ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.event_rooms FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.list_event_rooms(p_event_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name) ORDER BY r.name), '[]'::jsonb)
    FROM public.event_rooms r
    WHERE r.entity_id = CASE WHEN p_event_id IS NULL THEN (
        SELECT p.entity_id FROM public.profiles p WHERE p.id = auth.uid()
    ) ELSE (
        SELECT e.organizing_entity_id FROM public.events e WHERE e.id = p_event_id AND e.organizer_id = auth.uid()
    ) END;
$$;

CREATE FUNCTION public.check_event_venue()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE
    v_room uuid;
BEGIN
    IF NEW.format = 'online' OR NEW.organizing_entity_id IS NULL
        OR NOT EXISTS (SELECT 1 FROM public.event_rooms WHERE entity_id = NEW.organizing_entity_id)
    THEN
        RETURN NEW;
    END IF;
    SELECT id INTO v_room FROM public.event_rooms
    WHERE entity_id = NEW.organizing_entity_id AND lower(trim(name)) = lower(trim(NEW.location));
    IF v_room IS NULL THEN
        RAISE EXCEPTION 'Sélectionnez une salle du référentiel de votre entité.';
    END IF;

    IF NEW.status NOT IN ('draft', 'rejected') THEN
        PERFORM pg_advisory_xact_lock(72613, hashtext(v_room::text));
        IF EXISTS (
            SELECT 1 FROM public.events e
            WHERE e.id <> NEW.id AND e.organizing_entity_id = NEW.organizing_entity_id
              AND lower(trim(e.location)) = lower(trim(NEW.location)) AND e.format <> 'online'
              AND e.status NOT IN ('draft', 'rejected')
              AND e.start_date <= NEW.end_date AND e.end_date >= NEW.start_date
        ) THEN
            RAISE EXCEPTION 'Le lieu est déjà réservé aux dates demandées.';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER check_event_venue BEFORE INSERT OR UPDATE OF
    status, format, organizing_entity_id, location, start_date, end_date ON public.events
FOR EACH ROW EXECUTE FUNCTION public.check_event_venue();

CREATE FUNCTION public.check_program_room()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE
    v_entity uuid;
BEGIN
    SELECT organizing_entity_id INTO v_entity FROM public.events WHERE id = NEW.event_id;
    IF NEW.room IS NULL OR v_entity IS NULL
        OR NOT EXISTS (SELECT 1 FROM public.event_rooms WHERE entity_id = v_entity)
    THEN
        RETURN NEW;
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.event_rooms WHERE entity_id = v_entity AND lower(trim(name)) = lower(trim(NEW.room))
    ) THEN
        RAISE EXCEPTION 'Sélectionnez une salle du référentiel de votre entité.';
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.program_sessions ps
        JOIN public.events e ON e.id = ps.event_id
        WHERE e.organizing_entity_id = v_entity AND e.status IN ('published', 'completed')
          AND ps.id <> NEW.id AND lower(trim(ps.room)) = lower(trim(NEW.room))
          AND ps.starts_at < NEW.ends_at AND ps.ends_at > NEW.starts_at
    ) THEN
        RAISE EXCEPTION 'Cette salle est déjà occupée sur ce créneau.';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER check_program_room BEFORE INSERT OR UPDATE ON public.program_sessions
FOR EACH ROW EXECUTE FUNCTION public.check_program_room();

REVOKE ALL ON FUNCTION public.list_event_rooms(uuid), public.check_event_venue(),
    public.check_program_room() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.list_event_rooms(uuid) TO authenticated;

COMMIT;
