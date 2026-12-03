-- shared.sql — reconstructed from Supabase CSV exports. Fresh project only.

BEGIN;

SET LOCAL search_path = public, extensions;

CREATE TABLE public.profiles (
    id uuid NOT NULL,
    full_name text NOT NULL,
    email text NOT NULL,
    affiliation text,
    global_role text DEFAULT 'participant'::text NOT NULL,
    is_external boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT profiles_email_key UNIQUE (email),
    CONSTRAINT profiles_global_role_check CHECK ((global_role = ANY (ARRAY['organizer'::text, 'lab_director'::text, 'dean'::text, 'rectorat'::text, 'department'::text, 'ats'::text, 'participant'::text]))),
    CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE,
    CONSTRAINT profiles_pkey PRIMARY KEY (id)
);

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.audit_log (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    actor_id uuid,
    action text NOT NULL,
    entity text NOT NULL,
    entity_id uuid,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT audit_log_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES profiles(id),
    CONSTRAINT audit_log_pkey PRIMARY KEY (id)
);

ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.notifications (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    event_id uuid,
    title text NOT NULL,
    message text NOT NULL,
    is_read boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT notifications_pkey PRIMARY KEY (id),
    CONSTRAINT notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE
);

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_notifications_user ON public.notifications USING btree (user_id);

CREATE OR REPLACE FUNCTION public.current_user_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    SELECT global_role
    FROM public.profiles
    WHERE id = auth.uid()
    LIMIT 1;
$function$;

CREATE POLICY audit_log_read_authorized ON public.audit_log AS PERMISSIVE FOR SELECT TO authenticated
    USING ((current_user_role() = ANY (ARRAY['lab_director'::text, 'dean'::text, 'rectorat'::text])));

CREATE POLICY notif_own ON public.notifications AS PERMISSIVE FOR SELECT TO public
    USING ((user_id = auth.uid()));

CREATE POLICY profiles_own_read ON public.profiles AS PERMISSIVE FOR SELECT TO public
    USING ((id = auth.uid()));

COMMIT;
