BEGIN;

-- =====================================================
-- 1. GENERATE AN AUTHORIZED DOCUMENT
-- =====================================================

CREATE OR REPLACE FUNCTION public.generate_participation_document(
    p_registration_id uuid,
    p_type text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_user_id uuid := auth.uid();

    v_registration public.registrations%ROWTYPE;

    v_event public.events%ROWTYPE;

    v_category public.registration_categories%ROWTYPE;

    v_document public.generated_documents%ROWTYPE;

    v_today date :=
        (now() AT TIME ZONE 'Africa/Algiers')::date;

BEGIN

    -- Authentication is required.

    IF v_user_id IS NULL THEN

        RAISE EXCEPTION 'Authentification requise.'
        USING ERRCODE = '42501';

    END IF;


    -- Only currently supported document types.

    IF p_type IS NULL OR p_type NOT IN (
        'receipt',
        'badge',
        'attestation'
    ) THEN

        RAISE EXCEPTION 'Type de document indisponible.';

    END IF;


    -- Verify registration ownership.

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


    -- Retrieve event information.

    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = v_registration.event_id;

    IF NOT FOUND THEN

        RAISE EXCEPTION 'Manifestation introuvable.';

    END IF;


    SELECT *
    INTO v_category
    FROM public.registration_categories
    WHERE id = v_registration.category_id;


    -- Confirmed registration is required.

    IF v_registration.payment_status <> 'paid' THEN

        RAISE EXCEPTION
            'Votre inscription doit être confirmée.';

    END IF;


    -- Receipt eligibility.

    IF p_type = 'receipt' THEN

        IF NOT EXISTS (

            SELECT 1
            FROM public.payment_transactions
            WHERE registration_id = p_registration_id
            AND status = 'success'

        ) THEN

            RAISE EXCEPTION
                'Aucun paiement confirmé.';

        END IF;

    END IF;


    -- Badge eligibility.

    IF p_type = 'badge' THEN

        IF v_event.status NOT IN (
            'published',
            'completed'
        ) THEN

            RAISE EXCEPTION
                'Badge indisponible pour cette manifestation.';

        END IF;

    END IF;


    -- Participation certificate eligibility.

    IF p_type = 'attestation' THEN

        IF v_registration.attended IS DISTINCT FROM true THEN

            RAISE EXCEPTION
                'Votre présence doit être confirmée.';

        END IF;

        IF v_event.end_date IS NULL
           OR v_today <= v_event.end_date THEN

            RAISE EXCEPTION
                'L''attestation sera disponible après la manifestation.';

        END IF;

        IF v_event.status NOT IN (
            'published',
            'completed'
        ) THEN

            RAISE EXCEPTION
                'Attestation indisponible.';

        END IF;

    END IF;


    -- Reuse an existing document instead of generating
    -- duplicate verification codes.

    SELECT *
    INTO v_document
    FROM public.generated_documents
    WHERE registration_id = p_registration_id
    AND type = p_type;


    IF NOT FOUND THEN

        INSERT INTO public.generated_documents (
            type,
            registration_id,
            verification_code
        )
        VALUES (
            p_type,
            p_registration_id,
            gen_random_uuid()::text
        )

        RETURNING *
        INTO v_document;


        -- Record document issuance.

        INSERT INTO public.audit_log (
            actor_id,
            action,
            entity,
            entity_id
        )
        VALUES (
            v_user_id,
            'participation_document_generated',
            'generated_document',
            v_document.id
        );

    END IF;


    -- Return the information required to generate the PDF.

    RETURN jsonb_build_object(

        'document_id', v_document.id,

        'type', v_document.type,

        'verification_code',
            v_document.verification_code,

        'issued_at', v_document.created_at,

        'registration_id', v_registration.id,

        'registration_code',
            CASE
                WHEN p_type = 'badge'
                    THEN v_registration.registration_code
                ELSE NULL
            END,

        'full_name', v_registration.full_name,

        'affiliation', v_registration.affiliation,

        'event_id', v_event.id,

        'event_title', v_event.title,

        'start_date', v_event.start_date,

        'end_date', v_event.end_date,

        'location', v_event.location,

        'category', v_category.category,

        'participation_mode',
            v_registration.participation_mode,

        'amount',
            CASE
                WHEN p_type = 'receipt'
                    THEN v_registration.amount_due
                ELSE NULL
            END,

        'transaction_ref',
            CASE
                WHEN p_type = 'receipt'
                    THEN v_registration.transaction_ref
                ELSE NULL
            END,

        'simulated_payment',
            CASE
                WHEN p_type = 'receipt' THEN true
                ELSE NULL
            END,

        'attended', v_registration.attended

    );

END;
$$;


-- =====================================================
-- 2. GET MY GENERATED DOCUMENTS
-- =====================================================

CREATE OR REPLACE FUNCTION public.my_participation_documents()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$

    SELECT COALESCE(

        jsonb_agg(

            jsonb_build_object(

                'id', d.id,

                'type', d.type,

                'registration_id', r.id,

                'event_id', e.id,

                'event_title', e.title,

                'verification_code',
                    d.verification_code,

                'created_at', d.created_at

            )

            ORDER BY d.created_at DESC

        ),

        '[]'::jsonb

    )

    FROM public.generated_documents d

    JOIN public.registrations r
        ON r.id = d.registration_id

    JOIN public.events e
        ON e.id = r.event_id

    WHERE r.user_id = auth.uid();

$$;


-- =====================================================
-- 3. PUBLIC DOCUMENT VERIFICATION
-- =====================================================

CREATE OR REPLACE FUNCTION public.verify_participation_document(
    p_code text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_result jsonb;

BEGIN

    IF p_code IS NULL
       OR btrim(p_code) = ''
       OR length(p_code) > 200 THEN

        RETURN jsonb_build_object(
            'valid', false,
            'message', 'Code de vérification invalide.'
        );

    END IF;


    SELECT jsonb_build_object(

        'valid', true,

        'type', d.type,

        'full_name', r.full_name,

        'event_title', e.title,

        'start_date', e.start_date,

        'end_date', e.end_date,

        'issued_at', d.created_at,

        'verification_code', d.verification_code,

        'simulated_payment',
            CASE
                WHEN d.type = 'receipt' THEN true
                ELSE NULL
            END,

        'message', 'Document authentique.'

    )

    INTO v_result

    FROM public.generated_documents d

    JOIN public.registrations r
        ON r.id = d.registration_id

    JOIN public.events e
        ON e.id = r.event_id

    WHERE d.verification_code = btrim(p_code)

    AND r.payment_status = 'paid'

    AND (

        (
            d.type = 'receipt'

            AND EXISTS (

                SELECT 1
                FROM public.payment_transactions pt
                WHERE pt.registration_id = r.id
                AND pt.status = 'success'

            )
        )

        OR

        (
            d.type = 'badge'
            AND e.status IN ('published', 'completed')
        )

        OR

        (
            d.type = 'attestation'

            AND r.attended IS TRUE

            AND e.status IN ('published', 'completed')

            AND e.end_date IS NOT NULL

            AND (now() AT TIME ZONE 'Africa/Algiers')::date
                > e.end_date
        )

    );


    IF v_result IS NULL THEN

        RETURN jsonb_build_object(
            'valid', false,
            'message', 'Document introuvable ou non valide.'
        );

    END IF;


    RETURN v_result;

END;
$$;


-- =====================================================
-- 4. FUNCTION PERMISSIONS
-- =====================================================

REVOKE ALL ON FUNCTION
    public.generate_participation_document(uuid, text),
    public.my_participation_documents(),
    public.verify_participation_document(text)
FROM PUBLIC, anon, authenticated;


-- Document generation requires authentication.

GRANT EXECUTE ON FUNCTION
    public.generate_participation_document(uuid, text),
    public.my_participation_documents()
TO authenticated;


-- QR verification is publicly accessible.

GRANT EXECUTE ON FUNCTION
    public.verify_participation_document(text)
TO anon, authenticated;


COMMIT;