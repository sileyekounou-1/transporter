/*
  # Cascade cancellation to linked bookings (round-trip)

  1. Changes
    - Modified `client_cancel_booking` to also cancel linked bookings
    - When outbound is cancelled, return leg (linked_booking_id references it) is also cancelled
    - When return is cancelled, outbound leg (its linked_booking_id target) is also cancelled
    - Both cancellations are logged in audit_logs

  2. Security
    - Function remains SECURITY DEFINER with locked search_path
    - Linked booking cancellation does not require separate WhatsApp verification
      (already authenticated via the primary booking's reference + WhatsApp match)

  3. Important Notes
    - Bidirectional: cancelling either leg cascades to the other
    - Already-finalised linked bookings are silently skipped
    - Audit log entries are created for each cancelled linked booking
*/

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
  v_linked_id uuid;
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

  -- Cancel linked bookings (round-trip partner)
  -- Case 1: return leg points to this booking via linked_booking_id
  UPDATE bookings
  SET status = 'cancelled',
      cancelled_at = now(),
      cancellation_reason = 'Linked booking cancelled: ' || COALESCE(p_reason, ''),
      updated_at = now()
  WHERE linked_booking_id = v_booking.id
    AND status NOT IN ('cancelled', 'expired', 'completed');

  GET DIAGNOSTICS v_cancelled_linked = ROW_COUNT;

  IF v_cancelled_linked > 0 THEN
    INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
    SELECT 'booking.cancel.linked', 'bookings', id::text,
           jsonb_build_object('reason', 'linked_cancel', 'source_booking', v_booking.id::text), true
    FROM bookings
    WHERE linked_booking_id = v_booking.id
      AND status = 'cancelled'
      AND cancelled_at >= now() - interval '5 seconds';
  END IF;

  -- Case 2: this booking itself points to another via linked_booking_id
  IF v_booking.linked_booking_id IS NOT NULL THEN
    UPDATE bookings
    SET status = 'cancelled',
        cancelled_at = now(),
        cancellation_reason = 'Linked booking cancelled: ' || COALESCE(p_reason, ''),
        updated_at = now()
    WHERE id = v_booking.linked_booking_id
      AND status NOT IN ('cancelled', 'expired', 'completed');

    GET DIAGNOSTICS v_cancelled_linked = ROW_COUNT;

    IF v_cancelled_linked > 0 THEN
      INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
      VALUES ('booking.cancel.linked', 'bookings', v_booking.linked_booking_id::text,
              jsonb_build_object('reason', 'linked_cancel', 'source_booking', v_booking.id::text), true);
    END IF;
  END IF;

  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- Re-grant execute to anon + authenticated (matches existing grants)
GRANT EXECUTE ON FUNCTION public.client_cancel_booking(text, text, text) TO anon;
GRANT EXECUTE ON FUNCTION public.client_cancel_booking(text, text, text) TO authenticated;
