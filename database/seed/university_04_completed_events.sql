BEGIN;

-- Seven archived national conferences for the technology faculty’s budget benchmark.
DO $$
DECLARE
    organizer public.profiles%ROWTYPE;
    owner public.organizing_entities%ROWTYPE;
    venue public.event_rooms%ROWTYPE;
BEGIN
    SELECT e.* INTO STRICT owner FROM public.organizing_entities e
    JOIN public.faculties f ON f.id = e.faculty_id
    WHERE f.name = 'Faculté des Sciences de la Technologie'
      AND e.name = 'Département de Génie électrique' AND e.type = 'department'
    ORDER BY e.id LIMIT 1;

    SELECT p.* INTO STRICT organizer FROM public.profiles p
    WHERE p.entity_id = owner.id AND p.global_role = 'organizer'
      AND p.email ~* '^[^@[:space:]]+@demo[.]dz$' AND nullif(trim(p.affiliation), '') IS NOT NULL;

    SELECT r.* INTO STRICT venue FROM public.event_rooms r
    WHERE r.entity_id = owner.id AND lower(trim(r.name)) = lower('Amphithéâtre Démo ST');

    WITH history(code, title, day, seats, catering, transport, printing, equipment, coffee, decoration, communication, certificates) AS (
        VALUES
        ('01', 'Énergie et automatismes industriels',       DATE '2023-03-14', 115, 69000, 17000, 6500, 28000, 20000,  7500, 11000, 4500),
        ('02', 'Systèmes embarqués et instrumentation',     DATE '2023-10-17', 122, 74000, 22000, 7800, 30000, 22000, 10000, 12500, 5200),
        ('03', 'Électronique de puissance et mobilité',     DATE '2024-02-20', 130, 81000, 25000, 9400, 33000, 24500, 11500, 14500, 5700),
        ('04', 'Capteurs et maintenance industrielle',     DATE '2024-05-14', 108, 66000, 16000, 5800, 26000, 19000,  6000,  9500, 4100),
        ('05', 'Réseaux électriques et stockage',           DATE '2024-11-19', 138, 89000, 31000, 9800, 37000, 28000, 12500, 15500, 6200),
        ('06', 'Commande intelligente et robotique',        DATE '2025-03-11', 120, 76500, 20000, 7500, 31500, 23000,  8500, 13000, 5000),
        ('07', 'Sobriété énergétique des équipements',     DATE '2025-11-18', 126, 79000, 23000, 8300, 34500, 24200,  9200, 13600, 5600)
    )
    INSERT INTO public.events(type, scope, format, title, organizer_id, organizing_entity_id, entity,
        start_date, end_date, location, capacity, status, slug, objectives,
        call_opens_on, call_deadline, review_deadline, author_registration_deadline,
        submitted_at, created_at, updated_at, budget_code, budget_forecast, budget_items)
    SELECT 'national_conference', 'national', 'in_person', h.title, organizer.id, owner.id, owner.name,
        h.day, h.day, venue.name, h.seats, 'completed', 'ubma-demo-historique-' || h.code,
        'Archives de démonstration — échanges scientifiques et retours d’expérience sur les applications industrielles.',
        h.day-100, h.day-45, h.day-30, h.day-12,
        (h.day-120)::timestamp AT TIME ZONE 'Africa/Algiers',
        (h.day-125)::timestamp AT TIME ZONE 'Africa/Algiers',
        h.day::timestamp AT TIME ZONE 'Africa/Algiers',
        'UBMA-DEMO-HIST-' || h.code, budget.total, budget.items
    FROM history h
    CROSS JOIN LATERAL (
        SELECT sum(amount) AS total,
            jsonb_agg(jsonb_build_object('label', label, 'amount', amount, 'policy', policy) ORDER BY item_order) AS items
        FROM (VALUES
            (1, 'Restauration',   h.catering,      'comparable'),
            (2, 'Transport',      h.transport,     'comparable'),
            (3, 'Impression',     h.printing,      'comparable'),
            (4, 'Équipement',     h.equipment,     'essential'),
            (5, 'Pauses café',    h.coffee,        'comparable'),
            (6, 'Décoration',     h.decoration,    'optional'),
            (7, 'Communication',  h.communication, 'comparable'),
            (8, 'Certificats',    h.certificates,   'essential')
        ) AS lines(item_order, label, amount, policy)
    ) budget
    WHERE NOT EXISTS (SELECT 1 FROM public.events e WHERE e.slug = 'ubma-demo-historique-' || h.code)
    ON CONFLICT (slug) DO NOTHING;
END $$;

COMMIT;
