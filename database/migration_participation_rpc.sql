BEGIN;

-- =====================================================
-- 1. PUBLIC REGISTRATION CATEGORIES
-- =====================================================

CREATE OR REPLACE FUNCTION public.get_registration_categories(
    p_event_id uuid
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', c.id,
                'category', c.category,
                'price', c.price,
                'participation_mode', c.participation_mode
            )
            ORDER BY c.category, c.participation_mode
        ),
        '[]'::jsonb
    )
    FROM public.registration_categories c
    JOIN public.events e ON e.id = c.event_id
    WHERE c.event_id = p_event_id
    AND e.status = 'published'
    AND c.category IN ('presenter', 'listener', 'student')
    AND (
        e.format = 'hybrid'
        OR e.format = c.participation_mode
    );
$$;


-- =====================================================
-- 2. CREATE A REGISTRATION
-- =====================================================

CREATE OR REPLACE FUNCTION public.create_registration(
    p_event_id uuid,
    p_category_id uuid,
    p_consent boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_profile public.profiles%ROWTYPE;
    v_event public.events%ROWTYPE;
    v_category public.registration_categories%ROWTYPE;
    v_registration public.registrations%ROWTYPE;
    v_count integer;
    v_today date :=
        (now() AT TIME ZONE 'Africa/Algiers')::date;
BEGIN

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentification requise.'
        USING ERRCODE = '42501';
    END IF;

    IF p_consent IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'Le consentement est obligatoire.';
    END IF;

    SELECT *
    INTO v_profile
    FROM public.profiles
    WHERE id = v_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Profil utilisateur introuvable.';
    END IF;

    -- Lock the event to prevent concurrent overbooking.

    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = p_event_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Manifestation introuvable.';
    END IF;

    IF v_event.status <> 'published' THEN
        RAISE EXCEPTION 'Manifestation non ouverte.';
    END IF;

    IF v_event.start_date IS NULL
       OR v_today > v_event.start_date THEN

        RAISE EXCEPTION 'Les inscriptions sont clôturées.';

    END IF;

    SELECT *
    INTO v_category
    FROM public.registration_categories
    WHERE id = p_category_id
    AND event_id = p_event_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Catégorie invalide.';
    END IF;

    -- Invited speakers and volunteers cannot grant
    -- themselves free registration.

    IF v_category.category IN ('invited', 'volunteer') THEN
        RAISE EXCEPTION 'Catégorie réservée.'
        USING ERRCODE = '42501';
    END IF;

    IF v_event.format <> 'hybrid'
       AND v_event.format <> v_category.participation_mode THEN

        RAISE EXCEPTION 'Mode de participation indisponible.';

    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.registrations r
        WHERE r.event_id = p_event_id
        AND (
            r.user_id = v_user_id
            OR lower(r.email) = lower(v_profile.email)
        )
    ) THEN
        RAISE EXCEPTION 'Vous êtes déjà inscrit.';
    END IF;

    -- Presenter eligibility.

    IF v_category.category = 'presenter' THEN

        IF NOT EXISTS (
            SELECT 1
            FROM public.submissions s
            WHERE s.event_id = p_event_id
            AND s.status = 'accepted'
            AND (
                s.submitted_by = v_user_id
                OR EXISTS (
                    SELECT 1
                    FROM public.submission_authors a
                    WHERE a.submission_id = s.id
                    AND a.user_id = v_user_id
                )
            )
        ) THEN
            RAISE EXCEPTION
                'Une communication acceptée est requise.';
        END IF;

        IF v_event.author_registration_deadline IS NOT NULL
           AND v_today > v_event.author_registration_deadline THEN

            RAISE EXCEPTION
                'Le délai d''inscription des auteurs est dépassé.';

        END IF;

    END IF;

    -- In-person capacity.
    -- Paid registrations occupy confirmed places.

    IF v_category.participation_mode = 'in_person'
       AND v_event.capacity IS NOT NULL THEN

        SELECT count(*)
        INTO v_count
        FROM public.registrations
        WHERE event_id = p_event_id
        AND participation_mode = 'in_person'
        AND payment_status = 'paid';

        IF v_count >= v_event.capacity THEN
            RAISE EXCEPTION 'Capacité maximale atteinte.';
        END IF;

    END IF;

    INSERT INTO public.registrations (
        event_id,
        user_id,
        full_name,
        email,
        affiliation,
        category_id,
        participation_mode,
        amount_due,
        consent_given,
        payment_status
    )
    VALUES (
        p_event_id,
        v_user_id,
        v_profile.full_name,
        v_profile.email,
        v_profile.affiliation,
        p_category_id,
        v_category.participation_mode,
        v_category.price,
        true,
        'pending'
    )
    RETURNING *
    INTO v_registration;

    RETURN jsonb_build_object(
        'id', v_registration.id,
        'event_id', v_registration.event_id,
        'amount_due', v_registration.amount_due,
        'payment_status', v_registration.payment_status,
        'participation_mode',
            v_registration.participation_mode,
        'message', 'Inscription enregistrée.'
    );

END;
$$;


-- =====================================================
-- 3. MY REGISTRATIONS
-- =====================================================

CREATE OR REPLACE FUNCTION public.my_registrations()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', r.id,
                'event_id', r.event_id,
                'event_title', e.title,
                'start_date', e.start_date,
                'end_date', e.end_date,
                'location', e.location,
                'full_name', r.full_name,
                'category', c.category,
                'participation_mode', r.participation_mode,
                'amount_due', r.amount_due,
                'payment_status', r.payment_status,
                'transaction_ref', r.transaction_ref,
                'attended', r.attended,
                'created_at', r.created_at
            )
            ORDER BY r.created_at DESC
        ),
        '[]'::jsonb
    )
    FROM public.registrations r
    JOIN public.events e
        ON e.id = r.event_id
    JOIN public.registration_categories c
        ON c.id = r.category_id
    WHERE r.user_id = auth.uid();
$$;


-- =====================================================
-- 4. SIMULATED CIB PAYMENT
-- =====================================================

CREATE OR REPLACE FUNCTION public.simulate_cib_payment(
    p_registration_id uuid,
    p_success boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_event_id uuid;
    v_event public.events%ROWTYPE;
    v_registration public.registrations%ROWTYPE;
    v_category public.registration_categories%ROWTYPE;
    v_reference text;
    v_status text;
    v_count integer;
    v_today date :=
        (now() AT TIME ZONE 'Africa/Algiers')::date;
BEGIN

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentification requise.'
        USING ERRCODE = '42501';
    END IF;

    IF p_success IS NULL THEN
        RAISE EXCEPTION 'Résultat de simulation invalide.';
    END IF;

    SELECT event_id
    INTO v_event_id
    FROM public.registrations
    WHERE id = p_registration_id
    AND user_id = v_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Inscription inaccessible.'
        USING ERRCODE = '42501';
    END IF;

    -- Always lock the event before the registration.

    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = v_event_id
    FOR UPDATE;

    SELECT *
    INTO v_registration
    FROM public.registrations
    WHERE id = p_registration_id
    AND user_id = v_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Inscription inaccessible.'
        USING ERRCODE = '42501';
    END IF;

    -- Prevent duplicate successful payments.

    IF v_registration.payment_status = 'paid' THEN

        RETURN jsonb_build_object(
            'id', v_registration.id,
            'payment_status', 'paid',
            'transaction_ref',
                v_registration.transaction_ref,
            'amount', v_registration.amount_due,
            'message', 'Inscription déjà payée.'
        );

    END IF;

    IF v_event.status <> 'published'
       OR v_event.start_date IS NULL
       OR v_today > v_event.start_date THEN

        RAISE EXCEPTION 'Paiement non disponible.';

    END IF;

    SELECT *
    INTO v_category
    FROM public.registration_categories
    WHERE id = v_registration.category_id;

    IF v_category.category = 'presenter'
       AND v_event.author_registration_deadline IS NOT NULL
       AND v_today > v_event.author_registration_deadline THEN

        RAISE EXCEPTION
            'Le délai de paiement des auteurs est dépassé.';

    END IF;

    -- Free registrations require no CIB payment.

    IF v_registration.amount_due = 0 THEN
        p_success := true;
    END IF;

    -- Recheck capacity before confirming payment.

    IF p_success
       AND v_registration.participation_mode = 'in_person'
       AND v_event.capacity IS NOT NULL THEN

        SELECT count(*)
        INTO v_count
        FROM public.registrations
        WHERE event_id = v_event_id
        AND participation_mode = 'in_person'
        AND payment_status = 'paid';

        IF v_count >= v_event.capacity THEN
            RAISE EXCEPTION 'Capacité maximale atteinte.';
        END IF;

    END IF;

    v_reference :=
        CASE
            WHEN v_registration.amount_due = 0
                THEN 'FREE-'
            ELSE 'CIB-SIM-'
        END
        || gen_random_uuid()::text;

    v_status :=
        CASE
            WHEN p_success THEN 'success'
            ELSE 'failed'
        END;

    INSERT INTO public.payment_transactions (
        registration_id,
        reference,
        status,
        amount,
        payment_method
    )
    VALUES (
        p_registration_id,
        v_reference,
        v_status,
        v_registration.amount_due,
        CASE
            WHEN v_registration.amount_due = 0
                THEN 'free'
            ELSE 'cib_simulated'
        END
    );

    UPDATE public.registrations
    SET
        payment_status = CASE
            WHEN p_success THEN 'paid'
            ELSE 'failed'
        END,
        transaction_ref = v_reference,
        updated_at = now()
    WHERE id = p_registration_id;

    INSERT INTO public.notifications (
        user_id,
        event_id,
        title,
        message
    )
    VALUES (
        v_user_id,
        v_event_id,
        CASE
            WHEN p_success THEN 'Inscription confirmée'
            ELSE 'Paiement échoué'
        END,
        CASE
            WHEN p_success THEN
                'Votre inscription est confirmée.'
            ELSE
                'Le paiement simulé a échoué. Veuillez réessayer.'
        END
    );

    INSERT INTO public.audit_log (
        actor_id,
        action,
        entity,
        entity_id
    )
    VALUES (
        v_user_id,
        CASE
            WHEN p_success THEN 'payment_success'
            ELSE 'payment_failed'
        END,
        'registration',
        p_registration_id
    );

    RETURN jsonb_build_object(
        'id', p_registration_id,
        'payment_status',
            CASE
                WHEN p_success THEN 'paid'
                ELSE 'failed'
            END,
        'transaction_ref', v_reference,
        'amount', v_registration.amount_due,
        'simulated', true,
        'message',
            CASE
                WHEN p_success THEN 'Inscription confirmée.'
                ELSE 'Paiement simulé échoué.'
            END
    );

END;
$$;


-- =====================================================
-- 5. FUNCTION PERMISSIONS
-- =====================================================

REVOKE ALL ON FUNCTION
    public.get_registration_categories(uuid)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.get_registration_categories(uuid)
TO anon, authenticated;


REVOKE ALL ON FUNCTION
    public.create_registration(uuid, uuid, boolean)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.create_registration(uuid, uuid, boolean)
TO authenticated;


REVOKE ALL ON FUNCTION
    public.my_registrations()
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.my_registrations()
TO authenticated;


REVOKE ALL ON FUNCTION
    public.simulate_cib_payment(uuid, boolean)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.simulate_cib_payment(uuid, boolean)
TO authenticated;

COMMIT;