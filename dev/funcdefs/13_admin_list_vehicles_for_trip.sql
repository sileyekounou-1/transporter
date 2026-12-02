CREATE OR REPLACE FUNCTION public.admin_list_vehicles_for_trip(p_trip_id uuid)
 RETURNS TABLE(id uuid, label text, status text, is_preferred boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_role text;
v_pref_id uuid;
BEGIN
SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
IF v_role NOT IN ('super_admin','admin','agent') THEN RETURN; END IF;

SELECT ob.vehicle_preference_id INTO v_pref_id
FROM trips t
LEFT JOIN bookings ob ON ob.id = t.origin_booking_id
WHERE t.id = p_trip_id;

RETURN QUERY
SELECT v.id,
(COALESCE(v.make,'') || ' ' || COALESCE(v.model,'') || ' (' || COALESCE(v.plate,'') || ')')::text,
v.status::text,
(v_pref_id IS NOT NULL AND v.id = v_pref_id)
FROM vehicles v
WHERE v.status IN ('active','maintenance')
ORDER BY (v_pref_id IS NOT NULL AND v.id = v_pref_id) DESC, v.make, v.model;
END;

$function$
