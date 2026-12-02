CREATE OR REPLACE FUNCTION public.driver_scan_ticket(p_token text, p_reference text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_driver_id uuid; v_booking record;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
SELECT b.* INTO v_booking FROM bookings b WHERE b.reference = p_reference LIMIT 1;
IF v_booking.id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_found');
END IF;
IF v_booking.status NOT IN ('confirmed','completed') THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_confirmed', 'status', v_booking.status);
END IF;
IF v_booking.ticket_valid_until IS NOT NULL AND v_booking.ticket_valid_until < now() THEN
RETURN jsonb_build_object('ok', false, 'error', 'expired');
END IF;
IF v_booking.ticket_used_at IS NOT NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'already_used', 'used_at', v_booking.ticket_used_at);
END IF;
UPDATE bookings SET
ticket_used_at = now(),
ticket_scanned_by = v_driver_id,
check_in_at = COALESCE(check_in_at, now()),
updated_at = now()
WHERE id = v_booking.id;
RETURN jsonb_build_object('ok', true,
'booking', jsonb_build_object(
'reference', v_booking.reference,
'first_name', v_booking.first_name,
'last_name', v_booking.last_name,
'passenger_count', v_booking.passenger_count,
'formula', v_booking.formula
));
END;
$function$
