BEGIN;

CREATE FUNCTION public.reviewer_document_path(p_assignment_id uuid, p_reviewer_id uuid DEFAULT NULL)
RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT s.file_path
    FROM public.review_assignments ra
    JOIN public.submissions s ON s.id = ra.submission_id
    JOIN public.event_members m ON m.event_id = s.event_id AND m.user_id = ra.reviewer_id
    WHERE ra.id = p_assignment_id
      AND p_reviewer_id IS NOT NULL AND ra.reviewer_id = p_reviewer_id
      AND ra.status IN ('accepted', 'completed')
      AND m.role = 'reviewer' AND m.invitation_status = 'accepted';
$$;
REVOKE ALL ON FUNCTION public.reviewer_document_path(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reviewer_document_path(uuid, uuid) TO service_role;

COMMIT;
