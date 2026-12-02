CREATE OR REPLACE FUNCTION public.pick_available_vehicle(p_trip_date date, p_exclude_vehicle_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_vehicle_id uuid;
BEGIN
SELECT v.id INTO v_vehicle_id
FROM vehicles v
WHERE v.status = 'active'
AND (p_exclude_vehicle_id IS NULL OR v.id <> p_exclude_vehicle_id)
AND NOT EXISTS (
SELECT 1 FROM trips tp
WHERE tp.trip_date = p_trip_date
AND tp.vehicle_planned_id = v.id
AND tp.is_locked = true
)
ORDER BY (
SELECT COUNT(*) FROM trips tp
WHERE tp.trip_date = p_trip_date AND tp.vehicle_planned_id = v.id
) ASC, v.created_at ASC
LIMIT 1;

RETURN v_vehicle_id;
END;
$function$
