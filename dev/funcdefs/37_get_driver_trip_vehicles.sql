CREATE OR REPLACE FUNCTION public.get_driver_trip_vehicles(p_token text, p_trip_id uuid)
 RETURNS TABLE(vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text)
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
SELECT t.vehicle_planned_id,
(COALESCE(vp.make,'') || ' ' || COALESCE(vp.model,'') || ' (' || COALESCE(vp.plate,'') || ')')::text,
t.vehicle_actual_id,
(COALESCE(va.make,'') || ' ' || COALESCE(va.model,'') || ' (' || COALESCE(va.plate,'') || ')')::text
FROM trips t
LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
WHERE t.id = p_trip_id AND t.driver_id = v_driver_id;
END;
$function$
