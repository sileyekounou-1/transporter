CREATE OR REPLACE FUNCTION public.admin_list_active_drivers()
 RETURNS TABLE(id uuid, full_name text, rating_avg numeric, rating_count integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_role text;
BEGIN
SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
IF v_role NOT IN ('super_admin','admin','agent') THEN RETURN; END IF;

RETURN QUERY
SELECT d.id,
(COALESCE(d.first_name,'') || ' ' || COALESCE(d.last_name,''))::text,
COALESCE(d.rating_avg, 0)::numeric,
COALESCE(d.rating_count, 0)::int
FROM drivers d
WHERE d.status = 'active'
ORDER BY d.first_name, d.last_name;
END;

$function$
