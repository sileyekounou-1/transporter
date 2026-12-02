CREATE OR REPLACE FUNCTION public.record_login_attempt(p_identifier text, p_success boolean, p_ip text, p_user_agent text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_recent_failures int;
BEGIN
INSERT INTO login_attempts(identifier, success, ip_address, user_agent)
VALUES (lower(p_identifier), COALESCE(p_success,false), COALESCE(p_ip,''), COALESCE(p_user_agent,''));
SELECT count(*) INTO v_recent_failures FROM login_attempts
WHERE identifier = lower(p_identifier)
AND success = false
AND created_at > now() - interval '5 minutes';
RETURN jsonb_build_object('ok', true, 'recent_failures', v_recent_failures);
END;
$function$
