CREATE OR REPLACE FUNCTION public.touch_admin_session(p_session_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
UPDATE admin_sessions SET last_seen_at = now() WHERE id = p_session_id AND user_id = auth.uid();
$function$
