-- evaluation.sql — reconstructed from Supabase CSV exports. Fresh project only.

BEGIN;

SET LOCAL search_path = public, extensions;

CREATE TABLE public.evaluation_criteria (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    event_id uuid NOT NULL,
    name text NOT NULL,
    description text,
    max_score numeric DEFAULT 5 NOT NULL,
    weight numeric DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT evaluation_criteria_event_id_fkey FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
    CONSTRAINT evaluation_criteria_event_id_name_key UNIQUE (event_id, name),
    CONSTRAINT evaluation_criteria_max_score_check CHECK ((max_score > (0)::numeric)),
    CONSTRAINT evaluation_criteria_pkey PRIMARY KEY (id),
    CONSTRAINT evaluation_criteria_weight_check CHECK ((weight > (0)::numeric))
);

ALTER TABLE public.evaluation_criteria ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.review_assignments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    submission_id uuid NOT NULL,
    reviewer_id uuid NOT NULL,
    assigned_by uuid,
    status text DEFAULT 'pending'::text NOT NULL,
    assigned_at timestamp with time zone DEFAULT now(),
    due_date timestamp with time zone,
    last_reminded_at timestamp with time zone,
    CONSTRAINT review_assignments_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES profiles(id),
    CONSTRAINT review_assignments_pkey PRIMARY KEY (id),
    CONSTRAINT review_assignments_reviewer_id_fkey FOREIGN KEY (reviewer_id) REFERENCES profiles(id),
    CONSTRAINT review_assignments_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'declined'::text, 'completed'::text]))),
    CONSTRAINT review_assignments_submission_id_fkey FOREIGN KEY (submission_id) REFERENCES submissions(id) ON DELETE CASCADE,
    CONSTRAINT review_assignments_submission_id_reviewer_id_key UNIQUE (submission_id, reviewer_id)
);

ALTER TABLE public.review_assignments ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.evaluations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    assignment_id uuid NOT NULL,
    criteria_scores jsonb DEFAULT '{}'::jsonb NOT NULL,
    total_score numeric,
    recommendation text,
    comments_to_author text,
    confidential_comments text,
    submitted_at timestamp with time zone DEFAULT now(),
    CONSTRAINT evaluations_assignment_id_fkey FOREIGN KEY (assignment_id) REFERENCES review_assignments(id) ON DELETE CASCADE,
    CONSTRAINT evaluations_assignment_id_key UNIQUE (assignment_id),
    CONSTRAINT evaluations_pkey PRIMARY KEY (id),
    CONSTRAINT evaluations_recommendation_check CHECK ((recommendation = ANY (ARRAY['accept'::text, 'reject'::text, 'revision'::text]))),
    CONSTRAINT evaluations_total_score_check CHECK (((total_score IS NULL) OR (total_score >= (0)::numeric)))
);

ALTER TABLE public.evaluations ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_assignments_submission ON public.review_assignments USING btree (submission_id);

CREATE INDEX idx_assignments_reviewer ON public.review_assignments USING btree (reviewer_id);

CREATE INDEX idx_criteria_event ON public.evaluation_criteria USING btree (event_id);

CREATE OR REPLACE FUNCTION public.compute_total_score()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE
  v_event uuid;
  v_unknown int; v_missing int; v_invalid int;
BEGIN
  SELECT s.event_id INTO v_event
  FROM review_assignments ra
  JOIN submissions s ON s.id = ra.submission_id
  WHERE ra.id = NEW.assignment_id;

  -- 1) مفاتيح ما كاينش critère بهاد الـ id
  SELECT COUNT(*) INTO v_unknown
  FROM jsonb_object_keys(NEW.criteria_scores) AS k(key)
  WHERE NOT EXISTS (SELECT 1 FROM evaluation_criteria c
                    WHERE c.event_id = v_event AND c.id::text = k.key);

  -- 2) critère ناقص (ما تنقطش)
  SELECT COUNT(*) INTO v_missing
  FROM evaluation_criteria c
  WHERE c.event_id = v_event
    AND NOT jsonb_exists(NEW.criteria_scores, c.id::text);

  -- 3) نقطة خارج 0..max_score
  SELECT COUNT(*) INTO v_invalid
  FROM jsonb_each_text(NEW.criteria_scores) cs
  JOIN evaluation_criteria c ON c.id::text = cs.key
  WHERE cs.value::numeric < 0 OR cs.value::numeric > c.max_score;

  IF v_unknown > 0 OR v_missing > 0 OR v_invalid > 0 THEN
    RAISE EXCEPTION 'Invalid criteria_scores (unknown=%, missing=%, out_of_range=%)',
      v_unknown, v_missing, v_invalid;
  END IF;

  -- النقطة العامة على 20، موزونة
  SELECT ROUND(SUM(cs.value::numeric / c.max_score * c.weight)
               / NULLIF(SUM(c.weight), 0) * 20, 2)
  INTO NEW.total_score
  FROM jsonb_each_text(NEW.criteria_scores) cs
  JOIN evaluation_criteria c ON c.id::text = cs.key;

  RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION public.can_read_submission_authors(p_submission_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    SELECT EXISTS (
        SELECT 1
        FROM public.submissions s
        JOIN public.events e ON e.id = s.event_id
        WHERE s.id = p_submission_id
        AND (
            e.organizer_id = auth.uid()
            OR public.current_user_role() = 'lab_director'
            OR EXISTS (
                SELECT 1
                FROM public.event_members em
                WHERE em.event_id = e.id
                AND em.user_id = auth.uid()
                AND em.role = 'president'
                AND em.invitation_status = 'accepted'
            )
        )
    );
$function$;

CREATE OR REPLACE FUNCTION public.get_submission_for_review(p_submission_id uuid)
 RETURNS TABLE(id uuid, event_id uuid, theme_id uuid, title text, abstract text, keywords text[], status text, number integer, version integer, submitted_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    SELECT
        s.id,
        s.event_id,
        s.theme_id,
        s.title,
        s.abstract,
        s.keywords,
        s.status,
        s.number,
        s.version,
        s.submitted_at
    FROM public.submissions s
    WHERE s.id = p_submission_id
    AND EXISTS (
        SELECT 1
        FROM public.review_assignments ra
        WHERE ra.submission_id = s.id
        AND ra.reviewer_id = auth.uid()
        AND ra.status IN ('accepted', 'completed')
    );
$function$;

CREATE OR REPLACE FUNCTION public.complete_review_assignment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    UPDATE public.review_assignments
    SET status = 'completed'
    WHERE id = NEW.assignment_id
      AND status = 'accepted';

    RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.assign_reviewers(p_submission_id uuid, p_n integer DEFAULT NULL::integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_event uuid; v_n int; v_due timestamptz; v_count int;
BEGIN
  SELECT event_id INTO v_event FROM submissions WHERE id = p_submission_id;
  SELECT COALESCE(p_n, reviewers_per_submission, 2), review_deadline
    INTO v_n, v_due FROM events WHERE id = v_event;

  INSERT INTO review_assignments (submission_id, reviewer_id, status, due_date)
  SELECT p_submission_id, m.user_id, 'pending', v_due
  FROM event_members m
  JOIN profiles p ON p.id = m.user_id
  WHERE m.event_id = v_event
    AND m.role = 'reviewer'
    AND NOT EXISTS (            -- نفس المؤسسة أو هو المؤلف
      SELECT 1 FROM submission_authors sa
      WHERE sa.submission_id = p_submission_id
        AND (sa.user_id = m.user_id
             OR lower(sa.email) = lower(p.email)
             OR lower(trim(sa.affiliation)) = lower(trim(p.affiliation))))
    AND NOT EXISTS (            -- ما تعيّنش جوج مرات
      SELECT 1 FROM review_assignments ra
      WHERE ra.submission_id = p_submission_id AND ra.reviewer_id = m.user_id)
  ORDER BY (                    -- توازن الحمل
      SELECT COUNT(*) FROM review_assignments ra2
      JOIN submissions s2 ON s2.id = ra2.submission_id
      WHERE ra2.reviewer_id = m.user_id AND s2.event_id = v_event), random()
  LIMIT v_n;

  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count > 0 THEN
    UPDATE submissions SET status = 'under_review' WHERE id = p_submission_id;
  END IF;
  RETURN v_count;   -- إيلا v_count < v_n، التطبيق يعطي تنبيه
END $function$;

CREATE TRIGGER trg_total_score BEFORE INSERT OR UPDATE ON public.evaluations FOR EACH ROW EXECUTE FUNCTION compute_total_score();

CREATE TRIGGER trg_complete_review_assignment AFTER INSERT ON public.evaluations FOR EACH ROW EXECUTE FUNCTION complete_review_assignment();

CREATE VIEW public.evaluations_for_authors WITH (security_barrier=true) AS
SELECT s.id AS submission_id,
    ('Reviewer '::text || row_number() OVER (PARTITION BY s.id ORDER BY e.submitted_at)) AS reviewer_label,
    e.recommendation,
    e.total_score,
    e.comments_to_author
   FROM ((submissions s
     JOIN review_assignments ra ON ((ra.submission_id = s.id)))
     JOIN evaluations e ON ((e.assignment_id = ra.id)))
  WHERE ((s.decision IS NOT NULL) AND ((s.submitted_by = auth.uid()) OR (EXISTS ( SELECT 1
           FROM submission_authors sa
          WHERE ((sa.submission_id = s.id) AND (sa.user_id = auth.uid()))))));

CREATE VIEW public.submissions_for_reviewers WITH (security_barrier=true) AS
SELECT s.id,
    s.event_id,
    s.theme_id,
    s.number,
    s.title,
    s.abstract,
    s.keywords,
    NULL::text AS file_path,
    ra.id AS assignment_id,
    ra.status AS assignment_status,
    ra.due_date
   FROM (submissions s
     JOIN review_assignments ra ON ((ra.submission_id = s.id)))
  WHERE ((ra.reviewer_id = auth.uid()) AND (ra.status = ANY (ARRAY['accepted'::text, 'completed'::text])));

CREATE POLICY evaluation_criteria_read_authorized ON public.evaluation_criteria AS PERMISSIVE FOR SELECT TO authenticated
    USING ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = evaluation_criteria.event_id) AND ((e.organizer_id = auth.uid()) OR (current_user_role() = 'lab_director'::text) OR (EXISTS ( SELECT 1
           FROM event_members em
          WHERE ((em.event_id = e.id) AND (em.user_id = auth.uid()) AND (em.role = 'president'::text) AND (em.invitation_status = 'accepted'::text)))) OR (EXISTS ( SELECT 1
           FROM (submissions s
             JOIN review_assignments ra ON ((ra.submission_id = s.id)))
          WHERE ((s.event_id = e.id) AND (ra.reviewer_id = auth.uid()) AND (ra.status = ANY (ARRAY['accepted'::text, 'completed'::text]))))))))));

CREATE POLICY evaluations_read_authorized ON public.evaluations AS PERMISSIVE FOR SELECT TO authenticated
    USING (((EXISTS ( SELECT 1
   FROM review_assignments ra
  WHERE ((ra.id = evaluations.assignment_id) AND (ra.reviewer_id = ( SELECT auth.uid() AS uid))))) OR (EXISTS ( SELECT 1
   FROM ((review_assignments ra
     JOIN submissions s ON ((s.id = ra.submission_id)))
     JOIN events e ON ((e.id = s.event_id)))
  WHERE ((ra.id = evaluations.assignment_id) AND ((e.organizer_id = ( SELECT auth.uid() AS uid)) OR (current_user_role() = 'lab_director'::text) OR (EXISTS ( SELECT 1
           FROM event_members em
          WHERE ((em.event_id = e.id) AND (em.user_id = ( SELECT auth.uid() AS uid)) AND (em.role = 'president'::text) AND (em.invitation_status = 'accepted'::text))))))))));

CREATE POLICY evaluations_reviewer_insert ON public.evaluations AS PERMISSIVE FOR INSERT TO authenticated
    WITH CHECK ((EXISTS ( SELECT 1
   FROM review_assignments ra
  WHERE ((ra.id = evaluations.assignment_id) AND (ra.reviewer_id = ( SELECT auth.uid() AS uid)) AND (ra.status = 'accepted'::text)))));

CREATE POLICY review_assignments_read_authorized ON public.review_assignments AS PERMISSIVE FOR SELECT TO authenticated
    USING (((reviewer_id = ( SELECT auth.uid() AS uid)) OR (assigned_by = ( SELECT auth.uid() AS uid)) OR (EXISTS ( SELECT 1
   FROM (submissions s
     JOIN events e ON ((e.id = s.event_id)))
  WHERE ((s.id = review_assignments.submission_id) AND ((e.organizer_id = ( SELECT auth.uid() AS uid)) OR (current_user_role() = 'lab_director'::text)))))));

CREATE POLICY submission_authors_read_authorized ON public.submission_authors AS PERMISSIVE FOR SELECT TO authenticated
    USING (((user_id = auth.uid()) OR can_read_submission_authors(submission_id)));

CREATE POLICY submissions_read_authorized ON public.submissions AS PERMISSIVE FOR SELECT TO authenticated
    USING (((submitted_by = auth.uid()) OR (EXISTS ( SELECT 1
   FROM submission_authors sa
  WHERE ((sa.submission_id = submissions.id) AND (sa.user_id = auth.uid())))) OR (EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = submissions.event_id) AND ((e.organizer_id = auth.uid()) OR (current_user_role() = 'lab_director'::text))))) OR (EXISTS ( SELECT 1
   FROM event_members em
  WHERE ((em.event_id = submissions.event_id) AND (em.user_id = auth.uid()) AND (em.role = 'president'::text) AND (em.invitation_status = 'accepted'::text))))));

COMMIT;
