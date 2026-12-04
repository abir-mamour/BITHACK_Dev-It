BEGIN;

ALTER TABLE public.submissions
    ADD COLUMN language text CHECK (language IN ('ar', 'fr', 'en')),
    ADD COLUMN presentation_format text CHECK (presentation_format IN ('oral', 'poster')),
    ADD COLUMN accepted_format text CHECK (accepted_format IN ('oral', 'poster')),
    ADD COLUMN decision_comment text;

ALTER FUNCTION public.create_submission(uuid, uuid, text, text, text[], text, jsonb)
    RENAME TO create_submission_record;

REVOKE ALL ON FUNCTION public.create_submission_record(uuid, uuid, text, text, text[], text, jsonb)
    FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.create_submission(
    p_event_id uuid,
    p_theme_id uuid,
    p_title text,
    p_abstract text,
    p_keywords text[],
    p_file_path text,
    p_authors jsonb,
    p_language text DEFAULT NULL,
    p_presentation_format text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user uuid := auth.uid();
    v_submission jsonb;
BEGIN
    IF v_user IS NULL THEN
        RAISE EXCEPTION 'Authentification requise.';
    END IF;

    IF cardinality(regexp_split_to_array(
        regexp_replace(p_abstract, '^[[:space:]]+|[[:space:]]+$', '', 'g'),
        '[[:space:]]+'
    )) > 300 THEN
        RAISE EXCEPTION 'Le résumé ne doit pas dépasser 300 mots.';
    END IF;

    IF p_language NOT IN ('ar', 'fr', 'en')
       OR p_presentation_format NOT IN ('oral', 'poster') THEN
        RAISE EXCEPTION 'Langue ou format de présentation invalide.';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtext(p_event_id::text), hashtext(v_user::text));

    IF (
        SELECT count(*)
        FROM public.submissions
        WHERE event_id = p_event_id AND submitted_by = v_user
    ) >= 3 THEN
        RAISE EXCEPTION 'Trois communications au maximum par auteur principal et par manifestation.';
    END IF;

    v_submission := public.create_submission_record(
        p_event_id, p_theme_id, p_title, p_abstract, p_keywords, p_file_path, p_authors
    );

    UPDATE public.submissions
    SET language = p_language, presentation_format = p_presentation_format
    WHERE id = (v_submission->>'id')::uuid;

    UPDATE public.submission_authors a
    SET user_id = p.id
    FROM public.profiles p
    WHERE a.submission_id = (v_submission->>'id')::uuid AND a.user_id IS NULL
      AND lower(a.email) = lower(p.email);

    RETURN v_submission;
END;
$$;

REVOKE ALL ON FUNCTION public.create_submission(uuid, uuid, text, text, text[], text, jsonb, text, text)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_submission(uuid, uuid, text, text, text[], text, jsonb, text, text)
    TO authenticated;

ALTER FUNCTION public.decide_submission(uuid, text, text) RENAME TO decide_submission_record;
REVOKE ALL ON FUNCTION public.decide_submission_record(uuid, text, text) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.decide_submission(
    p_submission_id uuid, p_decision text, p_comment text, p_accepted_format text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    IF p_accepted_format IS NOT NULL AND (
        p_accepted_format NOT IN ('oral', 'poster') OR p_decision IS DISTINCT FROM 'accept'
    ) THEN
        RAISE EXCEPTION 'Format de décision invalide.';
    END IF;
    PERFORM public.decide_submission_record(p_submission_id, p_decision, p_comment);
    UPDATE public.submissions
    SET accepted_format = CASE WHEN p_decision = 'accept'
            THEN coalesce(p_accepted_format, presentation_format) END,
        decision_comment = nullif(trim(p_comment), '')
    WHERE id = p_submission_id;
END;
$$;

CREATE FUNCTION public.get_author_decision_report(p_submission_id uuid)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT jsonb_build_object(
        'decision', s.decision,
        'accepted_format', coalesce(s.accepted_format, s.presentation_format),
        'comment', s.decision_comment,
        'reviews', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'recommendation', ev.recommendation, 'comment', ev.comments_to_author,
                'score', ev.total_score
            ) ORDER BY ra.id)
            FROM public.review_assignments ra
            JOIN public.evaluations ev ON ev.assignment_id = ra.id
            WHERE ra.submission_id = s.id AND ra.status = 'completed'
        ), '[]'::jsonb)
    )
    FROM public.submissions s
    WHERE s.id = p_submission_id AND s.decision IS NOT NULL
      AND (s.submitted_by = auth.uid() OR EXISTS (
          SELECT 1 FROM public.submission_authors a
          WHERE a.submission_id = s.id AND a.user_id = auth.uid()
      ));
$$;

REVOKE ALL ON FUNCTION public.decide_submission(uuid, text, text, text),
    public.get_author_decision_report(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.decide_submission(uuid, text, text, text),
    public.get_author_decision_report(uuid) TO authenticated;

COMMIT;
