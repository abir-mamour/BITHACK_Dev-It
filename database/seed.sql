BEGIN;

DO $$
DECLARE
    v_organizer UUID;
    v_event UUID;
    v_submission UUID;
    v_registration UUID;
    v_category UUID;
    v_price NUMERIC;
    v_status TEXT;
    v_reference TEXT;
    v_themes UUID[];
    i INTEGER;

    v_titles TEXT[] := ARRAY[
        'Intelligence artificielle et diagnostic médical',
        'Détection des intrusions par apprentissage automatique',
        'Optimisation des réseaux de capteurs',
        'Transformation numérique des universités',
        'Analyse intelligente des données massives',
        'Sécurité des systèmes informatiques',
        'Reconnaissance automatique de documents',
        'Internet des objets et villes intelligentes',
        'Apprentissage profond et vision artificielle',
        'Protection des données personnelles',
        'Optimisation de la consommation énergétique',
        'Plateformes numériques pour la recherche scientifique'
    ];

    v_names TEXT[] := ARRAY[
        'Amine Benali',
        'Sarah Boudjemaa',
        'Yacine Merabet',
        'Lina Mansouri',
        'Mohamed Cherif',
        'Nour Bensalem',
        'Anis Bouzid',
        'Ines Rahmani',
        'Mehdi Saidi',
        'Aya Hamdi',
        'Rania Belkacem',
        'Islam Haddad'
    ];

    v_institutions TEXT[] := ARRAY[
        'Université Badji Mokhtar - Annaba',
        'Université Constantine 2',
        'Université des Sciences et de la Technologie Houari Boumediene'
    ];

BEGIN

    -- Prevent duplicate demo data
    IF EXISTS (
        SELECT 1 FROM events
        WHERE slug = 'citia-demo'
    ) THEN
        RAISE NOTICE 'Les données de démonstration existent déjà.';
        RETURN;
    END IF;

    -- Retrieve existing user profile
    SELECT id INTO v_organizer
    FROM profiles
    ORDER BY created_at
    LIMIT 1;

    IF v_organizer IS NULL THEN
        RAISE EXCEPTION 'Aucun profil utilisateur disponible.';
    END IF;

    -- 1. Scientific conference
    INSERT INTO events (
        type,
        scope,
        title,
        organizer_id,
        entity,
        start_date,
        end_date,
        location,
        objectives,
        budget_forecast,
        budget_code,
        status,
        call_deadline,
        review_deadline,
        reviewers_per_submission,
        slug
    )
    VALUES (
        'international_conference',
        'international',
        'Conférence Internationale sur les Technologies Intelligentes et Appliquées',
        v_organizer,
        'Faculté des Sciences de la Technologie',
        CURRENT_DATE + 60,
        CURRENT_DATE + 62,
        'Université Badji Mokhtar - Annaba',
        'Favoriser les échanges scientifiques et présenter les innovations dans les domaines de intelligence artificielle, de la cybersécurité et de la transformation numérique.',
        450000,
        'DEMO-MS-001',
        'published',
        CURRENT_DATE + 20,
        CURRENT_DATE + 40,
        2,
        'citia-demo'
    )
    RETURNING id INTO v_event;

    -- 2. Validation history
    INSERT INTO event_validations (
        event_id,
        level,
        decision,
        opinion,
        resources_allocated,
        budget_code,
        decided_at
    )
    VALUES
    (
        v_event,
        'N2',
        'approved',
        'Avis favorable de la faculté.',
        NULL,
        NULL,
        NOW()
    ),
    (
        v_event,
        'N3',
        'approved',
        'Manifestation scientifique approuvée.',
        400000,
        'DEMO-MS-001',
        NOW()
    );

    -- 3. Scientific themes
    INSERT INTO themes (event_id, title)
    VALUES
        (v_event, 'Intelligence artificielle'),
        (v_event, 'Cybersécurité'),
        (v_event, 'Internet des objets'),
        (v_event, 'Transformation numérique');

    SELECT ARRAY_AGG(id ORDER BY title)
    INTO v_themes
    FROM themes
    WHERE event_id = v_event;

    -- 4. Scientific committee
    INSERT INTO event_members (
        event_id,
        role,
        is_external,
        affiliation,
        invitation_status,
        member_name,
        member_email
    )
    VALUES
    (
        v_event, 'president', FALSE,
        v_institutions[1], 'pending',
        'Pr. Karim Benyahia',
        'president@example.com'
    ),
    (
        v_event, 'reviewer', FALSE,
        v_institutions[1], 'pending',
        'Dr. Samira Khelifi',
        'reviewer1@example.com'
    ),
    (
        v_event, 'reviewer', FALSE,
        v_institutions[1], 'pending',
        'Dr. Mourad Bensaid',
        'reviewer2@example.com'
    ),
    (
        v_event, 'reviewer', FALSE,
        v_institutions[1], 'pending',
        'Dr. Nadia Bouaziz',
        'reviewer3@example.com'
    ),
    (
        v_event, 'reviewer', TRUE,
        v_institutions[2], 'pending',
        'Pr. Sofiane Amrani',
        'reviewer4@example.com'
    ),
    (
        v_event, 'reviewer', TRUE,
        v_institutions[3], 'pending',
        'Dr. Leila Boukhalfa',
        'reviewer5@example.com'
    );

    -- 5. Evaluation criteria
    INSERT INTO evaluation_criteria (
        event_id,
        name,
        description,
        max_score,
        weight
    )
    VALUES
    (
        v_event, 'Originalité',
        'Caractère innovant du travail.',
        5, 3
    ),
    (
        v_event, 'Qualité scientifique',
        'Rigueur de la méthodologie.',
        5, 3
    ),
    (
        v_event, 'Pertinence',
        'Adéquation avec les thèmes.',
        5, 2
    ),
    (
        v_event, 'Qualité de rédaction',
        'Clarté et structure du document.',
        5, 2
    );

    -- 6. Scientific submissions
    FOR i IN 1..12 LOOP

        INSERT INTO submissions (
            event_id,
            theme_id,
            title,
            abstract,
            keywords,
            file_path,
            status
        )
        VALUES (
            v_event,
            v_themes[
                CASE
                    WHEN i IN (1, 5, 7, 9) THEN 3
                    WHEN i IN (2, 6, 10) THEN 1
                    WHEN i IN (3, 8, 11) THEN 4
                    ELSE 2
                END
            ],
            v_titles[i],
            'Cette communication présente une étude scientifique portant sur ' ||
            LOWER(v_titles[i]) ||
            '. Elle propose une méthodologie expérimentale et une analyse des résultats obtenus.',
            ARRAY[
                'Recherche scientifique',
                'Innovation',
                'Technologie'
            ],
            'demo/article-' || i || '.pdf',
            'submitted'
        )
        RETURNING id INTO v_submission;

        INSERT INTO submission_authors (
            submission_id,
            author_name,
            email,
            affiliation,
            is_corresponding,
            author_order
        )
        VALUES (
            v_submission,
            v_names[i],
            'author' || i || '@example.com',
            v_institutions[((i - 1) % 3) + 1],
            TRUE,
            1
        );

    END LOOP;

    -- 7. Registration categories
    INSERT INTO registration_categories (
        event_id,
        category,
        price
    )
    VALUES
        (v_event, 'presenter', 5000),
        (v_event, 'listener', 3000),
        (v_event, 'student', 1500);

    -- 8. Participant registrations
    FOR i IN 1..30 LOOP

        SELECT id, price
        INTO v_category, v_price
        FROM registration_categories
        WHERE event_id = v_event
        AND category = CASE
            WHEN i <= 10 THEN 'presenter'
            WHEN i <= 20 THEN 'listener'
            ELSE 'student'
        END;

        v_status := CASE
            WHEN i <= 20 THEN 'paid'
            WHEN i <= 25 THEN 'failed'
            ELSE 'pending'
        END;

        v_reference := 'DEMO-TXN-' ||
            LPAD(i::TEXT, 4, '0');

        INSERT INTO registrations (
            event_id,
            full_name,
            email,
            category_id,
            amount_due,
            payment_status,
            transaction_ref,
            attended
        )
        VALUES (
            v_event,
            v_names[((i - 1) % 12) + 1] ||
            CASE
                WHEN i > 12 THEN ' ' || i::TEXT
                ELSE ''
            END,
            'participant' || i || '@example.com',
            v_category,
            v_price,
            v_status,
            CASE
                WHEN v_status = 'paid'
                THEN v_reference
                ELSE NULL
            END,
            FALSE
        )
        RETURNING id INTO v_registration;

        -- 9. Simulated payment transactions
        IF v_status <> 'pending' THEN

            INSERT INTO payment_transactions (
                registration_id,
                reference,
                status,
                amount
            )
            VALUES (
                v_registration,
                v_reference,
                CASE
                    WHEN v_status = 'paid'
                    THEN 'success'
                    ELSE 'failed'
                END,
                v_price
            );

        END IF;

    END LOOP;

    -- 10. Organizer notification
    INSERT INTO notifications (
        user_id,
        event_id,
        title,
        message,
        is_read
    )
    VALUES (
        v_organizer,
        v_event,
        'Manifestation approuvée',
        'Votre conférence a été approuvée et publiée.',
        FALSE
    );

    RAISE NOTICE 'Données de démonstration insérées avec succès.';

END $$;

COMMIT;
