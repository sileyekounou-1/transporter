/*
  # Server-side return date validation and linked cancel guard

  1. Changes
    - Added trigger to validate return date on INSERT for bookings with linked_booking_id
    - Return date must be >= outbound date (computed from the parent booking)
    - For directions where outbound departure >= return departure, return must be >= outbound + 1 day
    - Updated linked-booking cancellation to skip if linked leg departs within 24h

  2. Security
    - Prevents creation of logically impossible round-trip bookings via direct API
    - Prevents indirect cancellation of imminent linked bookings

  3. Important Notes
    - Trigger only fires on INSERT (linked_booking_id is set at creation, not updated)
    - Existing bookings are not affected
    - The 24h guard on linked cancellation matches the primary booking's 24h rule
*/

-- Validation function for return date on linked bookings
CREATE OR REPLACE FUNCTION public.validate_linked_booking_date()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
DECLARE
  v_parent record;
  v_parent_dep_hour int;
  v_return_dep_hour int;
BEGIN
  IF NEW.linked_booking_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT trip_date, direction, departure_time
  INTO v_parent
  FROM bookings
  WHERE id = NEW.linked_booking_id;

  IF v_parent IS NULL THEN
    RETURN NEW;
  END IF;

  -- Return date must be >= outbound date
  IF NEW.trip_date < v_parent.trip_date THEN
    RAISE EXCEPTION 'Return date cannot be before outbound date'
      USING ERRCODE = 'check_violation';
  END IF;

  -- If outbound departure hour >= return departure hour, enforce J+1
  v_parent_dep_hour := EXTRACT(HOUR FROM v_parent.departure_time::interval);
  v_return_dep_hour := EXTRACT(HOUR FROM NEW.departure_time::interval);

  IF v_parent_dep_hour >= v_return_dep_hour AND NEW.trip_date = v_parent.trip_date THEN
    RAISE EXCEPTION 'Return date must be at least the next day for this direction'
      USING ERRCODE = 'check_violation';
  END IF;

  RETURN NEW;
END;
$$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'trg_validate_linked_booking_date'
    AND tgrelid = 'public.bookings'::regclass
  ) THEN
    CREATE TRIGGER trg_validate_linked_booking_date
      BEFORE INSERT ON bookings
      FOR EACH ROW
      EXECUTE FUNCTION validate_linked_booking_date();
  END IF;
END $$;

-- Update client_cancel_booking to check 24h guard on linked legs too
CREATE OR REPLACE FUNCTION public.client_cancel_booking(
  p_reference text,
  p_whatsapp text,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_booking record;
  v_hours_to_departure numeric;
  v_linked record;
  v_linked_hours numeric;
  v_cancelled_linked int := 0;
BEGIN
  SELECT * INTO v_booking FROM bookings
  WHERE reference = p_reference AND whatsapp = p_whatsapp
  LIMIT 1;

  IF v_booking.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF v_booking.status IN ('cancelled','expired','completed') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'already_finalised');
  END IF;

  v_hours_to_departure := EXTRACT(EPOCH FROM (
    (v_booking.trip_date::timestamp + v_booking.departure_time::interval) - now()
  )) / 3600.0;

  IF v_hours_to_departure < 24 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'too_late', 'hours', v_hours_to_departure);
  END IF;

  -- Cancel the primary booking
  UPDATE bookings
  SET status = 'cancelled',
      cancelled_at = now(),
      cancellation_reason = COALESCE(p_reason, ''),
      updated_at = now()
  WHERE id = v_booking.id;

  INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
  VALUES ('booking.cancel.self', 'bookings', v_booking.id::text,
          jsonb_build_object('reason', p_reason), true);

  -- Cancel linked bookings (round-trip partner) -- only if departure > 24h away
  -- Case 1: return leg points to this booking via linked_booking_id
  FOR v_linked IN
    SELECT id, trip_date, departure_time
    FROM bookings
    WHERE linked_booking_id = v_booking.id
      AND status NOT IN ('cancelled', 'expired', 'completed')
  LOOP
    v_linked_hours := EXTRACT(EPOCH FROM (
      (v_linked.trip_date::timestamp + v_linked.departure_time::interval) - now()
    )) / 3600.0;

    IF v_linked_hours >= 24 THEN
      UPDATE bookings
      SET status = 'cancelled',
          cancelled_at = now(),
          cancellation_reason = 'Linked booking cancelled: ' || COALESCE(p_reason, ''),
          updated_at = now()
      WHERE id = v_linked.id;

      INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
      VALUES ('booking.cancel.linked', 'bookings', v_linked.id::text,
              jsonb_build_object('reason', 'linked_cancel', 'source_booking', v_booking.id::text), true);

      v_cancelled_linked := v_cancelled_linked + 1;
    END IF;
  END LOOP;

  -- Case 2: this booking itself points to another via linked_booking_id
  IF v_booking.linked_booking_id IS NOT NULL THEN
    SELECT id, trip_date, departure_time
    INTO v_linked
    FROM bookings
    WHERE id = v_booking.linked_booking_id
      AND status NOT IN ('cancelled', 'expired', 'completed');

    IF v_linked.id IS NOT NULL THEN
      v_linked_hours := EXTRACT(EPOCH FROM (
        (v_linked.trip_date::timestamp + v_linked.departure_time::interval) - now()
      )) / 3600.0;

      IF v_linked_hours >= 24 THEN
        UPDATE bookings
        SET status = 'cancelled',
            cancelled_at = now(),
            cancellation_reason = 'Linked booking cancelled: ' || COALESCE(p_reason, ''),
            updated_at = now()
        WHERE id = v_linked.id;

        INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
        VALUES ('booking.cancel.linked', 'bookings', v_linked.id::text,
                jsonb_build_object('reason', 'linked_cancel', 'source_booking', v_booking.id::text), true);
      END IF;
    END IF;
  END IF;

  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- Re-grant execute
GRANT EXECUTE ON FUNCTION public.client_cancel_booking(text, text, text) TO anon;
GRANT EXECUTE ON FUNCTION public.client_cancel_booking(text, text, text) TO authenticated;
