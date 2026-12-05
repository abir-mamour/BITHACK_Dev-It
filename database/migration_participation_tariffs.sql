BEGIN;

-- =====================================================
-- 1. GET EVENT REGISTRATION TARIFFS
-- =====================================================

CREATE OR REPLACE FUNCTION public.get_event_tariffs(
    p_event_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN

    IF auth.uid() IS NULL OR NOT EXISTS (
        SELECT 1
        FROM public.events
        WHERE id = p_event_id
        AND organizer_id = auth.uid()
    ) THEN

        RAISE EXCEPTION 'Accès non autorisé.'
        USING ERRCODE = '42501';

    END IF;

    RETURN (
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
        WHERE c.event_id = p_event_id
    );

END;
$$;


-- =====================================================
-- 2. CREATE OR UPDATE A REGISTRATION TARIFF
-- =====================================================

CREATE OR REPLACE FUNCTION public.save_registration_tariff(
    p_event_id uuid,
    p_category text,
    p_mode text,
    p_price numeric,
    p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_event public.events%ROWTYPE;
    v_tariff public.registration_categories%ROWTYPE;
    v_old_price numeric;
    v_user_id uuid := auth.uid();

BEGIN

    IF v_user_id IS NULL THEN

        RAISE EXCEPTION 'Authentification requise.'
        USING ERRCODE = '42501';

    END IF;


    -- Verify event ownership and lock the event.

    SELECT *
    INTO v_event
    FROM public.events
    WHERE id = p_event_id
    AND organizer_id = v_user_id
    FOR UPDATE;

    IF NOT FOUND THEN

        RAISE EXCEPTION 'Manifestation inaccessible.'
        USING ERRCODE = '42501';

    END IF;


    -- Prevent changes after the event starts.

    IF v_event.status = 'completed'
       OR (
           v_event.start_date IS NOT NULL
           AND (now() AT TIME ZONE 'Africa/Algiers')::date
               >= v_event.start_date
       ) THEN

        RAISE EXCEPTION
            'La modification des tarifs est clôturée.';

    END IF;


    -- Validate category.

    IF p_category IS NULL OR p_category NOT IN (
        'presenter',
        'listener',
        'student',
        'invited',
        'volunteer'
    ) THEN

        RAISE EXCEPTION 'Catégorie invalide.';

    END IF;


    -- Validate participation mode.

    IF p_mode IS NULL OR p_mode NOT IN (
        'in_person',
        'online'
    ) THEN

        RAISE EXCEPTION 'Mode de participation invalide.';

    END IF;

    IF v_event.format <> 'hybrid'
       AND v_event.format <> p_mode THEN

        RAISE EXCEPTION
            'Mode incompatible avec la manifestation.';

    END IF;


    -- Validate price.

    IF p_price IS NULL
       OR p_price < 0
       OR p_price > 1000000 THEN

        RAISE EXCEPTION 'Tarif invalide.';

    END IF;

    IF p_category IN ('invited', 'volunteer')
       AND p_price <> 0 THEN

        RAISE EXCEPTION
            'Les invités et bénévoles sont exonérés.';

    END IF;


    -- A reason is required for traceability.

    IF p_reason IS NULL
       OR btrim(p_reason) = '' THEN

        RAISE EXCEPTION
            'Le motif de modification est obligatoire.';

    END IF;


    -- Retrieve the previous price.

    SELECT price
    INTO v_old_price
    FROM public.registration_categories
    WHERE event_id = p_event_id
    AND category = p_category
    AND participation_mode = p_mode;


    -- Create or update the tariff.

    INSERT INTO public.registration_categories (
        event_id,
        category,
        participation_mode,
        price
    )
    VALUES (
        p_event_id,
        p_category,
        p_mode,
        round(p_price, 2)
    )
    ON CONFLICT (
        event_id,
        category,
        participation_mode
    )
    DO UPDATE SET
        price = EXCLUDED.price

    RETURNING *
    INTO v_tariff;


    -- Record the modification.

    INSERT INTO public.registration_tariff_history (
        event_id,
        category_id,
        actor_id,
        previous_price,
        new_price,
        reason
    )
    VALUES (
        p_event_id,
        v_tariff.id,
        v_user_id,
        v_old_price,
        v_tariff.price,
        btrim(p_reason)
    );


    INSERT INTO public.audit_log (
        actor_id,
        action,
        entity,
        entity_id
    )
    VALUES (
        v_user_id,
        'registration_tariff_saved',
        'registration_category',
        v_tariff.id
    );


    RETURN jsonb_build_object(
        'id', v_tariff.id,
        'event_id', v_tariff.event_id,
        'category', v_tariff.category,
        'participation_mode', v_tariff.participation_mode,
        'price', v_tariff.price,
        'message', 'Tarif enregistré.'
    );

END;
$$;


-- =====================================================
-- 3. TARIFF MODIFICATION HISTORY
-- =====================================================

CREATE TABLE IF NOT EXISTS public.registration_tariff_history (

    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    event_id uuid NOT NULL
        REFERENCES public.events(id)
        ON DELETE CASCADE,

    category_id uuid NOT NULL
        REFERENCES public.registration_categories(id)
        ON DELETE CASCADE,

    actor_id uuid
        REFERENCES public.profiles(id)
        ON DELETE SET NULL,

    previous_price numeric,

    new_price numeric NOT NULL
        CHECK (new_price >= 0),

    reason text NOT NULL,

    created_at timestamptz NOT NULL DEFAULT now()

);

ALTER TABLE public.registration_tariff_history
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
    public.registration_tariff_history
FROM PUBLIC, anon, authenticated;


-- =====================================================
-- 4. FUNCTION PERMISSIONS
-- =====================================================

REVOKE ALL ON FUNCTION
    public.get_event_tariffs(uuid)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.get_event_tariffs(uuid)
TO authenticated;


REVOKE ALL ON FUNCTION
    public.save_registration_tariff(
        uuid,
        text,
        text,
        numeric,
        text
    )
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.save_registration_tariff(
        uuid,
        text,
        text,
        numeric,
        text
    )
TO authenticated;

COMMIT;