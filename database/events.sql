-- events.sql — reconstructed from Supabase CSV exports. Fresh project only.

BEGIN;

SET LOCAL search_path = public, extensions;

CREATE TABLE public.events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    type text NOT NULL,
    title text NOT NULL,
    organizer_id uuid NOT NULL,
    entity text,
    start_date date NOT NULL,
    end_date date NOT NULL,
    location text NOT NULL,
    objectives text,
    budget_forecast numeric,
    budget_code text,
    status text DEFAULT 'draft'::text NOT NULL,
    call_deadline date,
    review_deadline date,
    reviewers_per_submission integer DEFAULT 2 NOT NULL,
    slug text,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT events_check CHECK ((end_date >= start_date)),
    CONSTRAINT events_organizer_id_fkey FOREIGN KEY (organizer_id) REFERENCES profiles(id),
    CONSTRAINT events_pkey PRIMARY KEY (id),
    CONSTRAINT events_reviewers_per_submission_check CHECK ((reviewers_per_submission >= 1)),
    CONSTRAINT events_slug_key UNIQUE (slug),
    CONSTRAINT events_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'pending_N2'::text, 'pending_N3'::text, 'published'::text, 'rejected'::text, 'completed'::text]))),
    CONSTRAINT events_type_check CHECK ((type = ANY (ARRAY['national_conference'::text, 'international_conference'::text, 'study_day'::text, 'workshop'::text, 'seminar'::text])))
);

ALTER TABLE public.events ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.event_validations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    event_id uuid NOT NULL,
    level text NOT NULL,
    decision text DEFAULT 'pending'::text NOT NULL,
    opinion text,
    resources_allocated numeric,
    budget_code text,
    decided_by uuid,
    decided_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT event_validations_decided_by_fkey FOREIGN KEY (decided_by) REFERENCES profiles(id),
    CONSTRAINT event_validations_decision_check CHECK ((decision = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text]))),
    CONSTRAINT event_validations_event_id_fkey FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
    CONSTRAINT event_validations_event_id_level_key UNIQUE (event_id, level),
    CONSTRAINT event_validations_level_check CHECK ((level = ANY (ARRAY['N2'::text, 'N3'::text]))),
    CONSTRAINT event_validations_pkey PRIMARY KEY (id)
);

ALTER TABLE public.event_validations ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.event_members (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    event_id uuid NOT NULL,
    user_id uuid,
    role text NOT NULL,
    is_external boolean DEFAULT false,
    affiliation text,
    invitation_status text DEFAULT 'pending'::text,
    created_at timestamp with time zone DEFAULT now(),
    member_name text,
    member_email text,
    CONSTRAINT event_members_event_id_fkey FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
    CONSTRAINT event_members_event_id_user_id_role_key UNIQUE (event_id, user_id, role),
    CONSTRAINT event_members_invitation_status_check CHECK ((invitation_status = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text]))),
    CONSTRAINT event_members_pkey PRIMARY KEY (id),
    CONSTRAINT event_members_role_check CHECK ((role = ANY (ARRAY['president'::text, 'reviewer'::text, 'author'::text]))),
    CONSTRAINT event_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE
);

ALTER TABLE public.event_members ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.themes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    event_id uuid NOT NULL,
    title text NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT themes_event_id_fkey FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
    CONSTRAINT themes_id_event_unique UNIQUE (id, event_id),
    CONSTRAINT themes_pkey PRIMARY KEY (id),
    CONSTRAINT unique_theme_per_event UNIQUE (event_id, title),
    CONSTRAINT unique_themes_id_event UNIQUE (id, event_id)
);

ALTER TABLE public.themes ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_events_organizer ON public.events USING btree (organizer_id);

CREATE INDEX idx_validations_event ON public.event_validations USING btree (event_id);

CREATE INDEX idx_themes_event ON public.themes USING btree (event_id);

CREATE INDEX idx_members_event ON public.event_members USING btree (event_id);

CREATE UNIQUE INDEX event_members_external_unique ON public.event_members USING btree (event_id, lower(member_email), role) WHERE (member_email IS NOT NULL);

CREATE INDEX idx_members_event_role ON public.event_members USING btree (event_id, role);

ALTER TABLE public.notifications ADD CONSTRAINT notifications_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(id) ON DELETE CASCADE;

CREATE OR REPLACE FUNCTION public.link_member_on_profile()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update event_members
     set user_id = new.id
   where user_id is null
     and lower(member_email) = lower(new.email);
  return new;
end $function$;

CREATE TRIGGER trg_link_member AFTER INSERT ON public.profiles FOR EACH ROW EXECUTE FUNCTION link_member_on_profile();

CREATE POLICY event_members_read_managed_event ON public.event_members AS PERMISSIVE FOR SELECT TO authenticated
    USING ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = event_members.event_id) AND ((e.organizer_id = ( SELECT auth.uid() AS uid)) OR (current_user_role() = 'lab_director'::text))))));

CREATE POLICY event_members_insert_managed ON public.event_members AS PERMISSIVE FOR INSERT TO authenticated
    WITH CHECK ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = event_members.event_id) AND ((e.organizer_id = ( SELECT auth.uid() AS uid)) OR (current_user_role() = 'lab_director'::text))))));

CREATE POLICY event_members_update_managed ON public.event_members AS PERMISSIVE FOR UPDATE TO authenticated
    USING ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = event_members.event_id) AND ((e.organizer_id = ( SELECT auth.uid() AS uid)) OR (current_user_role() = 'lab_director'::text))))))
    WITH CHECK ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = event_members.event_id) AND ((e.organizer_id = ( SELECT auth.uid() AS uid)) OR (current_user_role() = 'lab_director'::text))))));

CREATE POLICY event_members_delete_managed ON public.event_members AS PERMISSIVE FOR DELETE TO authenticated
    USING ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = event_members.event_id) AND ((e.organizer_id = ( SELECT auth.uid() AS uid)) OR (current_user_role() = 'lab_director'::text))))));

CREATE POLICY event_members_read_own ON public.event_members AS PERMISSIVE FOR SELECT TO authenticated
    USING (((user_id = ( SELECT auth.uid() AS uid)) OR (lower(member_email) = lower(COALESCE((auth.jwt() ->> 'email'::text), ''::text)))));

CREATE POLICY validations_read_authorized ON public.event_validations AS PERMISSIVE FOR SELECT TO authenticated
    USING (((current_user_role() = ANY (ARRAY['lab_director'::text, 'dean'::text, 'rectorat'::text])) OR (EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = event_validations.event_id) AND (e.organizer_id = ( SELECT auth.uid() AS uid)))))));

CREATE POLICY events_public_read ON public.events AS PERMISSIVE FOR SELECT TO public
    USING ((status = 'published'::text));

CREATE POLICY events_private_read ON public.events AS PERMISSIVE FOR SELECT TO authenticated
    USING (((organizer_id = ( SELECT auth.uid() AS uid)) OR (current_user_role() = ANY (ARRAY['lab_director'::text, 'dean'::text, 'rectorat'::text, 'department'::text]))));

CREATE POLICY events_create_draft ON public.events AS PERMISSIVE FOR INSERT TO authenticated
    WITH CHECK (((organizer_id = ( SELECT auth.uid() AS uid)) AND (current_user_role() = ANY (ARRAY['organizer'::text, 'lab_director'::text])) AND (status = 'draft'::text)));

CREATE POLICY events_update_own_draft ON public.events AS PERMISSIVE FOR UPDATE TO authenticated
    USING (((organizer_id = ( SELECT auth.uid() AS uid)) AND (status = 'draft'::text)))
    WITH CHECK (((organizer_id = ( SELECT auth.uid() AS uid)) AND (status = 'draft'::text)));

CREATE POLICY themes_read_managed_event ON public.themes AS PERMISSIVE FOR SELECT TO authenticated
    USING ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = themes.event_id) AND ((e.organizer_id = auth.uid()) OR (current_user_role() = 'lab_director'::text))))));

CREATE POLICY themes_public_read ON public.themes AS PERMISSIVE FOR SELECT TO public
    USING ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = themes.event_id) AND (e.status = 'published'::text)))));

COMMIT;
