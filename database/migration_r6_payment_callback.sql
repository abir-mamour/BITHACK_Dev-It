BEGIN;

CREATE TABLE public.cib_payment_callbacks (
    registration_id uuid NOT NULL REFERENCES public.registrations(id) ON DELETE CASCADE,
    attempt_id uuid NOT NULL,
    success boolean NOT NULL,
    result jsonb NOT NULL,
    PRIMARY KEY (registration_id, attempt_id)
);
ALTER TABLE public.cib_payment_callbacks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cib_payment_callbacks FROM PUBLIC, anon, authenticated;

ALTER FUNCTION public.simulate_cib_payment(uuid, boolean) RENAME TO apply_simulated_cib_payment;
REVOKE ALL ON FUNCTION public.apply_simulated_cib_payment(uuid, boolean) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.simulate_cib_payment(
    p_registration_id uuid, p_success boolean, p_attempt_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_result jsonb;
    v_previous public.cib_payment_callbacks%ROWTYPE;
BEGIN
    IF p_attempt_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM public.registrations WHERE id = p_registration_id AND user_id = auth.uid()
        ) THEN
            RAISE EXCEPTION 'Inscription inaccessible.' USING ERRCODE = '42501';
        END IF;

        PERFORM pg_advisory_xact_lock(72614, hashtext(p_registration_id::text || ':' || p_attempt_id::text));
        SELECT * INTO v_previous FROM public.cib_payment_callbacks
        WHERE registration_id = p_registration_id AND attempt_id = p_attempt_id;
        IF FOUND THEN
            IF v_previous.success IS DISTINCT FROM p_success THEN
                RAISE EXCEPTION 'Ce numéro de tentative correspond déjà à un autre résultat.'
                    USING ERRCODE = '23505';
            END IF;
            RETURN v_previous.result;
        END IF;
    END IF;

    v_result := public.apply_simulated_cib_payment(p_registration_id, p_success);

    IF v_result->>'payment_status' = 'failed' THEN
        UPDATE public.registrations
        SET payment_status = 'pending', transaction_ref = NULL
        WHERE id = p_registration_id;
        v_result := v_result || jsonb_build_object('payment_status', 'pending', 'attempt_status', 'failed');
    END IF;

    IF p_attempt_id IS NOT NULL THEN
        INSERT INTO public.cib_payment_callbacks (registration_id, attempt_id, success, result)
        VALUES (p_registration_id, p_attempt_id, p_success, v_result);
    END IF;
    RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.simulate_cib_payment(uuid, boolean, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.simulate_cib_payment(uuid, boolean, uuid) TO authenticated;

COMMIT;
