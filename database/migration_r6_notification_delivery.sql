BEGIN;

ALTER TABLE public.notifications
    ADD COLUMN target_path text,
    ADD COLUMN email_enabled boolean NOT NULL DEFAULT true;

CREATE FUNCTION public.set_notification_target()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
    IF NEW.target_path IS NULL THEN
        NEW.target_path := CASE
            WHEN NEW.title IN ('Nouvelle manifestation', 'Validation requise')
                OR NEW.title LIKE 'Décision N%' THEN '/events/validation.html?id=' || NEW.event_id
            WHEN NEW.title IN ('Communication reçue', 'Décision scientifique', 'Inscription obligatoire',
                'Communication retirée du programme') THEN '/submissions/my-submissions.html'
            WHEN NEW.title = 'Invitation au comité scientifique' THEN '/evaluation/reviewer.html'
            WHEN NEW.title IN ('Inscription confirmée', 'Paiement échoué') THEN '/participation/participant.html'
            WHEN NEW.title = 'Programme modifié' THEN '/submissions/event-details.html?id=' || NEW.event_id
        END;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER set_notification_target BEFORE INSERT ON public.notifications
FOR EACH ROW EXECUTE FUNCTION public.set_notification_target();

CREATE TABLE public.notification_email_outbox (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    notification_id uuid UNIQUE REFERENCES public.notifications(id) ON DELETE CASCADE,
    invitation_id uuid UNIQUE REFERENCES public.event_members(id) ON DELETE CASCADE,
    email text NOT NULL,
    title text NOT NULL,
    message text NOT NULL,
    target_path text,
    attempts integer NOT NULL DEFAULT 0,
    available_at timestamptz NOT NULL DEFAULT now(),
    claimed_at timestamptz,
    sent_at timestamptz
);
ALTER TABLE public.notification_email_outbox ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notification_email_outbox FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.queue_notification_email()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    IF NEW.email_enabled THEN
        INSERT INTO public.notification_email_outbox (id, notification_id, email, title, message, target_path)
        SELECT NEW.id, NEW.id, p.email, NEW.title, NEW.message, NEW.target_path
        FROM public.profiles p WHERE p.id = NEW.user_id AND p.is_external;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER queue_notification_email
AFTER INSERT ON public.notifications
FOR EACH ROW EXECUTE FUNCTION public.queue_notification_email();

CREATE FUNCTION public.queue_external_committee_invitation()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.notification_email_outbox (invitation_id, email, title, message, target_path)
    SELECT NEW.id, NEW.member_email, 'Invitation au comité scientifique',
        'Vous êtes invité au comité scientifique de « ' || e.title || ' ». Créez votre compte avec cette adresse.',
        '/shared/signup.html?next=' || CASE NEW.role
            WHEN 'president' THEN '/evaluation/president.html' ELSE '/evaluation/reviewer.html' END
    FROM public.events e WHERE e.id = NEW.event_id;
    RETURN NEW;
END;
$$;
CREATE TRIGGER queue_external_committee_invitation AFTER INSERT ON public.event_members
FOR EACH ROW WHEN (
    NEW.is_external AND NEW.user_id IS NULL AND NEW.member_email IS NOT NULL
    AND NEW.role IN ('president', 'reviewer') AND NEW.invitation_status = 'pending'
) EXECUTE FUNCTION public.queue_external_committee_invitation();

CREATE FUNCTION public.attach_external_event_roles()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    WITH attached AS (
        UPDATE public.event_members SET user_id = NEW.id
        WHERE user_id IS NULL AND lower(member_email) = lower(NEW.email)
          AND invitation_status = 'pending'
        RETURNING event_id, role
    )
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path, email_enabled)
    SELECT NEW.id, event_id, 'Invitation au comité scientifique',
        'Votre invitation est disponible dans votre espace.',
        CASE role WHEN 'president' THEN '/evaluation/president.html' ELSE '/evaluation/reviewer.html' END,
        false
    FROM attached;

    UPDATE public.submission_authors SET user_id = NEW.id
    WHERE user_id IS NULL AND lower(email) = lower(NEW.email);

    UPDATE public.registrations r SET user_id = NEW.id
    FROM public.registration_categories c WHERE c.id = r.category_id AND c.category = 'invited'
      AND r.user_id IS NULL AND lower(r.email) = lower(NEW.email);
    RETURN NEW;
END;
$$;
CREATE TRIGGER attach_external_event_roles AFTER INSERT ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.attach_external_event_roles();

CREATE FUNCTION public.claim_notification_emails()
RETURNS TABLE (id uuid, email text, title text, message text, target_path text, lease timestamptz)
LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$
    WITH ready AS (
        SELECT q.id
        FROM public.notification_email_outbox q
        WHERE q.sent_at IS NULL AND q.attempts < 8 AND q.available_at <= now()
          AND (q.claimed_at IS NULL OR q.claimed_at < now() - interval '5 minutes')
        ORDER BY q.available_at, q.id
        LIMIT 10 FOR UPDATE SKIP LOCKED
    ), claimed AS (
        UPDATE public.notification_email_outbox q
        SET claimed_at = now(), attempts = q.attempts + 1
        FROM ready WHERE q.id = ready.id
        RETURNING q.*
    )
    SELECT c.id, c.email, c.title, c.message, c.target_path, c.claimed_at FROM claimed c;
$$;

CREATE FUNCTION public.finish_notification_email(p_id uuid, p_lease timestamptz, p_sent boolean)
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$
    UPDATE public.notification_email_outbox
    SET sent_at = CASE WHEN p_sent THEN now() ELSE NULL END,
        claimed_at = NULL,
        available_at = now() + make_interval(mins => least(60, (1 << attempts)))
    WHERE id = p_id AND claimed_at = p_lease AND sent_at IS NULL;
$$;

CREATE FUNCTION public.notify_review_assignment()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT NEW.reviewer_id, s.event_id, 'Communication à évaluer',
        'Une nouvelle communication vous a été attribuée.', '/evaluation/reviewer.html'
    FROM public.submissions s WHERE s.id = NEW.submission_id;
    RETURN NEW;
END;
$$;
CREATE TRIGGER notify_review_assignment AFTER INSERT ON public.review_assignments
FOR EACH ROW EXECUTE FUNCTION public.notify_review_assignment();

CREATE FUNCTION public.notify_organizer_submission()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT e.organizer_id, e.id, 'Communication reçue',
        'Nouvelle communication SUB-' || NEW.number || '.',
        '/events/reporting.html'
    FROM public.events e WHERE e.id = NEW.event_id AND e.organizer_id IS DISTINCT FROM NEW.submitted_by;
    RETURN NEW;
END;
$$;
CREATE TRIGGER notify_organizer_submission AFTER INSERT ON public.submissions
FOR EACH ROW EXECUTE FUNCTION public.notify_organizer_submission();

CREATE FUNCTION public.notify_attestation()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT r.user_id, r.event_id, 'Attestation disponible',
        'Votre attestation est disponible dans votre espace.', '/participation/participant.html'
    FROM public.registrations r WHERE r.id = NEW.registration_id AND r.user_id IS NOT NULL;
    RETURN NEW;
END;
$$;
CREATE TRIGGER notify_attestation AFTER INSERT ON public.generated_documents
FOR EACH ROW WHEN (NEW.type NOT IN ('receipt', 'badge')) EXECUTE FUNCTION public.notify_attestation();

CREATE FUNCTION public.process_review_deadlines()
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_today date := (now() AT TIME ZONE 'Africa/Algiers')::date;
    v_paper uuid;
BEGIN
    PERFORM pg_advisory_xact_lock(72613, 2);
    FOR v_paper IN
        SELECT s.id FROM public.submissions s JOIN public.events e ON e.id = s.event_id
        WHERE e.status = 'published' AND s.status IN ('submitted', 'under_review')
          AND e.call_deadline < v_today AND e.review_deadline >= v_today
          AND EXISTS (SELECT 1 FROM public.submission_authors a WHERE a.submission_id = s.id)
          AND NOT EXISTS (
              SELECT 1 FROM public.submission_authors a
              WHERE a.submission_id = s.id AND nullif(trim(a.affiliation), '') IS NULL
          )
        ORDER BY e.id, s.id
    LOOP
        PERFORM public.assign_reviewers_internal(v_paper, NULL);
    END LOOP;

    WITH reminders AS (
        UPDATE public.review_assignments ra SET last_reminded_at = now()
        WHERE ra.status IN ('pending', 'accepted')
          AND ra.due_date BETWEEN now() AND now() + interval '3 days'
          AND ra.last_reminded_at IS NULL
        RETURNING ra.reviewer_id, ra.submission_id
    )
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT r.reviewer_id, s.event_id, 'Évaluation à terminer', 'La date limite approche.',
        '/evaluation/reviewer.html'
    FROM reminders r JOIN public.submissions s ON s.id = r.submission_id;
END;
$$;

-- Initial assignment happens after the call closes. Declines release the slot immediately.
DROP TRIGGER trg_auto_assign_submission ON public.submissions;
CREATE FUNCTION public.replace_declined_reviewer()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
    PERFORM public.assign_reviewers_internal(NEW.submission_id, NULL);
    RETURN NEW;
END;
$$;
CREATE TRIGGER replace_declined_reviewer AFTER UPDATE OF status ON public.review_assignments
FOR EACH ROW WHEN (OLD.status IN ('pending', 'accepted') AND NEW.status = 'declined')
EXECUTE FUNCTION public.replace_declined_reviewer();

CREATE OR REPLACE FUNCTION public.respond_review_assignment(p_assignment_id uuid, p_response text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event uuid;
BEGIN
    IF p_response IS NULL OR p_response NOT IN ('accepted', 'declined') THEN
        RAISE EXCEPTION 'Réponse invalide.';
    END IF;
    SELECT s.event_id INTO v_event FROM public.review_assignments ra
    JOIN public.submissions s ON s.id = ra.submission_id
    WHERE ra.id = p_assignment_id AND ra.reviewer_id = auth.uid();
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Attribution indisponible.';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtext(v_event::text));

    UPDATE public.review_assignments ra SET status = p_response
    WHERE ra.id = p_assignment_id AND ra.reviewer_id = auth.uid()
      AND (ra.status = 'pending' OR (ra.status = 'accepted' AND p_response = 'declined'))
      AND (ra.due_date IS NULL OR ra.due_date >= now())
      AND EXISTS (
          SELECT 1 FROM public.submissions s JOIN public.event_members m ON m.event_id = s.event_id
          WHERE s.id = ra.submission_id AND s.status = 'under_review'
            AND m.user_id = auth.uid() AND m.role = 'reviewer' AND m.invitation_status = 'accepted'
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Attribution indisponible.';
    END IF;
END;
$$;

CREATE FUNCTION public.remind_submission_reviewers(p_submission_id uuid)
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_event uuid;
    v_count integer;
BEGIN
    SELECT s.event_id INTO v_event FROM public.submissions s
    JOIN public.event_members m ON m.event_id = s.event_id
    WHERE s.id = p_submission_id AND m.user_id = auth.uid()
      AND m.role = 'president' AND m.invitation_status = 'accepted';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Accès non autorisé.' USING ERRCODE = '42501';
    END IF;
    WITH notified AS (
        UPDATE public.review_assignments SET last_reminded_at = now()
        WHERE submission_id = p_submission_id AND status IN ('pending', 'accepted')
          AND (last_reminded_at IS NULL OR last_reminded_at < now() - interval '1 day')
        RETURNING reviewer_id
    )
    INSERT INTO public.notifications (user_id, event_id, title, message, target_path)
    SELECT reviewer_id, v_event, 'Évaluation à terminer',
        'Le président du comité scientifique vous invite à terminer l’évaluation.', '/evaluation/reviewer.html'
    FROM notified;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.remind_submission_reviewers(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.remind_submission_reviewers(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.claim_notification_emails(),
    public.finish_notification_email(uuid, timestamptz, boolean),
    public.process_review_deadlines(), public.notify_review_assignment(), public.notify_attestation(),
    public.notify_organizer_submission(), public.queue_notification_email(),
    public.replace_declined_reviewer(), public.queue_external_committee_invitation(),
    public.attach_external_event_roles()
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_notification_emails(),
    public.finish_notification_email(uuid, timestamptz, boolean) TO service_role;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        PERFORM cron.schedule('r6-review-deadlines', '10 23 * * *',
            'SELECT public.process_review_deadlines()');
    END IF;
END;
$$;

COMMIT;
