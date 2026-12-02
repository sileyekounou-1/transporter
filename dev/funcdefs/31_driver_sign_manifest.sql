CREATE OR REPLACE FUNCTION public.driver_sign_manifest(p_token text, p_trip_id uuid, p_signature text)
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
INSERT INTO trip_signatures(trip_id, driver_id, signature_data)
VALUES (p_trip_id, v_driver_id, COALESCE(p_signature,''));
RETURN jsonb_build_object('ok', true);
END;
$function$
