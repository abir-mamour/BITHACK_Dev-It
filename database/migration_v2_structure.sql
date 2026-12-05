BEGIN;

CREATE TABLE public.faculties (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL UNIQUE
);

CREATE TABLE public.organizing_entities (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL,
    type text NOT NULL CHECK (
        type IN (
            'department',
            'laboratory',
            'faculty',
            'rectorat'
        )
    ),
    faculty_id uuid REFERENCES public.faculties(id),
    CHECK (
        type = 'rectorat'
        OR faculty_id IS NOT NULL
    )
);

ALTER TABLE public.profiles
ADD COLUMN faculty_id uuid
REFERENCES public.faculties(id),
ADD COLUMN entity_id uuid
REFERENCES public.organizing_entities(id);

CREATE TABLE public.event_types (
    code text PRIMARY KEY,
    label text NOT NULL,
    scopes text[] NOT NULL
);

INSERT INTO public.event_types (code, label, scopes)
VALUES
    ('international_conference',
     'Conférence internationale', ARRAY['international']),

    ('national_conference',
     'Conférence nationale', ARRAY['national']),

    ('international_colloquium',
     'Colloque international', ARRAY['international']),

    ('national_colloquium',
     'Colloque national', ARRAY['national']),

    ('thematic_school',
     'École thématique ou école d''été',
     ARRAY['national', 'international']),

    ('study_day',
     'Journée d''étude', ARRAY['local']),

    ('seminar',
     'Séminaire', ARRAY['local']),

    ('workshop',
     'Workshop ou atelier', ARRAY['local']),

    ('doctoral_day',
     'Journée doctorale', ARRAY['local']),

    ('round_table',
     'Table ronde ou conférence-débat', ARRAY['local']);

CREATE TABLE public.event_scope_rules (
    scope text PRIMARY KEY,
    minimum_days integer NOT NULL CHECK (
        minimum_days >= 0
    )
);

INSERT INTO public.event_scope_rules
VALUES
    ('local', 30),
    ('national', 60),
    ('international', 90);

ALTER TABLE public.events
DROP CONSTRAINT IF EXISTS events_type_check;

ALTER TABLE public.events
ADD CONSTRAINT events_type_fk
FOREIGN KEY (type)
REFERENCES public.event_types(code);

ALTER TABLE public.events
ADD COLUMN scope text
REFERENCES public.event_scope_rules(scope),

ADD COLUMN format text NOT NULL
DEFAULT 'in_person'
CHECK (
    format IN ('in_person', 'hybrid', 'online')
),

ADD COLUMN organizing_entity_id uuid
REFERENCES public.organizing_entities(id),

ADD COLUMN submitted_at timestamptz,

ADD COLUMN capacity integer
CHECK (capacity > 0),

ADD COLUMN author_registration_deadline date;

UPDATE public.events
SET scope = CASE
    WHEN type = 'international_conference'
        THEN 'international'
    WHEN type = 'national_conference'
        THEN 'national'
    ELSE 'local'
END;

ALTER TABLE public.events
ALTER COLUMN scope SET NOT NULL;

ALTER TABLE public.events
DROP CONSTRAINT IF EXISTS events_status_check;

ALTER TABLE public.events
ADD CONSTRAINT events_status_check
CHECK (
    status IN (
        'draft',
        'pending_N1',
        'pending_N4',
        'pending_N2',
        'pending_N3',
        'published',
        'rejected',
        'completed'
    )
);

ALTER TABLE public.event_validations
DROP CONSTRAINT IF EXISTS event_validations_level_check;

ALTER TABLE public.event_validations
ADD CONSTRAINT event_validations_level_check
CHECK (level IN ('N1', 'N4', 'N2', 'N3'));

ALTER TABLE public.faculties
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.organizing_entities
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.event_types
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.event_scope_rules
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON
    public.faculties,
    public.organizing_entities,
    public.event_types,
    public.event_scope_rules
FROM PUBLIC, anon, authenticated;

COMMIT;