BEGIN;

-- Map existing Auth profiles to their university roles. Replace each NULL email.
DO $$
DECLARE
    mapping record;
    faculty_id_to_set uuid;
    entity_id_to_set uuid;
    profile_id uuid;
BEGIN
    FOR mapping IN SELECT * FROM (VALUES
        (NULL::text, 'organizer',    'Faculté des Sciences de la Technologie', 'Département de Génie électrique',                  'department'),
        (NULL::text, 'department',  'Faculté des Sciences de la Technologie', 'Département de Génie électrique',                  'department'),
        (NULL::text, 'lab_director','Faculté des Sciences de la Technologie', 'Laboratoire de recherche — Systèmes embarqués',    'laboratory'),
        (NULL::text, 'dean',        'Faculté des Sciences de la Technologie', 'Faculté des Sciences de la Technologie',            'faculty'),
        (NULL::text, 'rectorat',     NULL,                                   'Rectorat',                                        'rectorat'),
        (NULL::text, 'ats',         'Faculté des Sciences de la Technologie', 'Faculté des Sciences de la Technologie',            'faculty')
    ) AS accounts(email, role, faculty, entity, entity_type)
    LOOP
        IF mapping.email IS NULL OR mapping.email !~* '^[^@[:space:]]+@demo[.]dz$' THEN
            RAISE EXCEPTION 'Enter an existing @demo.dz email for role %.', mapping.role;
        END IF;

        SELECT p.id INTO STRICT profile_id
        FROM public.profiles p JOIN auth.users u ON u.id = p.id
        WHERE lower(p.email) = lower(mapping.email) AND lower(u.email) = lower(mapping.email);

        IF EXISTS (
            SELECT 1 FROM public.profiles p WHERE p.id = profile_id
            AND p.global_role NOT IN ('participant', mapping.role)
        ) THEN
            RAISE EXCEPTION 'Profile for role % already has a different staff role.', mapping.role;
        END IF;

        faculty_id_to_set := NULL;
        IF mapping.faculty IS NOT NULL THEN
            SELECT id INTO STRICT faculty_id_to_set FROM public.faculties WHERE name = mapping.faculty;
        END IF;
        SELECT e.id INTO entity_id_to_set FROM public.organizing_entities e
        WHERE e.name = mapping.entity AND e.type = mapping.entity_type
          AND e.faculty_id IS NOT DISTINCT FROM faculty_id_to_set
        ORDER BY e.id LIMIT 1;
        IF entity_id_to_set IS NULL THEN
            RAISE EXCEPTION 'Run university_01_structure.sql before the profile script. Missing entity %.', mapping.entity;
        END IF;

        UPDATE public.profiles p
        SET global_role = mapping.role, faculty_id = faculty_id_to_set, entity_id = entity_id_to_set,
            affiliation = 'Université Badji Mokhtar – Annaba · ' || mapping.entity,
            is_external = false
        WHERE p.id = profile_id
          AND (p.global_role, p.faculty_id, p.entity_id, p.affiliation, p.is_external)
              IS DISTINCT FROM (mapping.role, faculty_id_to_set, entity_id_to_set,
                  'Université Badji Mokhtar – Annaba · ' || mapping.entity, false);
    END LOOP;
END $$;

COMMIT;
