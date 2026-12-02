CREATE OR REPLACE FUNCTION public.driver_list_notifications(p_token text, p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, kind text, title text, body text, metadata jsonb, read_at timestamp with time zone, created_at timestamp with time zone)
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
IF v_driver_id IS NULL THEN RETURN; END IF;

RETURN QUERY
SELECT n.id, n.kind, n.title, n.body, n.metadata, n.read_at, n.created_at
FROM driver_notifications n
WHERE n.driver_id = v_driver_id
ORDER BY n.created_at DESC
LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 20), 100));
END;

$function$
