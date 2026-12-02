CREATE OR REPLACE FUNCTION public.driver_push_location(p_token text, p_trip_id uuid, p_lat numeric, p_lng numeric, p_accuracy numeric, p_speed numeric, p_heading numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_driver_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
INSERT INTO driver_locations(driver_id, trip_id, lat, lng, accuracy, speed, heading)
VALUES (v_driver_id, p_trip_id, p_lat, p_lng, COALESCE(p_accuracy,0), COALESCE(p_speed,0), COALESCE(p_heading,0));
RETURN jsonb_build_object('ok', true);
END;

$function$
