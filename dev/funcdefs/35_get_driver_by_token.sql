CREATE OR REPLACE FUNCTION public.get_driver_by_token(p_token text)
 RETURNS TABLE(driver_id uuid, first_name text, last_name text, whatsapp text, rating_avg numeric, rating_count integer, available boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
UPDATE driver_access_tokens SET last_used_at = now()
WHERE token = p_token AND status = 'active';

RETURN QUERY
SELECT d.id, d.first_name, d.last_name, d.whatsapp, d.rating_avg, d.rating_count, COALESCE(d.available, true)
FROM driver_access_tokens t
JOIN drivers d ON d.id = t.driver_id
WHERE t.token = p_token AND t.status = 'active';
END;
$function$
