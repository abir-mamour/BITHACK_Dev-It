-- Run in the SQL Editor of a dedicated demo project after applying the migrations.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

DO $$
DECLARE
    today date := (now() AT TIME ZONE 'Africa/Algiers')::date;
    -- Replace this value with a private demo-only password before running.
    demo_password text := 'CHANGE_THIS_DEMO_PASSWORD';
    demo_hash text;
    demo_email text;
    auth_user_id uuid;
    demo_accounts text[] := ARRAY[
        'demo-organizer','demo-lab-organizer','demo-department','demo-lab-director',
        'demo-dean','demo-rectorat','demo-ats','demo-president','demo-reviewer',
        'demo-reviewer-2','demo-author','demo-participant','demo-visitor'
    ];
    demo_faculty uuid;
    dept uuid;
    lab uuid;
    faculty_entity uuid;
    rector_entity uuid;
    uid jsonb;
    row_data record;
    event_id uuid;
    main_event uuid;
    past_event uuid;
    checkin_event uuid;
    theme_id uuid;
    category_id uuid;
    registration_id uuid;
    paper_id uuid;
    budget jsonb := '[{"label":"Audiovisuel","amount":30000,"policy":"comparable"},{"label":"Accueil","amount":12000,"policy":"essential"}]';
BEGIN
    PERFORM pg_advisory_xact_lock(hashtext('bithack-r6-demo'));
    IF EXISTS (SELECT 1 FROM public.events WHERE slug = 'r6-demo-conference') THEN
        RAISE NOTICE 'Demo records already exist.';
        RETURN;
    END IF;

    IF EXISTS (
        SELECT 1 FROM unnest(demo_accounts) a(account)
        WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE lower(u.email) = a.account || '@example.com')
    ) THEN
        IF demo_password = 'CHANGE_THIS_DEMO_PASSWORD' OR length(demo_password) < 12 OR octet_length(demo_password) > 72 THEN
            RAISE EXCEPTION 'Set demo_password to a private password of at least 12 characters and at most 72 bytes.';
        END IF;
        demo_hash := crypt(demo_password, gen_salt('bf', 10));
    END IF;

    FOREACH demo_email IN ARRAY demo_accounts LOOP
        demo_email := demo_email || '@example.com';
        IF EXISTS (SELECT 1 FROM auth.users u WHERE lower(u.email) = demo_email) THEN
            CONTINUE;
        END IF;
        auth_user_id := gen_random_uuid();
        INSERT INTO auth.users(instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
            confirmation_token,recovery_token,email_change_token_new,email_change_token_current,email_change,
            phone_change,phone_change_token,reauthentication_token,raw_app_meta_data,raw_user_meta_data,
            created_at,updated_at)
        VALUES ('00000000-0000-0000-0000-000000000000',auth_user_id,'authenticated','authenticated',
            demo_email,demo_hash,now(),'','','','','','','','',
            '{"provider":"email","providers":["email"],"bithack_demo":true}',
            jsonb_build_object('full_name',replace(split_part(demo_email,'@',1),'-',' ')),now(),now());
        INSERT INTO auth.identities(id,provider_id,user_id,identity_data,provider,created_at,updated_at)
        VALUES (gen_random_uuid(),auth_user_id::text,auth_user_id,
            jsonb_build_object('sub',auth_user_id,'email',demo_email,'email_verified',true),
            'email',now(),now());
    END LOOP;

    SELECT jsonb_object_agg(split_part(p.email, '@', 1), p.id) INTO uid
    FROM public.profiles p JOIN auth.users u ON u.id = p.id
    WHERE p.email = split_part(p.email,'@',1) || '@example.com'
      AND split_part(p.email,'@',1) = ANY(demo_accounts)
      AND u.raw_app_meta_data->>'bithack_demo' = 'true';
    IF uid IS NULL OR (SELECT count(*) FROM jsonb_object_keys(uid)) <> cardinality(demo_accounts) THEN
        RAISE EXCEPTION 'A demo email is already in use by a regular account, or the Auth profile trigger did not create a profile.';
    END IF;

    INSERT INTO public.faculties(name) VALUES ('Faculte R6 Demo') RETURNING id INTO demo_faculty;
    INSERT INTO public.organizing_entities(name, type, faculty_id)
    VALUES ('Departement R6 Demo', 'department', demo_faculty) RETURNING id INTO dept;
    INSERT INTO public.organizing_entities(name, type, faculty_id)
    VALUES ('Laboratoire R6 Demo', 'laboratory', demo_faculty) RETURNING id INTO lab;
    INSERT INTO public.organizing_entities(name, type, faculty_id)
    VALUES ('Faculte R6 Demo', 'faculty', demo_faculty) RETURNING id INTO faculty_entity;
    SELECT id INTO rector_entity FROM public.organizing_entities WHERE type = 'rectorat' ORDER BY id LIMIT 1;
    IF rector_entity IS NULL THEN
        INSERT INTO public.organizing_entities(name, type)
        VALUES ('Rectorat R6 Demo', 'rectorat') RETURNING id INTO rector_entity;
    END IF;

    UPDATE public.profiles p
    SET global_role = a.role, entity_id = a.entity,
        faculty_id = CASE WHEN a.entity IN (dept, lab, faculty_entity) THEN demo_faculty END,
        is_external = a.entity IS NULL
    FROM (VALUES
        ('demo-organizer','organizer',dept), ('demo-lab-organizer','organizer',lab),
        ('demo-department','department',dept), ('demo-lab-director','lab_director',lab),
        ('demo-dean','dean',faculty_entity), ('demo-rectorat','rectorat',rector_entity),
        ('demo-ats','ats',faculty_entity), ('demo-president','participant',dept),
        ('demo-reviewer','participant',dept), ('demo-reviewer-2','participant',dept),
        ('demo-author','participant',dept), ('demo-participant','participant',dept),
        ('demo-visitor','participant',NULL::uuid)
    ) AS a(account, role, entity)
    WHERE p.id = (uid->>a.account)::uuid;

    INSERT INTO public.event_rooms(entity_id, name, capacity)
    VALUES (dept,'Amphitheatre Demo',160), (dept,'Salle Demo',60), (lab,'Salle Demo',60);
    INSERT INTO public.academic_calendar_periods(label,kind,starts_on,ends_on)
    VALUES ('Examens fictifs R6 Demo','exam',today+45,today+49);

    FOR row_data IN SELECT * FROM (VALUES
        ('conference','Conference scientifique R6 Demo','published',dept,'demo-organizer',90,'Amphitheatre Demo'),
        ('checkin','Accueil et QR R6 Demo','published',dept,'demo-organizer',0,'Salle Demo'),
        ('history-1','Conference historique R6 Demo 1','completed',dept,'demo-organizer',-100,'Amphitheatre Demo'),
        ('history-2','Conference historique R6 Demo 2','completed',dept,'demo-organizer',-200,'Amphitheatre Demo'),
        ('history-3','Conference historique R6 Demo 3','completed',dept,'demo-organizer',-300,'Amphitheatre Demo'),
        ('draft','Brouillon R6 Demo','draft',dept,'demo-organizer',120,'Amphitheatre Demo'),
        ('department','Dossier departement R6 Demo','pending_N1',dept,'demo-organizer',140,'Amphitheatre Demo'),
        ('lab','Dossier laboratoire R6 Demo','pending_N4',lab,'demo-lab-organizer',150,'Salle Demo'),
        ('dean','Dossier doyen R6 Demo','pending_N2',dept,'demo-organizer',160,'Amphitheatre Demo'),
        ('rector','Dossier rectorat R6 Demo','pending_N3',dept,'demo-organizer',180,'Amphitheatre Demo')
    ) AS r(slug,title,status,entity,owner,days,room) LOOP
        INSERT INTO public.events(type,scope,title,organizer_id,organizing_entity_id,entity,location,
            start_date,end_date,status,slug,capacity,objectives,submitted_at,budget_forecast,budget_items,
            call_opens_on,call_deadline,review_deadline,author_registration_deadline)
        SELECT 'national_conference','national',row_data.title,(uid->>row_data.owner)::uuid,
            e.id,e.name,row_data.room,today+row_data.days,today+row_data.days,row_data.status,
            'r6-demo-'||row_data.slug,CASE WHEN row_data.room = 'Salle Demo' THEN 60 ELSE 120 END,
            'Jeu de donnees fictif pour tester la plateforme.',now()-interval '5 days',42000,budget,
            CASE WHEN row_data.slug = 'conference' THEN today-7 END,
            CASE WHEN row_data.slug = 'conference' THEN today+30 END,
            CASE WHEN row_data.slug = 'conference' THEN today+48 END,
            CASE WHEN row_data.slug = 'conference' THEN today+60 END
        FROM public.organizing_entities e WHERE e.id = row_data.entity
        RETURNING id INTO event_id;
        CASE row_data.slug
            WHEN 'conference' THEN main_event := event_id;
            WHEN 'history-1' THEN past_event := event_id;
            WHEN 'checkin' THEN checkin_event := event_id;
            ELSE NULL;
        END CASE;
        IF row_data.status LIKE 'pending_%' THEN
            INSERT INTO public.event_validations(event_id,level,decision)
            VALUES (event_id, split_part(row_data.status,'_',2), 'pending');
            IF row_data.slug IN ('dean','rector') THEN
                INSERT INTO public.event_validations(event_id,level,decision,decided_by,decided_at)
                VALUES (event_id,'N1','approved',(uid->>'demo-department')::uuid,now()-interval '4 days');
            END IF;
            IF row_data.slug = 'dean' THEN
                INSERT INTO public.notifications(user_id,event_id,title,message,target_path)
                VALUES ((uid->>'demo-dean')::uuid,event_id,'Dossier R6 Demo a valider',
                    'Un dossier de demonstration attend votre validation.',
                    '/events/validation.html?id='||event_id);
            END IF;
            IF row_data.slug = 'rector' THEN
                INSERT INTO public.event_validations(event_id,level,decision,decided_by,decided_at)
                VALUES (event_id,'N2','approved',(uid->>'demo-dean')::uuid,now());
            END IF;
        END IF;
    END LOOP;

    INSERT INTO public.event_members(event_id,user_id,role,member_name,member_email,invitation_status)
    SELECT main_event,p.id,a.role,p.full_name,p.email,'accepted'
    FROM (VALUES ('demo-president','president'),('demo-reviewer','reviewer'),('demo-reviewer-2','reviewer')) a(account,role)
    JOIN public.profiles p ON p.id = (uid->>a.account)::uuid;
    INSERT INTO public.themes(event_id,title) VALUES (main_event,'Recherche appliquee') RETURNING id INTO theme_id;
    INSERT INTO public.evaluation_criteria(event_id,name,description,max_score,weight)
    VALUES (main_event,'Qualite scientifique','Rigueur de la methodologie.',5,1);
    INSERT INTO public.submissions(event_id,theme_id,title,abstract,file_path,submitted_by,language,presentation_format,status)
    VALUES (main_event,theme_id,'Communication R6 Demo','Resume de demonstration sur les methodes scientifiques.',
        (uid->>'demo-author')||'/demo-paper.pdf',(uid->>'demo-author')::uuid,'fr','oral','under_review')
    RETURNING id INTO paper_id;
    INSERT INTO public.submission_authors(submission_id,user_id,author_name,email,is_corresponding)
    VALUES (paper_id,(uid->>'demo-author')::uuid,'Demo author','demo-author@example.com',true);
    INSERT INTO public.review_assignments(submission_id,reviewer_id,assigned_by,status,due_date)
    VALUES
        (paper_id,(uid->>'demo-reviewer')::uuid,(uid->>'demo-president')::uuid,'accepted',now()+interval '10 days'),
        (paper_id,(uid->>'demo-reviewer-2')::uuid,(uid->>'demo-president')::uuid,'pending',now()+interval '10 days');

    INSERT INTO public.program_sessions(event_id,title,kind,starts_at,ends_at,room,chair)
    VALUES (main_event,'Ouverture R6 Demo','keynote',((today+90)+time '09:00') AT TIME ZONE 'Africa/Algiers',
        ((today+90)+time '10:00') AT TIME ZONE 'Africa/Algiers','Amphitheatre Demo','Demo president');

    INSERT INTO public.event_attendance_staff(event_id,user_id,assigned_by)
    VALUES (checkin_event,(uid->>'demo-ats')::uuid,(uid->>'demo-organizer')::uuid);
    FOR row_data IN SELECT * FROM (VALUES
        (main_event,'pending',false,'conference'), (checkin_event,'paid',false,'checkin'),
        (past_event,'paid',true,'historical')
    ) AS r(event,status,attended,tag) LOOP
        INSERT INTO public.registration_categories(event_id,category,price)
        VALUES (row_data.event,'listener',1500) RETURNING id INTO category_id;
        INSERT INTO public.registrations(event_id,user_id,full_name,email,category_id,payment_status,
            amount_due,consent_given,attended,attended_at,transaction_ref)
        VALUES (row_data.event,(uid->>'demo-participant')::uuid,'Demo participant','demo-participant@example.com',
            category_id,row_data.status,1500,true,row_data.attended,
            CASE WHEN row_data.attended THEN now()-interval '100 days' END,
            CASE WHEN row_data.status = 'paid' THEN 'r6-demo-'||row_data.tag END)
        RETURNING id INTO registration_id;
        IF row_data.status = 'paid' THEN
            INSERT INTO public.payment_transactions(registration_id,reference,status,amount)
            VALUES (registration_id,'r6-demo-'||row_data.tag,'success',1500);
            INSERT INTO public.generated_documents(registration_id,type,verification_code)
            VALUES (registration_id,'badge','R6-DEMO-BADGE-'||upper(row_data.tag));
        END IF;
        IF row_data.attended THEN
            INSERT INTO public.generated_documents(registration_id,type,verification_code)
            VALUES (registration_id,'attestation','R6-DEMO-ATTESTATION');
        END IF;
    END LOOP;
END $$;

COMMIT;

SELECT
    (SELECT count(*) FROM public.events WHERE slug LIKE 'r6-demo-%') AS demo_events,
    (public.verify_participation_document('R6-DEMO-BADGE-CHECKIN')->>'valid')::boolean AS badge_valid,
    (public.verify_participation_document('R6-DEMO-ATTESTATION')->>'valid')::boolean AS attestation_valid,
    (SELECT s.file_path FROM public.submissions s JOIN public.events e ON e.id = s.event_id
     WHERE e.slug = 'r6-demo-conference' AND s.title = 'Communication R6 Demo'
     ORDER BY s.number LIMIT 1) AS sample_pdf_path;
