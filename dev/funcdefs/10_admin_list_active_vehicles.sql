CREATE OR REPLACE FUNCTION public.admin_list_active_vehicles()
 RETURNS TABLE(id uuid, label text, status text)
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
SELECT v.id,
(COALESCE(v.make,'') || ' ' || COALESCE(v.model,'') || ' (' || COALESCE(v.plate,'') || ')')::text,
v.status::text
FROM vehicles v
WHERE v.status IN ('active','maintenance')
ORDER BY v.make, v.model;
END;

$function$
