CREATE OR REPLACE FUNCTION public.driver_trip_transition(p_token text, p_trip_id uuid, p_action text)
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
IF NOT EXISTS (SELECT 1 FROM trips WHERE id = p_trip_id AND driver_id = v_driver_id) THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_your_trip');
END IF;
IF p_action = 'start' THEN
UPDATE trips SET status='in_progress', actual_departure=now() WHERE id=p_trip_id;
ELSIF p_action = 'end' THEN
UPDATE trips SET status='done', actual_arrival=now() WHERE id=p_trip_id;
ELSE
RETURN jsonb_build_object('ok', false, 'error', 'invalid_action');
END IF;
RETURN jsonb_build_object('ok', true);
END;
$function$
