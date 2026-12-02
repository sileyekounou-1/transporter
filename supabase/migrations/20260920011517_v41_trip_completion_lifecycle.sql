/*
  # Trip completion lifecycle: auto-complete bookings, mark no-shows, generate trip report

  1. New Tables
     - `trip_reports`
       - `id` (uuid, primary key)
       - `trip_id` (uuid, FK → trips, unique — one report per trip)
       - `driver_id` (uuid, FK → drivers)
       - `trip_date` (date)
       - `direction` (text)
       - `departure_time` (time)
       - `service_type` (text)
       - `actual_departure` (timestamptz)
       - `actual_arrival` (timestamptz)
       - `duration_minutes` (integer, computed from actual departure/arrival)
       - `total_bookings` (integer)
       - `completed_count` (integer — passengers who checked in)
       - `no_show_count` (integer — passengers who did not check in)
       - `total_revenue` (integer — sum of amounts for completed bookings)
       - `incidents_count` (integer)
       - `created_at` (timestamptz)

  2. Modified Functions
     - `driver_trip_transition` — when action = 'end':
       a. Marks all bookings with `check_in_at IS NOT NULL` as 'completed'.
       b. Marks all bookings with `check_in_at IS NULL` as 'no_show'.
       c. Inserts a summary row into `trip_reports`.
       d. Queues a 'rating_invite' notification for each completed booking
          that has an email address.
       e. Queues an 'admin_ui' notification alerting staff about the report.

  3. Security
     - RLS on `trip_reports`: admin read-only.
     - Notifications are inserted by the SECURITY DEFINER function
       (service-level), not by the client.

  4. Notes
     1. The rating invite notifications are later consumed by the
        send-rating-invite edge function.
     2. `trip_reports` gives the admin an at-a-glance summary per trip
        without having to aggregate bookings manually.
*/

-- 1. trip_reports table
CREATE TABLE IF NOT EXISTS public.trip_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES public.trips(id) ON DELETE CASCADE,
  driver_id uuid REFERENCES public.drivers(id),
  trip_date date NOT NULL,
  direction text NOT NULL,
  departure_time time,
  service_type text,
  actual_departure timestamptz,
  actual_arrival timestamptz,
  duration_minutes integer,
  total_bookings integer NOT NULL DEFAULT 0,
  completed_count integer NOT NULL DEFAULT 0,
  no_show_count integer NOT NULL DEFAULT 0,
  total_revenue integer NOT NULL DEFAULT 0,
  incidents_count integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT trip_reports_trip_unique UNIQUE (trip_id)
);

ALTER TABLE public.trip_reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins read trip reports" ON public.trip_reports;
CREATE POLICY "Admins read trip reports"
  ON public.trip_reports FOR SELECT
  TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users a WHERE a.user_id = auth.uid()));

-- 2. Rewrite driver_trip_transition to close the booking lifecycle
CREATE OR REPLACE FUNCTION public.driver_trip_transition(p_token text, p_trip_id uuid, p_action text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  v_driver_id uuid;
  v_trip record;
  v_completed int;
  v_no_show int;
  v_revenue int;
  v_incidents int;
  v_duration int;
  v_b record;
BEGIN
  SELECT driver_id INTO v_driver_id
  FROM public.driver_access_tokens
  WHERE token = p_token AND status = 'active';

  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.trips WHERE id = p_trip_id AND driver_id = v_driver_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_your_trip');
  END IF;

  IF p_action = 'start' THEN
    UPDATE public.trips SET status = 'in_progress', actual_departure = now() WHERE id = p_trip_id;
    RETURN jsonb_build_object('ok', true);

  ELSIF p_action = 'end' THEN
    -- 1. Close the trip
    UPDATE public.trips SET status = 'done', actual_arrival = now() WHERE id = p_trip_id;

    -- 2. Mark checked-in bookings as completed
    UPDATE public.bookings
    SET status = 'completed', updated_at = now()
    WHERE trip_id = p_trip_id
      AND status = 'confirmed'
      AND check_in_at IS NOT NULL;

    GET DIAGNOSTICS v_completed = ROW_COUNT;

    -- 3. Mark unchecked-in bookings as no_show
    UPDATE public.bookings
    SET status = 'no_show', updated_at = now()
    WHERE trip_id = p_trip_id
      AND status = 'confirmed'
      AND check_in_at IS NULL;

    GET DIAGNOSTICS v_no_show = ROW_COUNT;

    -- 4. Compute revenue from completed bookings
    SELECT COALESCE(SUM(amount), 0) INTO v_revenue
    FROM public.bookings
    WHERE trip_id = p_trip_id AND status = 'completed';

    -- 5. Count incidents
    SELECT COUNT(*) INTO v_incidents
    FROM public.incidents
    WHERE trip_id = p_trip_id;

    -- 6. Compute trip duration
    SELECT * INTO v_trip FROM public.trips WHERE id = p_trip_id;
    IF v_trip.actual_departure IS NOT NULL AND v_trip.actual_arrival IS NOT NULL THEN
      v_duration := EXTRACT(EPOCH FROM (v_trip.actual_arrival - v_trip.actual_departure)) / 60;
    END IF;

    -- 7. Insert trip report (idempotent via ON CONFLICT)
    INSERT INTO public.trip_reports (
      trip_id, driver_id, trip_date, direction, departure_time,
      service_type, actual_departure, actual_arrival, duration_minutes,
      total_bookings, completed_count, no_show_count, total_revenue, incidents_count
    ) VALUES (
      p_trip_id, v_driver_id, v_trip.trip_date, v_trip.direction,
      v_trip.departure_time, v_trip.service_type,
      v_trip.actual_departure, v_trip.actual_arrival, v_duration,
      v_completed + v_no_show, v_completed, v_no_show, v_revenue, v_incidents
    ) ON CONFLICT (trip_id) DO UPDATE SET
      actual_arrival = EXCLUDED.actual_arrival,
      duration_minutes = EXCLUDED.duration_minutes,
      completed_count = EXCLUDED.completed_count,
      no_show_count = EXCLUDED.no_show_count,
      total_revenue = EXCLUDED.total_revenue,
      incidents_count = EXCLUDED.incidents_count;

    -- 8. Queue rating invitations for completed bookings that have an email
    FOR v_b IN
      SELECT id, reference, email, first_name
      FROM public.bookings
      WHERE trip_id = p_trip_id
        AND status = 'completed'
        AND COALESCE(email, '') <> ''
        AND rating_invite_sent_at IS NULL
    LOOP
      INSERT INTO public.notifications (channel, recipient, subject, body, booking_id, status)
      VALUES (
        'email',
        v_b.email,
        'rating_invite',
        jsonb_build_object('reference', v_b.reference, 'first_name', v_b.first_name)::text,
        v_b.id,
        'pending'
      );
      UPDATE public.bookings SET rating_invite_sent_at = now() WHERE id = v_b.id;
    END LOOP;

    -- 9. Notify admin about the trip report
    INSERT INTO public.notifications (channel, recipient, subject, body, status)
    VALUES (
      'admin_ui',
      'admin',
      'Rapport de trajet',
      format('Trajet %s %s terminé. %s passagers embarqués, %s absents. Revenu: %s FCFA.',
        v_trip.direction, v_trip.trip_date, v_completed, v_no_show, v_revenue),
      'pending'
    );

    -- 10. Audit log
    INSERT INTO public.audit_logs (action, resource, resource_id, metadata, success)
    VALUES (
      'trip.completed',
      'trips',
      p_trip_id::text,
      jsonb_build_object(
        'completed', v_completed,
        'no_show', v_no_show,
        'revenue', v_revenue,
        'duration_minutes', v_duration
      ),
      true
    );

    RETURN jsonb_build_object(
      'ok', true,
      'completed', v_completed,
      'no_show', v_no_show,
      'revenue', v_revenue,
      'duration_minutes', v_duration
    );

  ELSE
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_action');
  END IF;
END;
$function$;

-- 3. Add rating_invite_sent_at to bookings if missing
DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'bookings' AND column_name = 'rating_invite_sent_at'
  ) THEN
    ALTER TABLE public.bookings ADD COLUMN rating_invite_sent_at timestamptz;
  END IF;
END $$;
