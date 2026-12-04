BEGIN;

UPDATE storage.buckets
SET public = false,
    file_size_limit = 10485760,
    allowed_mime_types = ARRAY['application/pdf']
WHERE id = 'submissions';

DROP POLICY IF EXISTS submission_pdf_upload
ON storage.objects;

CREATE POLICY submission_pdf_upload
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
    bucket_id = 'submissions'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND lower(storage.extension(name)) = 'pdf'
);

DROP POLICY IF EXISTS submission_pdf_owner_read
ON storage.objects;

CREATE POLICY submission_pdf_owner_read
ON storage.objects
FOR SELECT
TO authenticated
USING (
    bucket_id = 'submissions'
    AND (storage.foldername(name))[1] = auth.uid()::text
);

DROP POLICY IF EXISTS submission_pdf_reviewer_read
ON storage.objects;

CREATE POLICY submission_pdf_reviewer_read
ON storage.objects
FOR SELECT
TO authenticated
USING (
    bucket_id = 'submissions'
    AND EXISTS (
        SELECT 1
        FROM public.review_assignments ra
        JOIN public.submissions s
            ON s.id = ra.submission_id
        JOIN public.event_members em
            ON em.event_id = s.event_id
        WHERE s.file_path = storage.objects.name
          AND ra.reviewer_id = auth.uid()
          AND ra.status IN ('accepted', 'completed')
          AND em.user_id = auth.uid()
          AND em.role = 'reviewer'
          AND em.invitation_status = 'accepted'
    )
);

COMMIT;