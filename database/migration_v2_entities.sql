BEGIN;

INSERT INTO public.faculties (name)
VALUES ('Faculté des Sciences de la Technologie')
ON CONFLICT (name) DO NOTHING;

INSERT INTO public.organizing_entities (
    name, type, faculty_id
)
SELECT e.name, e.type, f.id
FROM public.faculties f
CROSS JOIN (
    VALUES
        ('Département Informatique', 'department'),
        ('Laboratoire de recherche — Démo', 'laboratory'),
        ('Faculté des Sciences de la Technologie', 'faculty')
) AS e(name, type)
WHERE f.name = 'Faculté des Sciences de la Technologie';

INSERT INTO public.organizing_entities (name, type)
VALUES ('Rectorat', 'rectorat');

UPDATE public.profiles p
SET
    faculty_id = e.faculty_id,
    entity_id = e.id,
    is_external = false
FROM public.organizing_entities e
WHERE (
    (p.global_role = 'organizer'
        AND p.full_name = 'Samira Benali'
        AND e.type = 'department')

    OR (p.global_role = 'department'
        AND p.email = 'department@example.com'
        AND e.type = 'department')

    OR (p.global_role = 'lab_director'
        AND p.full_name = 'Karim Haddad'
        AND e.type = 'laboratory')

    OR (p.global_role = 'dean'
        AND p.full_name = 'Mourad Boukhari'
        AND e.type = 'faculty')

    OR (p.global_role = 'rectorat'
        AND p.full_name = 'Rachid Zerrouki'
        AND e.type = 'rectorat')
)
AND p.entity_id IS NULL;

UPDATE public.events e
SET organizing_entity_id = oe.id
FROM public.organizing_entities oe
WHERE e.entity = oe.name
AND e.organizing_entity_id IS NULL;

COMMIT;