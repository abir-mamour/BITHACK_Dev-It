BEGIN;

-- Faculties and their departments, laboratories and faculty-level organizing entities.
WITH structure(faculty, department, laboratory, code) AS (
    VALUES
        ('Faculté des Sciences de la Technologie', 'Génie électrique', 'Systèmes embarqués', 'ST'),
        ('Faculté des Sciences', 'Physique', 'Matériaux et énergie', 'SC'),
        ('Faculté de Médecine', 'Médecine', 'Santé publique', 'MED'),
        ('Faculté des Sciences de la Terre', 'Géologie', 'Géosciences appliquées', 'STU'),
        ('Faculté des Lettres et des Langues', 'Langue française', 'Études linguistiques', 'LL'),
        ('Faculté des Sciences Humaines et Sociales', 'Sociologie', 'Pratiques sociales', 'SHS'),
        ('Faculté de Droit et des Sciences Politiques', 'Droit public', 'Institutions publiques', 'DSP'),
        ('Faculté des Sciences Économiques, Commerciales et des Sciences de Gestion', 'Sciences de gestion', 'Économie territoriale', 'SECG')
), inserted_faculties AS (
    INSERT INTO public.faculties(name)
    SELECT faculty FROM structure
    ON CONFLICT (name) DO NOTHING
    RETURNING id, name
), faculties AS (
    SELECT id, name FROM inserted_faculties
    UNION ALL
    SELECT f.id, f.name FROM public.faculties f JOIN structure s ON s.faculty = f.name
), entities AS (
    SELECT f.id AS faculty_id, e.name, e.type, s.code
    FROM structure s JOIN faculties f ON f.name = s.faculty
    CROSS JOIN LATERAL (VALUES
        ('Département de ' || s.department, 'department'),
        ('Laboratoire de recherche — ' || s.laboratory, 'laboratory'),
        (s.faculty, 'faculty')
    ) e(name, type)
    UNION ALL
    SELECT NULL::uuid, 'Rectorat', 'rectorat', 'RECT'
)
INSERT INTO public.organizing_entities(id, name, type, faculty_id)
SELECT md5('ubma-seed-v1:' || e.code || ':' || e.type)::uuid, e.name, e.type, e.faculty_id
FROM entities e
WHERE NOT EXISTS (
    SELECT 1 FROM public.organizing_entities existing
    WHERE existing.name = e.name AND existing.type = e.type
      AND existing.faculty_id IS NOT DISTINCT FROM e.faculty_id
)
ON CONFLICT (id) DO NOTHING;

COMMIT;
