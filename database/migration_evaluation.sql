BEGIN;

-- Calculate the weighted score on the server.
CREATE OR REPLACE FUNCTION public.compute_total_score()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_event uuid;
    v_criterion record;
    v_score numeric;
    v_total numeric := 0;
    v_weight numeric := 0;
    v_count integer := 0;
BEGIN
    SELECT s.event_id INTO v_event
    FROM public.review_assignments ra
    JOIN public.submissions s
        ON s.id = ra.submission_id
    WHERE ra.id = NEW.assignment_id;

    IF v_event IS NULL
       OR jsonb_typeof(NEW.criteria_scores)
          IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Évaluation invalide.';
    END IF;

    FOR v_criterion IN
        SELECT *
        FROM public.evaluation_criteria
        WHERE event_id = v_event
    LOOP
        IF jsonb_typeof(
            NEW.criteria_scores -> v_criterion.id::text
        ) IS DISTINCT FROM 'number' THEN
            RAISE EXCEPTION 'Chaque critère doit être noté.';
        END IF;

        v_score := (
            NEW.criteria_scores ->> v_criterion.id::text
        )::numeric;

        IF v_score < 0
           OR v_score > v_criterion.max_score THEN
            RAISE EXCEPTION 'Note invalide.';
        END IF;

        v_total := v_total +
            (v_score / v_criterion.max_score)
            * v_criterion.weight;

        v_weight := v_weight + v_criterion.weight;
        v_count := v_count + 1;
    END LOOP;

    IF v_count = 0 OR v_count <> (
        SELECT COUNT(*)
        FROM jsonb_object_keys(NEW.criteria_scores)
    ) THEN
        RAISE EXCEPTION 'Critères invalides.';
    END IF;

    NEW.total_score := ROUND(
        v_total / v_weight * 20, 2
    );

    RETURN NEW;
END;
$$;


-- Retrieve the user's committee invitations.
CREATE OR REPLACE FUNCTION public.my_committee_invitations()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT COALESCE(
        jsonb_agg(jsonb_build_object(
            'id', m.id,
            'event_id', m.event_id,
            'event_title', e.title,
            'role', m.role,
            'status', m.invitation_status
        )),
        '[]'::jsonb
    )
    FROM public.event_members m
    JOIN public.events e ON e.id = m.event_id
    WHERE m.user_id = auth.uid()
      AND m.role IN ('president', 'reviewer');
$$;


-- Accept or decline a committee invitation.
CREATE OR REPLACE FUNCTION public.respond_committee_invitation(
    p_member_id uuid,
    p_response text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF p_response IS NULL
       OR p_response NOT IN ('accepted', 'rejected') THEN
        RAISE EXCEPTION 'Réponse invalide.';
    END IF;

    UPDATE public.event_members
    SET invitation_status = p_response
    WHERE id = p_member_id
      AND user_id = auth.uid()
      AND role IN ('president', 'reviewer')
      AND invitation_status = 'pending';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation indisponible.';
    END IF;
END;
$$;


-- Retrieve anonymous assigned submissions.
CREATE OR REPLACE FUNCTION public.my_review_assignments()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'assignment_id', ra.id,
                'number', s.number,
                'event_title', e.title,
                'status', ra.status,
                'due_date', ra.due_date,
                'title', CASE
                    WHEN ra.status IN ('accepted', 'completed')
                    THEN s.title
                    ELSE NULL
                END,
                'total_score', ev.total_score
            )
            ORDER BY ra.assigned_at DESC
        ),
        '[]'::jsonb
    )
    FROM public.review_assignments ra
    JOIN public.submissions s
        ON s.id = ra.submission_id
    JOIN public.events e
        ON e.id = s.event_id
    LEFT JOIN public.evaluations ev
        ON ev.assignment_id = ra.id
    WHERE ra.reviewer_id = auth.uid()
      AND EXISTS (
          SELECT 1
          FROM public.event_members m
          WHERE m.event_id = s.event_id
            AND m.user_id = auth.uid()
            AND m.role = 'reviewer'
            AND m.invitation_status = 'accepted'
      );
$$;


-- Accept or decline an assigned submission.
CREATE OR REPLACE FUNCTION public.respond_review_assignment(
    p_assignment_id uuid,
    p_response text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF p_response IS NULL
       OR p_response NOT IN ('accepted', 'declined') THEN
        RAISE EXCEPTION 'Réponse invalide.';
    END IF;

    UPDATE public.review_assignments ra
    SET status = p_response
    WHERE ra.id = p_assignment_id
      AND ra.reviewer_id = auth.uid()
      AND ra.status = 'pending'
      AND (
          ra.due_date IS NULL
          OR ra.due_date >= now()
      )
      AND EXISTS (
          SELECT 1
          FROM public.submissions s
          JOIN public.event_members m
              ON m.event_id = s.event_id
          WHERE s.id = ra.submission_id
            AND s.status = 'under_review'
            AND m.user_id = auth.uid()
            AND m.role = 'reviewer'
            AND m.invitation_status = 'accepted'
      );

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Attribution indisponible.';
    END IF;
END;
$$;


-- Retrieve a paper without exposing author information.
CREATE OR REPLACE FUNCTION public.get_review_details(
    p_assignment_id uuid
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
    SELECT jsonb_build_object(
        'assignment_id', ra.id,
        'status', ra.status,
        'due_date', ra.due_date,
        'number', s.number,
        'title', s.title,
        'abstract', s.abstract,
        'keywords', s.keywords,
        'criteria', (
            SELECT COALESCE(
                jsonb_agg(jsonb_build_object(
                    'id', c.id,
                    'name', c.name,
                    'description', c.description,
                    'max_score', c.max_score,
                    'weight', c.weight
                ) ORDER BY c.name),
                '[]'::jsonb
            )
            FROM public.evaluation_criteria c
            WHERE c.event_id = s.event_id
        ),
        'evaluation', (
            SELECT to_jsonb(ev)
            FROM public.evaluations ev
            WHERE ev.assignment_id = ra.id
        )
    )
    INTO v_result
    FROM public.review_assignments ra
    JOIN public.submissions s
        ON s.id = ra.submission_id
    WHERE ra.id = p_assignment_id
      AND ra.reviewer_id = auth.uid()
      AND ra.status IN ('accepted', 'completed')
      AND EXISTS (
          SELECT 1
          FROM public.event_members m
          WHERE m.event_id = s.event_id
            AND m.user_id = auth.uid()
            AND m.role = 'reviewer'
            AND m.invitation_status = 'accepted'
      );

    IF v_result IS NULL THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    RETURN v_result;
END;
$$;


-- Submit an evaluation once.
CREATE OR REPLACE FUNCTION public.submit_review(
    p_assignment_id uuid,
    p_scores jsonb,
    p_recommendation text,
    p_author_comment text,
    p_confidential_comment text
)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_assignment record;
    v_submission_id uuid;
    v_submission record;
    v_score numeric;
BEGIN
    IF p_recommendation IS NULL
       OR p_recommendation NOT IN (
           'accept', 'reject', 'revision'
       ) THEN
        RAISE EXCEPTION 'Recommandation invalide.';
    END IF;

    IF length(COALESCE(p_author_comment, '')) > 3000
       OR length(COALESCE(p_confidential_comment, '')) > 2000 THEN
        RAISE EXCEPTION 'Commentaire trop long.';
    END IF;

    SELECT submission_id INTO v_submission_id
    FROM public.review_assignments
    WHERE id = p_assignment_id
      AND reviewer_id = auth.uid();

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    SELECT * INTO v_submission
    FROM public.submissions
    WHERE id = v_submission_id
    FOR UPDATE;

    SELECT * INTO v_assignment
    FROM public.review_assignments
    WHERE id = p_assignment_id
      AND reviewer_id = auth.uid()
    FOR UPDATE;

    IF NOT FOUND
       OR v_assignment.status <> 'accepted'
       OR v_submission.status <> 'under_review' THEN
        RAISE EXCEPTION 'Évaluation indisponible.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.event_members
        WHERE event_id = v_submission.event_id
          AND user_id = auth.uid()
          AND role = 'reviewer'
          AND invitation_status = 'accepted'
    ) THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    IF v_assignment.due_date < now() THEN
        RAISE EXCEPTION 'Délai d’évaluation dépassé.';
    END IF;

    INSERT INTO public.evaluations (
        assignment_id,
        criteria_scores,
        recommendation,
        comments_to_author,
        confidential_comments
    )
    VALUES (
        p_assignment_id,
        p_scores,
        p_recommendation,
        p_author_comment,
        p_confidential_comment
    )
    RETURNING total_score INTO v_score;

    UPDATE public.review_assignments
    SET status = 'completed'
    WHERE id = p_assignment_id;

    RETURN v_score;
END;
$$;


-- Retrieve the president's submissions and evaluations.
CREATE OR REPLACE FUNCTION public.president_submissions()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT COALESCE(
        jsonb_agg(jsonb_build_object(
            'id', s.id,
            'number', s.number,
            'title', s.title,
            'event_id', e.id,
            'event_title', e.title,
            'status', s.status,
            'decision', s.decision,
            'required_reviews', e.reviewers_per_submission,
            'assigned_reviews', (
                SELECT COUNT(*)
                FROM public.review_assignments ra
                WHERE ra.submission_id = s.id
                  AND ra.status <> 'declined'
            ),
            'completed_reviews', (
                SELECT COUNT(*)
                FROM public.review_assignments ra
                JOIN public.evaluations ev
                    ON ev.assignment_id = ra.id
                WHERE ra.submission_id = s.id
                  AND ra.status = 'completed'
            ),
            'average_score', (
                SELECT ROUND(AVG(ev.total_score), 2)
                FROM public.evaluations ev
                JOIN public.review_assignments ra
                    ON ra.id = ev.assignment_id
                WHERE ra.submission_id = s.id
                  AND ra.status = 'completed'
            ),
            'evaluations', (
                SELECT COALESCE(
                    jsonb_agg(jsonb_build_object(
                        'total_score', ev.total_score,
                        'recommendation', ev.recommendation,
                        'comments_to_author', ev.comments_to_author,
                        'confidential_comments', ev.confidential_comments
                    )),
                    '[]'::jsonb
                )
                FROM public.evaluations ev
                JOIN public.review_assignments ra
                    ON ra.id = ev.assignment_id
                WHERE ra.submission_id = s.id
                  AND ra.status = 'completed'
            )
        ) ORDER BY s.submitted_at DESC),
        '[]'::jsonb
    )
    FROM public.submissions s
    JOIN public.events e ON e.id = s.event_id
    WHERE EXISTS (
        SELECT 1
        FROM public.event_members m
        WHERE m.event_id = s.event_id
          AND m.user_id = auth.uid()
          AND m.role = 'president'
          AND m.invitation_status = 'accepted'
    );
$$;


-- Record the final decision.
CREATE OR REPLACE FUNCTION public.decide_submission(
    p_submission_id uuid,
    p_decision text,
    p_comment text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_submission record;
    v_required integer;
    v_completed integer;
    v_status text;
BEGIN
    IF p_decision IS NULL
       OR p_decision NOT IN (
           'accept', 'reject', 'revision'
       ) THEN
        RAISE EXCEPTION 'Décision invalide.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.submissions s
        JOIN public.event_members m
            ON m.event_id = s.event_id
        WHERE s.id = p_submission_id
          AND m.user_id = auth.uid()
          AND m.role = 'president'
          AND m.invitation_status = 'accepted'
    ) THEN
        RAISE EXCEPTION 'Accès non autorisé.';
    END IF;

    SELECT * INTO v_submission
    FROM public.submissions
    WHERE id = p_submission_id
    FOR UPDATE;

    IF NOT FOUND
       OR v_submission.status <> 'under_review' THEN
        RAISE EXCEPTION 'Décision indisponible.';
    END IF;

    SELECT reviewers_per_submission
    INTO v_required
    FROM public.events
    WHERE id = v_submission.event_id;

    SELECT COUNT(*) INTO v_completed
    FROM public.review_assignments ra
    JOIN public.evaluations ev
        ON ev.assignment_id = ra.id
    WHERE ra.submission_id = p_submission_id
      AND ra.status = 'completed'
      AND ev.total_score IS NOT NULL;

    IF v_completed < v_required THEN
        RAISE EXCEPTION 'Évaluations insuffisantes.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.review_assignments
        WHERE submission_id = p_submission_id
          AND status IN ('pending', 'accepted')
    ) THEN
        RAISE EXCEPTION 'Des évaluations sont encore en attente.';
    END IF;

    IF p_decision IN ('reject', 'revision')
       AND NULLIF(trim(p_comment), '') IS NULL THEN
        RAISE EXCEPTION 'Un commentaire est obligatoire.';
    END IF;

    v_status := CASE p_decision
        WHEN 'accept' THEN 'accepted'
        WHEN 'reject' THEN 'rejected'
        ELSE 'revision_required'
    END;

    UPDATE public.submissions
    SET status = v_status,
        decision = p_decision,
        decided_by = auth.uid(),
        decided_at = now()
    WHERE id = p_submission_id;

    INSERT INTO public.notifications (
        user_id,
        event_id,
        title,
        message
    )
    SELECT
        recipients.user_id,
        v_submission.event_id,
        'Décision scientifique',
        CASE p_decision
            WHEN 'accept' THEN 'Communication acceptée.'
            WHEN 'reject' THEN 'Communication refusée.'
            ELSE 'Révision mineure demandée.'
        END || ' ' || COALESCE(p_comment, '')
    FROM (
        SELECT v_submission.submitted_by AS user_id
        UNION
        SELECT user_id
        FROM public.submission_authors
        WHERE submission_id = p_submission_id
    ) recipients
    WHERE recipients.user_id IS NOT NULL;

    INSERT INTO public.audit_log (
        actor_id,
        action,
        entity,
        entity_id
    )
    VALUES (
        auth.uid(),
        'submission_decision_' || p_decision,
        'submissions',
        p_submission_id
    );
END;
$$;


-- Prevent direct writes that bypass the workflow.
REVOKE INSERT, UPDATE, DELETE
ON public.evaluations,
   public.review_assignments,
   public.evaluation_criteria,
   public.submissions,
   public.event_members
FROM PUBLIC, anon, authenticated;


-- Restrict access to evaluation functions.
REVOKE ALL ON FUNCTION
    public.compute_total_score(),
    public.my_committee_invitations(),
    public.respond_committee_invitation(uuid, text),
    public.my_review_assignments(),
    public.respond_review_assignment(uuid, text),
    public.get_review_details(uuid),
    public.submit_review(uuid, jsonb, text, text, text),
    public.president_submissions(),
    public.decide_submission(uuid, text, text)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.my_committee_invitations(),
    public.respond_committee_invitation(uuid, text),
    public.my_review_assignments(),
    public.respond_review_assignment(uuid, text),
    public.get_review_details(uuid),
    public.submit_review(uuid, jsonb, text, text, text),
    public.president_submissions(),
    public.decide_submission(uuid, text, text)
TO authenticated;

COMMIT;