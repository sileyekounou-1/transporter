CREATE OR REPLACE FUNCTION public.driver_check_in(p_token text, p_booking_ref text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
UPDATE bookings b SET check_in_at = now()
FROM trips t
WHERE b.reference = p_booking_ref
AND b.trip_id = t.id
AND t.driver_id = v_driver_id;
IF NOT FOUND THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_found');
END IF;
RETURN jsonb_build_object('ok', true);
END;

$function$
