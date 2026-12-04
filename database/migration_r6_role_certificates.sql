BEGIN;

CREATE TABLE public.event_role_certificates (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
    type text NOT NULL CHECK (type IN ('communication_certificate', 'reviewer_certificate', 'committee_certificate', 'volunteer_certificate')),
    subject_id uuid NOT NULL,
    verification_code uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
    issued_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, event_id, type, subject_id)
);
ALTER TABLE public.event_role_certificates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.event_role_certificates FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.eligible_role_certificates_for(p_user_id uuid)
RETURNS TABLE(event_id uuid, event_title text, type text, subject_id uuid, subject_title text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    WITH ended AS (
        SELECT e.id, e.title FROM public.events e
        WHERE e.status IN ('published', 'completed')
          AND e.end_date < (now() AT TIME ZONE 'Africa/Algiers')::date
    )
    SELECT e.id, e.title, 'communication_certificate', s.id, s.title
    FROM ended e
    JOIN public.program_sessions ps ON ps.event_id = e.id AND ps.ends_at <= now()
    JOIN public.program_communications pc ON pc.session_id = ps.id AND pc.withdrawn_at IS NULL
    JOIN public.submissions s ON s.id = pc.submission_id AND s.status = 'accepted'
      AND (s.submitted_by = p_user_id OR EXISTS (
          SELECT 1 FROM public.submission_authors a WHERE a.submission_id = s.id AND a.user_id = p_user_id
      ))
    WHERE EXISTS (
        SELECT 1 FROM public.registrations r
        JOIN public.registration_categories c ON c.id = r.category_id
        JOIN public.program_attendance pa ON pa.registration_id = r.id AND pa.session_id = ps.id
        WHERE r.event_id = e.id AND r.user_id = p_user_id AND c.category = 'presenter'
          AND r.attended AND r.payment_status = 'paid'
    ) AND EXISTS (
        SELECT 1 FROM public.events original WHERE original.id = e.id
          AND public.program_author_paid(s.id, coalesce(original.author_registration_deadline, original.start_date - 15))
    )

    UNION ALL
    SELECT e.id, e.title, 'reviewer_certificate', e.id, e.title
    FROM ended e
    JOIN public.event_members m ON m.event_id = e.id AND m.user_id = p_user_id
        AND m.role = 'reviewer' AND m.invitation_status = 'accepted'
    WHERE EXISTS (
        SELECT 1 FROM public.review_assignments ra
        JOIN public.submissions s ON s.id = ra.submission_id
        WHERE s.event_id = e.id AND ra.reviewer_id = p_user_id AND ra.status = 'completed'
    ) AND NOT EXISTS (
        SELECT 1 FROM public.review_assignments ra
        JOIN public.submissions s ON s.id = ra.submission_id
        WHERE s.event_id = e.id AND ra.reviewer_id = p_user_id AND ra.status IN ('pending', 'accepted')
    )

    UNION
    SELECT e.id, e.title, CASE WHEN m.role = 'volunteer'
        THEN 'volunteer_certificate' ELSE 'committee_certificate' END, e.id, e.title
    FROM ended e JOIN public.event_organization_members m ON m.event_id = e.id AND m.user_id = p_user_id;
$$;

CREATE FUNCTION public.eligible_role_certificates()
RETURNS TABLE(event_id uuid, event_title text, type text, subject_id uuid, subject_title text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT * FROM public.eligible_role_certificates_for(auth.uid());
$$;

CREATE TABLE public.certificate_announcements (
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
    type text NOT NULL,
    subject_id uuid NOT NULL,
    PRIMARY KEY (user_id, event_id, type, subject_id)
);
ALTER TABLE public.certificate_announcements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.certificate_announcements FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.announce_certificate(p_user uuid, p_event uuid, p_type text, p_subject uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.certificate_announcements (user_id, event_id, type, subject_id)
    VALUES (p_user, p_event, p_type, p_subject) ON CONFLICT DO NOTHING;
    IF FOUND THEN
        INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
        VALUES (p_user, p_event, 'Attestation disponible', 'Votre attestation est disponible.',
            CASE WHEN p_type = 'attestation' THEN '/participation/participant.html'
                 ELSE '/shared/certificates.html' END);
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_attestation()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    PERFORM public.announce_certificate(r.user_id, r.event_id, NEW.type, r.id)
    FROM public.registrations r WHERE r.id = NEW.registration_id AND r.user_id IS NOT NULL;
    RETURN NEW;
END;
$$;

CREATE FUNCTION public.process_certificate_availability()
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    PERFORM public.announce_certificate(r.user_id, r.event_id, 'attestation', r.id)
    FROM public.registrations r JOIN public.events e ON e.id = r.event_id
    WHERE e.status IN ('published', 'completed') AND e.end_date < (now() AT TIME ZONE 'Africa/Algiers')::date
      AND r.attended AND r.payment_status = 'paid' AND r.user_id IS NOT NULL;

    PERFORM public.announce_certificate(people.user_id, c.event_id, c.type, c.subject_id)
    FROM (
        SELECT r.user_id FROM public.registrations r WHERE r.user_id IS NOT NULL AND r.attended
        UNION SELECT m.user_id FROM public.event_members m WHERE m.role = 'reviewer' AND m.user_id IS NOT NULL
        UNION SELECT m.user_id FROM public.event_organization_members m
    ) people
    CROSS JOIN LATERAL public.eligible_role_certificates_for(people.user_id) c;
END;
$$;

CREATE FUNCTION public.issue_role_certificate(p_type text, p_subject_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_eligible record;
    v_code uuid;
BEGIN
    SELECT * INTO v_eligible FROM public.eligible_role_certificates() e
    WHERE e.type = p_type AND e.subject_id = p_subject_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Attestation indisponible.' USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.event_role_certificates (user_id, event_id, type, subject_id)
    VALUES (auth.uid(), v_eligible.event_id, p_type, p_subject_id)
    ON CONFLICT (user_id, event_id, type, subject_id) DO NOTHING
    RETURNING verification_code INTO v_code;

    IF FOUND THEN
        PERFORM public.announce_certificate(auth.uid(), v_eligible.event_id, p_type, p_subject_id);
    ELSE
        SELECT verification_code INTO v_code FROM public.event_role_certificates
        WHERE user_id = auth.uid() AND event_id = v_eligible.event_id
          AND type = p_type AND subject_id = p_subject_id;
    END IF;

    RETURN (
        SELECT jsonb_build_object(
            'type', c.type, 'event_title', e.title, 'full_name', p.full_name,
            'subject_title', v_eligible.subject_title, 'start_date', e.start_date, 'end_date', e.end_date,
            'issued_at', c.issued_at, 'verification_code', c.verification_code
        )
        FROM public.event_role_certificates c
        JOIN public.profiles p ON p.id = c.user_id
        JOIN public.events e ON e.id = c.event_id
        WHERE c.verification_code = v_code
    );
END;
$$;

CREATE FUNCTION public.verify_role_certificate(p_code text)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT jsonb_build_object(
        'valid', true, 'type', c.type, 'event_title', e.title, 'full_name', p.full_name,
        'start_date', e.start_date, 'end_date', e.end_date,
        'issued_at', c.issued_at, 'verification_code', c.verification_code
    )
    FROM public.event_role_certificates c
    JOIN public.profiles p ON p.id = c.user_id
    JOIN public.events e ON e.id = c.event_id
    WHERE c.verification_code::text = p_code;
$$;

REVOKE ALL ON FUNCTION public.eligible_role_certificates(), public.issue_role_certificate(text, uuid),
    public.verify_role_certificate(text), public.eligible_role_certificates_for(uuid),
    public.announce_certificate(uuid, uuid, text, uuid), public.process_certificate_availability()
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.eligible_role_certificates(), public.issue_role_certificate(text, uuid)
    TO authenticated;
GRANT EXECUTE ON FUNCTION public.verify_role_certificate(text) TO anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        PERFORM cron.schedule('r6-certificate-availability', '15 23 * * *',
            'SELECT public.process_certificate_availability()');
    END IF;
END;
$$;

COMMIT;
