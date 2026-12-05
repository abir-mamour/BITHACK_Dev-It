-- Run after the migrations. Replace both emails with existing demo account emails.
BEGIN;

DO $$
DECLARE
    dean_email constant text := 'dean@example.com';
    organizer_email constant text := 'organizer@example.com';
    dean_id uuid;
    organizer_id uuid;
    dean_faculty uuid;
    demo_lab uuid;
    now_at timestamptz := now();
    demo record;
    dossier_id uuid;
BEGIN
    SELECT p.id, p.faculty_id INTO dean_id, dean_faculty
    FROM public.profiles p
    WHERE lower(p.email) = lower(dean_email) AND p.global_role = 'dean';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Compte doyen introuvable pour %. Utilisez un profil avec le rôle dean.', dean_email;
    END IF;

    SELECT p.id INTO organizer_id
    FROM public.profiles p
    WHERE lower(p.email) = lower(organizer_email)
      AND p.global_role IN ('organizer', 'lab_director');
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Compte organisateur ou directeur de laboratoire introuvable pour %.', organizer_email;
    END IF;

    IF dean_faculty IS NULL THEN
        INSERT INTO public.faculties (name) VALUES ('Faculté de démonstration N2')
        ON CONFLICT (name) DO NOTHING;
        SELECT f.id INTO dean_faculty FROM public.faculties f WHERE f.name = 'Faculté de démonstration N2';
        UPDATE public.profiles SET faculty_id = dean_faculty WHERE id = dean_id AND faculty_id IS NULL;
        SELECT p.faculty_id INTO dean_faculty FROM public.profiles p WHERE p.id = dean_id;
    END IF;

    SELECT oe.id INTO demo_lab FROM public.organizing_entities oe
    WHERE oe.faculty_id = dean_faculty AND oe.type = 'laboratory' AND oe.name = 'Laboratoire de démonstration N2'
    ORDER BY oe.id LIMIT 1;
    IF demo_lab IS NULL THEN
        INSERT INTO public.organizing_entities (name, type, faculty_id)
        VALUES ('Laboratoire de démonstration N2', 'laboratory', dean_faculty)
        RETURNING id INTO demo_lab;
    END IF;

    FOR demo IN
        SELECT * FROM (VALUES
            ('local', 'study_day', 'Démo N2 – Journée scientifique du laboratoire', 45, 75000),
            ('international', 'international_conference', 'Démo N2 – Conférence internationale du laboratoire', 120, 250000)
        ) AS data(scope, type, title, days_until_event, forecast)
    LOOP
        INSERT INTO public.events (
            type, title, organizer_id, entity, organizing_entity_id, scope, format,
            start_date, end_date, location, objectives, budget_forecast,
            status, submitted_at, slug
        ) VALUES (
            demo.type, demo.title, organizer_id, 'Laboratoire de démonstration N2',
            demo_lab, demo.scope, 'in_person',
            current_date + demo.days_until_event, current_date + demo.days_until_event + 1,
            CASE WHEN demo.scope = 'local' THEN 'Amphithéâtre de démonstration' ELSE 'Auditorium de démonstration' END,
            'Dossier de démonstration pour vérifier le circuit de validation.',
            demo.forecast, 'pending_N2', now_at,
            'demo-n2-' || demo.scope || '-' || dean_faculty
        )
        ON CONFLICT (slug) DO NOTHING
        RETURNING id INTO dossier_id;
        IF NOT FOUND THEN CONTINUE; END IF;

        INSERT INTO public.event_validations (event_id, level, decision, opinion, decided_at)
        VALUES (dossier_id, 'N4', 'approved', 'Premier niveau approuvé dans le scénario de démonstration.', now_at);
        INSERT INTO public.event_validations (event_id, level, decision)
        VALUES (dossier_id, 'N2', 'pending');
        IF demo.scope = 'international' THEN
            INSERT INTO public.event_validations (event_id, level, decision)
            VALUES (dossier_id, 'N3', 'pending');
        END IF;

        INSERT INTO public.event_validation_history (event_id, previous_status, new_status, created_at)
        VALUES (dossier_id, 'pending_N4', 'pending_N2', now_at);

    END LOOP;
END;
$$;

COMMIT;
