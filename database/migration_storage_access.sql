BEGIN;

CREATE OR REPLACE FUNCTION public.can_read_review_pdf(
    p_file_path text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.review_assignments ra
        JOIN public.submissions s
            ON s.id = ra.submission_id
        JOIN public.event_members em
            ON em.event_id = s.event_id
        WHERE s.file_path = p_file_path
          AND ra.reviewer_id = auth.uid()
          AND ra.status IN ('accepted', 'completed')
          AND em.user_id = auth.uid()
          AND em.role = 'reviewer'
          AND em.invitation_status = 'accepted'
    );
$$;

REVOKE ALL ON FUNCTION
    public.can_read_review_pdf(text)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.can_read_review_pdf(text)
TO authenticated;

-- Keep reviewer downloads disabled until anonymous
-- PDF storage and delivery are implemented.

DROP POLICY IF EXISTS submission_pdf_reviewer_read
ON storage.objects;

COMMIT;