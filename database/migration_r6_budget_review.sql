BEGIN;

-- The optimizer reads the submitted dossier. Historical figures stay within its
-- organizing entity or faculty, even when the requester is a rector.
CREATE OR REPLACE FUNCTION public.review_event_budget_items(p_event_id uuid, p_budget_items jsonb)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event public.events%ROWTYPE;
    v_faculty uuid;
    v_entity uuid;
    v_items jsonb;
BEGIN
    SELECT * INTO v_event FROM public.events WHERE id = p_event_id;
    IF NOT FOUND OR v_event.status NOT IN ('pending_N2', 'pending_N3')
        OR NOT public.can_validate_event(p_event_id, auth.uid(), replace(v_event.status, 'pending_', '')) THEN
        RAISE EXCEPTION 'Comparaison réservée au validateur du dossier en cours.' USING ERRCODE = '42501';
    END IF;

    SELECT id, faculty_id INTO v_entity, v_faculty
    FROM public.organizing_entities WHERE id = v_event.organizing_entity_id;
    v_items := coalesce(p_budget_items, v_event.budget_items);
    IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'Le dossier ne contient aucun budget détaillé.';
    END IF;
    IF v_event.format <> 'online' AND (v_event.capacity IS NULL OR v_event.capacity < 1) THEN
        RAISE EXCEPTION 'La capacité du dossier est nécessaire pour comparer les budgets.';
    END IF;

    IF jsonb_array_length(v_items) NOT BETWEEN 1 AND 50 OR EXISTS (
        SELECT 1 FROM jsonb_array_elements(v_items) item
        WHERE jsonb_typeof(item->'label') IS DISTINCT FROM 'string'
          OR length(trim(item->>'label')) NOT BETWEEN 1 AND 150
          OR jsonb_typeof(item->'amount') IS DISTINCT FROM 'number'
          OR coalesce(item->>'policy', 'essential') NOT IN ('essential', 'comparable', 'optional')
    ) THEN
        RAISE EXCEPTION 'Renseignez chaque poste budgétaire avant l’optimisation.';
    END IF;
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(v_items) item
        WHERE (item->>'amount')::numeric NOT BETWEEN 0 AND 999999999
           OR round((item->>'amount')::numeric, 2) <> (item->>'amount')::numeric
    ) THEN
        RAISE EXCEPTION 'Montant budgétaire invalide.';
    END IF;

    RETURN (
        WITH history AS (
            SELECT e.id, e.budget_items
            FROM public.events e
            JOIN public.organizing_entities oe ON oe.id = e.organizing_entity_id
            WHERE (oe.id = v_entity OR (v_faculty IS NOT NULL AND oe.faculty_id = v_faculty))
              AND e.id IS DISTINCT FROM p_event_id
              AND e.status IN ('published', 'completed')
              AND e.end_date < (now() AT TIME ZONE 'Africa/Algiers')::date
              AND e.type = v_event.type AND e.scope = v_event.scope AND e.format = v_event.format
              AND e.end_date - e.start_date = v_event.end_date - v_event.start_date
              AND (v_event.format = 'online' OR e.capacity BETWEEN v_event.capacity * 0.75 AND v_event.capacity * 1.25)
              AND jsonb_array_length(e.budget_items) > 0
        ), input AS (
            SELECT value, ordinality AS item_number, NULL::uuid AS source_event FROM jsonb_array_elements(v_items) WITH ORDINALITY
            UNION ALL
            SELECT item.value, NULL::bigint, h.id FROM history h
            CROSS JOIN LATERAL jsonb_array_elements(h.budget_items) AS item(value)
            WHERE jsonb_typeof(item.value->'label') = 'string'
              AND jsonb_typeof(item.value->'amount') = 'number'
        ), normalized AS (
            SELECT item_number, source_event, trim(value->>'label') AS label,
                regexp_replace(translate(lower(trim(value->>'label')), 'àâäéèêëîïôöùûüç', 'aaaeeeeiioouuuc'),
                    '[[:space:]]+', ' ', 'g') AS match_key,
                (value->>'amount')::numeric AS amount,
                coalesce(value->>'policy', 'essential') AS policy
            FROM input
        ), historical_lines AS (
            SELECT source_event, match_key, sum(amount) AS total FROM normalized
            WHERE source_event IS NOT NULL AND amount > 0 GROUP BY source_event, match_key
        ), benchmarks AS (
            SELECT match_key, count(*) AS samples,
                round((percentile_cont(0.5) WITHIN GROUP (ORDER BY total))::numeric, 2) AS median
            FROM historical_lines GROUP BY match_key HAVING count(*) >= 3
        ), proposed AS (
            SELECT n.*, b.samples, b.median, count(*) OVER (PARTITION BY n.match_key) AS occurrences
            FROM normalized n LEFT JOIN benchmarks b USING (match_key)
            WHERE n.source_event IS NULL
        ), results AS (
            SELECT item_number, label, policy, amount,
                CASE WHEN policy = 'optional' THEN 0
                     WHEN policy = 'comparable' AND occurrences = 1 AND median < amount THEN median
                     ELSE amount END AS optimized_amount,
                samples, median,
                CASE WHEN policy = 'optional' AND amount > 0 THEN 'exclude'
                     WHEN policy = 'comparable' AND occurrences = 1 AND median < amount THEN 'compare'
                     ELSE 'keep' END AS recommendation
            FROM proposed
        )
        SELECT jsonb_build_object(
            'past_events', (SELECT count(*) FROM history),
            'items', jsonb_agg(to_jsonb(r) ORDER BY r.item_number),
            'original', sum(amount), 'optimized', sum(optimized_amount),
            'saving', sum(amount - optimized_amount),
            'saving_percent', coalesce(round(100 * sum(amount - optimized_amount) / nullif(sum(amount), 0), 1), 0)
        ) FROM results r
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.review_event_budget(p_event_id uuid)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
    SELECT public.review_event_budget_items(p_event_id, NULL);
$$;

REVOKE ALL ON FUNCTION public.optimize_event_budget(text,text,text,integer,integer,jsonb,uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.review_event_budget_items(uuid,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.review_event_budget_items(uuid,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.review_event_budget(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.review_event_budget(uuid) TO authenticated;

-- The organizer summary exposes only the final allocation from a completed circuit.
CREATE OR REPLACE FUNCTION public.list_own_final_event_budgets()
RETURNS TABLE (event_id uuid, amount numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT e.id, v.resources_allocated
    FROM public.events e
    JOIN LATERAL (
        SELECT validation.resources_allocated
        FROM public.event_validations validation
        WHERE validation.event_id = e.id
          AND validation.decision = 'approved'
          AND validation.resources_allocated IS NOT NULL
          AND nullif(trim(validation.budget_code), '') IS NOT NULL
          AND (e.budget_code IS NULL OR validation.budget_code = e.budget_code)
        ORDER BY array_position(ARRAY['N3', 'N2', 'N4', 'N1'], validation.level)
        LIMIT 1
    ) v ON true
    WHERE e.organizer_id = auth.uid()
      AND e.status IN ('published', 'completed');
$$;

REVOKE ALL ON FUNCTION public.list_own_final_event_budgets() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.list_own_final_event_budgets() TO authenticated;

COMMIT;
