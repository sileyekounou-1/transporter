CREATE OR REPLACE FUNCTION public.driver_mark_notification_read(p_token text, p_notification_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id
FROM driver_access_tokens
WHERE token = p_token AND revoked_at IS NULL;
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;

UPDATE driver_notifications
SET read_at = now()
WHERE id = p_notification_id AND driver_id = v_driver_id AND read_at IS NULL;

RETURN jsonb_build_object('ok', true);
END;

$function$
