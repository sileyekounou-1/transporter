CREATE OR REPLACE FUNCTION public.driver_set_available(p_token text, p_available boolean)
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
UPDATE drivers SET available = COALESCE(p_available, true) WHERE id = v_driver_id;
RETURN jsonb_build_object('ok', true);
END;
$function$
