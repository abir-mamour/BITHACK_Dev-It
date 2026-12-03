-- participation.sql — reconstructed from Supabase CSV exports. Fresh project only.

BEGIN;

SET LOCAL search_path = public, extensions;

CREATE TABLE public.registration_categories (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    event_id uuid NOT NULL,
    category text NOT NULL,
    price numeric DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT registration_categories_category_check CHECK ((category = ANY (ARRAY['presenter'::text, 'listener'::text, 'student'::text]))),
    CONSTRAINT registration_categories_event_id_category_key UNIQUE (event_id, category),
    CONSTRAINT registration_categories_event_id_fkey FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
    CONSTRAINT registration_categories_pkey PRIMARY KEY (id),
    CONSTRAINT registration_categories_price_check CHECK ((price >= (0)::numeric))
);

ALTER TABLE public.registration_categories ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.registrations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    event_id uuid NOT NULL,
    full_name text NOT NULL,
    email text NOT NULL,
    category_id uuid NOT NULL,
    payment_status text DEFAULT 'pending'::text NOT NULL,
    transaction_ref text,
    attended boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT registrations_category_id_fkey FOREIGN KEY (category_id) REFERENCES registration_categories(id),
    CONSTRAINT registrations_event_id_fkey FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
    CONSTRAINT registrations_payment_status_check CHECK ((payment_status = ANY (ARRAY['pending'::text, 'paid'::text, 'failed'::text]))),
    CONSTRAINT registrations_pkey PRIMARY KEY (id)
);

ALTER TABLE public.registrations ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.payment_transactions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    registration_id uuid NOT NULL,
    reference text NOT NULL,
    status text NOT NULL,
    amount numeric NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT payment_transactions_amount_check CHECK ((amount >= (0)::numeric)),
    CONSTRAINT payment_transactions_pkey PRIMARY KEY (id),
    CONSTRAINT payment_transactions_reference_key UNIQUE (reference),
    CONSTRAINT payment_transactions_registration_id_fkey FOREIGN KEY (registration_id) REFERENCES registrations(id) ON DELETE CASCADE,
    CONSTRAINT payment_transactions_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'success'::text, 'failed'::text])))
);

ALTER TABLE public.payment_transactions ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.generated_documents (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    type text NOT NULL,
    registration_id uuid NOT NULL,
    verification_code text NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT generated_documents_pkey PRIMARY KEY (id),
    CONSTRAINT generated_documents_registration_id_fkey FOREIGN KEY (registration_id) REFERENCES registrations(id) ON DELETE CASCADE,
    CONSTRAINT generated_documents_type_check CHECK ((type = ANY (ARRAY['receipt'::text, 'badge'::text, 'attestation'::text]))),
    CONSTRAINT generated_documents_verification_code_key UNIQUE (verification_code)
);

ALTER TABLE public.generated_documents ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_registrations_event ON public.registrations USING btree (event_id);

CREATE UNIQUE INDEX registrations_event_email_unique ON public.registrations USING btree (event_id, lower(email));

CREATE UNIQUE INDEX registrations_event_email_uq ON public.registrations USING btree (event_id, lower(email));

CREATE INDEX idx_payments_registration ON public.payment_transactions USING btree (registration_id);

CREATE INDEX idx_documents_registration ON public.generated_documents USING btree (registration_id);

CREATE POLICY documents_read_authorized ON public.generated_documents AS PERMISSIVE FOR SELECT TO authenticated
    USING (((current_user_role() = ANY (ARRAY['lab_director'::text, 'ats'::text])) OR (EXISTS ( SELECT 1
   FROM (registrations r
     JOIN events e ON ((e.id = r.event_id)))
  WHERE ((r.id = generated_documents.registration_id) AND ((lower(r.email) = lower(COALESCE((auth.jwt() ->> 'email'::text), ''::text))) OR (e.organizer_id = auth.uid())))))));

CREATE POLICY payments_read_authorized ON public.payment_transactions AS PERMISSIVE FOR SELECT TO authenticated
    USING ((EXISTS ( SELECT 1
   FROM (registrations r
     JOIN events e ON ((e.id = r.event_id)))
  WHERE ((r.id = payment_transactions.registration_id) AND ((lower(r.email) = lower(COALESCE((auth.jwt() ->> 'email'::text), ''::text))) OR (e.organizer_id = auth.uid()) OR (current_user_role() = 'lab_director'::text))))));

CREATE POLICY categories_public_read ON public.registration_categories AS PERMISSIVE FOR SELECT TO public
    USING ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = registration_categories.event_id) AND (e.status = 'published'::text)))));

CREATE POLICY categories_read_managed_event ON public.registration_categories AS PERMISSIVE FOR SELECT TO authenticated
    USING ((EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = registration_categories.event_id) AND ((e.organizer_id = auth.uid()) OR (current_user_role() = 'lab_director'::text))))));

CREATE POLICY registrations_read_authorized ON public.registrations AS PERMISSIVE FOR SELECT TO authenticated
    USING (((current_user_role() = ANY (ARRAY['lab_director'::text, 'ats'::text])) OR (EXISTS ( SELECT 1
   FROM events e
  WHERE ((e.id = registrations.event_id) AND (e.organizer_id = auth.uid()))))));

COMMIT;
