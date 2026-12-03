-- submissions.sql — reconstructed from Supabase CSV exports. Fresh project only.

BEGIN;

SET LOCAL search_path = public, extensions;

CREATE TABLE public.submissions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    event_id uuid NOT NULL,
    theme_id uuid,
    title text NOT NULL,
    abstract text NOT NULL,
    keywords text[],
    file_path text NOT NULL,
    status text DEFAULT 'submitted'::text NOT NULL,
    submitted_at timestamp with time zone DEFAULT now(),
    decided_by uuid,
    decided_at timestamp with time zone,
    number integer,
    submitted_by uuid,
    version integer DEFAULT 1 NOT NULL,
    decision text,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT submissions_decided_by_fkey FOREIGN KEY (decided_by) REFERENCES profiles(id),
    CONSTRAINT submissions_decision_check CHECK (((decision IS NULL) OR (decision = ANY (ARRAY['accept'::text, 'reject'::text, 'revision'::text])))),
    CONSTRAINT submissions_event_id_fkey FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
    CONSTRAINT submissions_pkey PRIMARY KEY (id),
    CONSTRAINT submissions_status_check CHECK ((status = ANY (ARRAY['submitted'::text, 'under_review'::text, 'revision_required'::text, 'accepted'::text, 'rejected'::text]))),
    CONSTRAINT submissions_submitted_by_fkey FOREIGN KEY (submitted_by) REFERENCES profiles(id),
    CONSTRAINT submissions_theme_event_fk FOREIGN KEY (theme_id, event_id) REFERENCES themes(id, event_id),
    CONSTRAINT unique_number_per_event UNIQUE (event_id, number)
);

ALTER TABLE public.submissions ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.submission_authors (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    submission_id uuid NOT NULL,
    user_id uuid,
    author_name text NOT NULL,
    email text NOT NULL,
    affiliation text,
    is_corresponding boolean DEFAULT false,
    author_order integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT submission_authors_author_order_check CHECK ((author_order >= 1)),
    CONSTRAINT submission_authors_pkey PRIMARY KEY (id),
    CONSTRAINT submission_authors_submission_id_email_key UNIQUE (submission_id, email),
    CONSTRAINT submission_authors_submission_id_fkey FOREIGN KEY (submission_id) REFERENCES submissions(id) ON DELETE CASCADE,
    CONSTRAINT submission_authors_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id),
    CONSTRAINT unique_author_order UNIQUE (submission_id, author_order)
);

ALTER TABLE public.submission_authors ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_submissions_event ON public.submissions USING btree (event_id);

CREATE INDEX idx_authors_submission ON public.submission_authors USING btree (submission_id);

CREATE OR REPLACE FUNCTION public.set_submission_number()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
  IF NEW.number IS NULL THEN
    PERFORM pg_advisory_xact_lock(hashtext(NEW.event_id::text));
    SELECT COALESCE(MAX(number),0)+1 INTO NEW.number
    FROM submissions WHERE event_id = NEW.event_id;
  END IF;
  RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION public.check_call_deadline()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE v_deadline timestamptz;
BEGIN
  SELECT call_deadline INTO v_deadline FROM events WHERE id = NEW.event_id;
  IF v_deadline IS NOT NULL AND now() > v_deadline THEN
    RAISE EXCEPTION 'Call for papers is closed';
  END IF;
  RETURN NEW;
END $function$;

CREATE TRIGGER trg_submission_number BEFORE INSERT ON public.submissions FOR EACH ROW EXECUTE FUNCTION set_submission_number();

CREATE TRIGGER trg_call_deadline BEFORE INSERT ON public.submissions FOR EACH ROW EXECUTE FUNCTION check_call_deadline();

COMMIT;
