CREATE OR REPLACE FUNCTION public.client_cancel_booking(p_reference text, p_whatsapp text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_booking record;
v_hours_to_departure numeric;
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
UPDATE bookings
SET status = 'cancelled',
cancelled_at = now(),
cancellation_reason = COALESCE(p_reason,''),
updated_at = now()
WHERE id = v_booking.id;
INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
VALUES ('booking.cancel.self', 'bookings', v_booking.id::text,
jsonb_build_object('reason', p_reason), true);
RETURN jsonb_build_object('ok', true);
END;

$function$
