CREATE OR REPLACE FUNCTION public.pick_available_driver(p_trip_date date, p_exclude_driver_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT d.id INTO v_driver_id
FROM drivers d
WHERE d.status = 'active'
AND (p_exclude_driver_id IS NULL OR d.id <> p_exclude_driver_id)
AND NOT EXISTS (
SELECT 1 FROM trips tp
WHERE tp.trip_date = p_trip_date
AND tp.driver_id = d.id
AND tp.is_locked = true
)
ORDER BY (
SELECT COUNT(*) FROM trips tp
WHERE tp.trip_date = p_trip_date AND tp.driver_id = d.id
) ASC, d.created_at ASC
LIMIT 1;

RETURN v_driver_id;
END;
$function$
