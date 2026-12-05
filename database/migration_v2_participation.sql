BEGIN;

-- =====================================================
-- 1. REGISTRATION CATEGORIES
-- =====================================================

ALTER TABLE public.registration_categories
ADD COLUMN IF NOT EXISTS participation_mode text
NOT NULL DEFAULT 'in_person';

ALTER TABLE public.registration_categories
DROP CONSTRAINT IF EXISTS
registration_categories_category_check;

ALTER TABLE public.registration_categories
ADD CONSTRAINT registration_categories_category_check
CHECK (
    category IN (
        'presenter',
        'listener',
        'student',
        'invited',
        'volunteer'
    )
);

ALTER TABLE public.registration_categories
DROP CONSTRAINT IF EXISTS
registration_categories_mode_check;

ALTER TABLE public.registration_categories
ADD CONSTRAINT registration_categories_mode_check
CHECK (
    participation_mode IN (
        'in_person',
        'online'
    )
);

ALTER TABLE public.registration_categories
DROP CONSTRAINT IF EXISTS
registration_categories_event_id_category_key;

ALTER TABLE public.registration_categories
DROP CONSTRAINT IF EXISTS
registration_categories_event_category_mode_key;

ALTER TABLE public.registration_categories
ADD CONSTRAINT
registration_categories_event_category_mode_key
UNIQUE (
    event_id,
    category,
    participation_mode
);

ALTER TABLE public.registration_categories
DROP CONSTRAINT IF EXISTS
registration_categories_free_price_check;

ALTER TABLE public.registration_categories
ADD CONSTRAINT registration_categories_free_price_check
CHECK (
    category NOT IN ('invited', 'volunteer')
    OR price = 0
);


-- =====================================================
-- 2. PARTICIPANT REGISTRATIONS
-- =====================================================

ALTER TABLE public.registrations
ADD COLUMN IF NOT EXISTS user_id uuid
REFERENCES public.profiles(id)
ON DELETE SET NULL;

ALTER TABLE public.registrations
ADD COLUMN IF NOT EXISTS participation_mode text
NOT NULL DEFAULT 'in_person';

ALTER TABLE public.registrations
ADD COLUMN IF NOT EXISTS affiliation text;

ALTER TABLE public.registrations
ADD COLUMN IF NOT EXISTS amount_due numeric;

ALTER TABLE public.registrations
ADD COLUMN IF NOT EXISTS consent_given boolean
NOT NULL DEFAULT false;

ALTER TABLE public.registrations
ADD COLUMN IF NOT EXISTS attended_at timestamptz;

ALTER TABLE public.registrations
ADD COLUMN IF NOT EXISTS online_connected_at timestamptz;

ALTER TABLE public.registrations
ADD COLUMN IF NOT EXISTS updated_at timestamptz
NOT NULL DEFAULT now();

ALTER TABLE public.registrations
ADD COLUMN IF NOT EXISTS registration_code uuid
NOT NULL DEFAULT gen_random_uuid();

ALTER TABLE public.registrations
DROP CONSTRAINT IF EXISTS registrations_mode_check;

ALTER TABLE public.registrations
ADD CONSTRAINT registrations_mode_check
CHECK (
    participation_mode IN (
        'in_person',
        'online'
    )
);

ALTER TABLE public.registrations
DROP CONSTRAINT IF EXISTS registrations_amount_due_check;

ALTER TABLE public.registrations
ADD CONSTRAINT registrations_amount_due_check
CHECK (amount_due >= 0);


-- =====================================================
-- 3. PRESERVE AND COMPLETE EXISTING DATA
-- =====================================================

UPDATE public.registrations r
SET user_id = p.id
FROM public.profiles p
WHERE lower(r.email) = lower(p.email)
AND r.user_id IS NULL;

UPDATE public.registrations r
SET participation_mode = c.participation_mode
FROM public.registration_categories c
WHERE c.id = r.category_id
AND c.event_id = r.event_id;

UPDATE public.registrations r
SET amount_due = COALESCE(
    (
        SELECT pt.amount
        FROM public.payment_transactions pt
        WHERE pt.registration_id = r.id
        AND pt.status = 'success'
        ORDER BY pt.created_at DESC
        LIMIT 1
    ),
    c.price
)
FROM public.registration_categories c
WHERE c.id = r.category_id
AND c.event_id = r.event_id
AND r.amount_due IS NULL;

ALTER TABLE public.registrations
ALTER COLUMN amount_due SET NOT NULL;


-- =====================================================
-- 4. REGISTRATION INDEXES
-- =====================================================

CREATE INDEX IF NOT EXISTS
idx_registrations_user_id
ON public.registrations(user_id);

CREATE UNIQUE INDEX IF NOT EXISTS
registrations_code_unique
ON public.registrations(registration_code);

CREATE UNIQUE INDEX IF NOT EXISTS
registrations_event_user_unique
ON public.registrations(event_id, user_id)
WHERE user_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS
idx_registrations_event_mode_payment
ON public.registrations(
    event_id,
    participation_mode,
    payment_status
);


-- =====================================================
-- 5. SIMULATED PAYMENT INFORMATION
-- =====================================================

ALTER TABLE public.payment_transactions
ADD COLUMN IF NOT EXISTS payment_method text
NOT NULL DEFAULT 'cib_simulated';

ALTER TABLE public.payment_transactions
DROP CONSTRAINT IF EXISTS
payment_transactions_method_check;

ALTER TABLE public.payment_transactions
ADD CONSTRAINT payment_transactions_method_check
CHECK (
    payment_method IN (
        'cib_simulated',
        'free'
    )
);


-- =====================================================
-- 6. ADDITIONAL DOCUMENT TYPES
-- =====================================================

ALTER TABLE public.generated_documents
DROP CONSTRAINT IF EXISTS
generated_documents_type_check;

ALTER TABLE public.generated_documents
ADD CONSTRAINT generated_documents_type_check
CHECK (
    type IN (
        'receipt',
        'badge',
        'attestation',
        'communication_certificate',
        'reviewer_certificate',
        'committee_certificate',
        'volunteer_certificate'
    )
);


-- =====================================================
-- 7. ENABLE ROW LEVEL SECURITY
-- =====================================================

ALTER TABLE public.registration_categories
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.registrations
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.payment_transactions
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.generated_documents
ENABLE ROW LEVEL SECURITY;


-- =====================================================
-- 8. REMOVE OLD OVERLY PERMISSIVE POLICIES
-- =====================================================

DROP POLICY IF EXISTS documents_read_authorized
ON public.generated_documents;

DROP POLICY IF EXISTS payments_read_authorized
ON public.payment_transactions;

DROP POLICY IF EXISTS categories_public_read
ON public.registration_categories;

DROP POLICY IF EXISTS categories_read_managed_event
ON public.registration_categories;

DROP POLICY IF EXISTS registrations_read_authorized
ON public.registrations;


-- =====================================================
-- 9. BLOCK DIRECT CLIENT ACCESS
-- =====================================================

REVOKE ALL ON TABLE
    public.registration_categories,
    public.registrations,
    public.payment_transactions,
    public.generated_documents
FROM PUBLIC, anon, authenticated;


-- =====================================================
-- END MIGRATION
-- =====================================================

COMMIT;