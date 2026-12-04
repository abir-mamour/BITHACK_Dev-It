BEGIN;

CREATE OR REPLACE FUNCTION public.event_validation_circuit(
    p_entity_type text,
    p_scope text
)
RETURNS text[]
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
    v_circuit text[] := ARRAY[]::text[];
BEGIN
    IF p_scope IS NULL OR p_scope NOT IN (
        'local', 'national', 'international'
    ) THEN
        RAISE EXCEPTION 'Portée invalide.';
    END IF;

    CASE p_entity_type
        WHEN 'department' THEN
            v_circuit := ARRAY['N1', 'N2'];

        WHEN 'laboratory' THEN
            v_circuit := ARRAY['N4', 'N2'];

        WHEN 'faculty' THEN
            v_circuit := ARRAY['N2'];

        WHEN 'rectorat' THEN
            RETURN ARRAY['N3'];

        ELSE
            RAISE EXCEPTION 'Entité organisatrice invalide.';
    END CASE;

    IF p_scope IN ('national', 'international') THEN
        v_circuit := array_append(v_circuit, 'N3');
    END IF;

    RETURN v_circuit;
END;
$$;

REVOKE ALL ON FUNCTION
    public.event_validation_circuit(text, text)
FROM PUBLIC, anon, authenticated;

COMMIT;