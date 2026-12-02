CREATE OR REPLACE FUNCTION public.prune_old_admin_sessions()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_uid uuid := auth.uid();
BEGIN
IF v_uid IS NULL THEN
RETURN;
END IF;

DELETE FROM admin_sessions
WHERE user_id = v_uid
AND revoked_at IS NOT NULL
AND revoked_at < now() - interval '30 days';

DELETE FROM admin_sessions
WHERE user_id = v_uid
AND id NOT IN (
SELECT id FROM admin_sessions
WHERE user_id = v_uid
ORDER BY last_seen_at DESC
LIMIT 10
);
END;
$function$
