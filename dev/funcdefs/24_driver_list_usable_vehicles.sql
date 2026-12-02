CREATE OR REPLACE FUNCTION public.driver_list_usable_vehicles(p_token text)
 RETURNS TABLE(id uuid, label text, status text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT dat.driver_id INTO v_driver_id
FROM driver_access_tokens dat
WHERE dat.token = p_token AND dat.status = 'active';
IF v_driver_id IS NULL THEN RETURN; END IF;

RETURN QUERY
SELECT v.id,
(COALESCE(v.make,'') || ' ' || COALESCE(v.model,'') || ' (' || COALESCE(v.plate,'') || ')')::text,
v.status::text
FROM vehicles v
WHERE v.status IN ('active','maintenance')
ORDER BY v.make, v.model;
END;

$function$
