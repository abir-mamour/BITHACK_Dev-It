BEGIN;

-- Room inventory and seating capacity for each owning department or laboratory.
WITH inventory(faculty, entity, type, room, capacity) AS (
    VALUES
        ('Faculté des Sciences de la Technologie', 'Département de Génie électrique', 'department', 'Amphithéâtre Démo ST', 160),
        ('Faculté des Sciences de la Technologie', 'Département de Génie électrique', 'department', 'Salle Démo ST', 64),
        ('Faculté des Sciences de la Technologie', 'Laboratoire de recherche — Systèmes embarqués', 'laboratory', 'Salle de séminaire Démo ST', 40),
        ('Faculté des Sciences', 'Département de Physique', 'department', 'Amphithéâtre Démo SC', 140),
        ('Faculté des Sciences', 'Département de Physique', 'department', 'Salle Démo SC', 56),
        ('Faculté des Sciences', 'Laboratoire de recherche — Matériaux et énergie', 'laboratory', 'Salle de séminaire Démo SC', 36),
        ('Faculté de Médecine', 'Département de Médecine', 'department', 'Amphithéâtre Démo MED', 180),
        ('Faculté de Médecine', 'Département de Médecine', 'department', 'Salle Démo MED', 72),
        ('Faculté de Médecine', 'Laboratoire de recherche — Santé publique', 'laboratory', 'Salle de séminaire Démo MED', 42),
        ('Faculté des Sciences de la Terre', 'Département de Géologie', 'department', 'Amphithéâtre Démo STU', 120),
        ('Faculté des Sciences de la Terre', 'Département de Géologie', 'department', 'Salle Démo STU', 48),
        ('Faculté des Sciences de la Terre', 'Laboratoire de recherche — Géosciences appliquées', 'laboratory', 'Salle de séminaire Démo STU', 32),
        ('Faculté des Lettres et des Langues', 'Département de Langue française', 'department', 'Amphithéâtre Démo LL', 110),
        ('Faculté des Lettres et des Langues', 'Département de Langue française', 'department', 'Salle Démo LL', 45),
        ('Faculté des Lettres et des Langues', 'Laboratoire de recherche — Études linguistiques', 'laboratory', 'Salle de séminaire Démo LL', 30),
        ('Faculté des Sciences Humaines et Sociales', 'Département de Sociologie', 'department', 'Amphithéâtre Démo SHS', 130),
        ('Faculté des Sciences Humaines et Sociales', 'Département de Sociologie', 'department', 'Salle Démo SHS', 60),
        ('Faculté des Sciences Humaines et Sociales', 'Laboratoire de recherche — Pratiques sociales', 'laboratory', 'Salle de séminaire Démo SHS', 35),
        ('Faculté de Droit et des Sciences Politiques', 'Département de Droit public', 'department', 'Amphithéâtre Démo DSP', 150),
        ('Faculté de Droit et des Sciences Politiques', 'Département de Droit public', 'department', 'Salle Démo DSP', 65),
        ('Faculté de Droit et des Sciences Politiques', 'Laboratoire de recherche — Institutions publiques', 'laboratory', 'Salle de séminaire Démo DSP', 38),
        ('Faculté des Sciences Économiques, Commerciales et des Sciences de Gestion', 'Département de Sciences de gestion', 'department', 'Amphithéâtre Démo SECG', 145),
        ('Faculté des Sciences Économiques, Commerciales et des Sciences de Gestion', 'Département de Sciences de gestion', 'department', 'Salle Démo SECG', 62),
        ('Faculté des Sciences Économiques, Commerciales et des Sciences de Gestion', 'Laboratoire de recherche — Économie territoriale', 'laboratory', 'Salle de séminaire Démo SECG', 36)
)
INSERT INTO public.event_rooms(entity_id, name, capacity)
SELECT owner.id, i.room, i.capacity
FROM inventory i
JOIN public.faculties f ON f.name = i.faculty
JOIN LATERAL (
    SELECT e.id FROM public.organizing_entities e
    WHERE e.faculty_id = f.id AND e.name = i.entity AND e.type = i.type
    ORDER BY e.id LIMIT 1
) owner ON true
ON CONFLICT (entity_id, (lower(trim(name)))) DO NOTHING;

-- Fictional campus-wide exam, break and holiday periods for the sample academic year.
INSERT INTO public.academic_calendar_periods(label, kind, starts_on, ends_on)
VALUES
    ('Démo — Examens du premier semestre', 'exam', DATE '2027-01-10', DATE '2027-01-21'),
    ('Démo — Vacances de printemps', 'vacation', DATE '2027-03-21', DATE '2027-04-03'),
    ('Démo — Fête du Travail', 'holiday', DATE '2027-05-01', DATE '2027-05-01'),
    ('Démo — Examens du deuxième semestre', 'exam', DATE '2027-05-23', DATE '2027-06-03'),
    ('Démo — Fête de l’Indépendance', 'holiday', DATE '2027-07-05', DATE '2027-07-05')
ON CONFLICT (label, kind, starts_on, ends_on) DO NOTHING;

COMMIT;
