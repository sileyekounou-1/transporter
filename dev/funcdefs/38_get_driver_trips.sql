CREATE OR REPLACE FUNCTION public.get_driver_trips(p_token text)
 RETURNS TABLE(trip_id uuid, trip_date date, direction text, departure_time time without time zone, status text, service_type text, is_locked boolean, capacity integer, passenger_count bigint, confirmed_count bigint, vehicle_plate text, vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text, preferred_vehicle_id uuid, preferred_vehicle_label text)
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
SELECT
t.id,
t.trip_date,
t.direction,
t.departure_time,
t.status,
t.service_type,
COALESCE(t.is_locked, false),
COALESCE(t.capacity, 3)::int,
COALESCE((
SELECT SUM(b.passenger_count) FROM bookings b
WHERE b.trip_id = t.id
AND b.formula = t.service_type
AND b.status IN ('confirmed','payment_initiated','pending_payment')
), 0)::bigint,
COALESCE((
SELECT SUM(b.passenger_count) FROM bookings b
WHERE b.trip_id = t.id
AND b.formula = t.service_type
AND b.status = 'confirmed'
), 0)::bigint,
COALESCE(v.plate, '')::text,
t.vehicle_planned_id,
CASE WHEN vp.id IS NULL THEN ''
ELSE (COALESCE(vp.make,'') || ' ' || COALESCE(vp.model,'') || ' (' || COALESCE(vp.plate,'') || ')')
END::text,
t.vehicle_actual_id,
CASE WHEN va.id IS NULL THEN ''
ELSE (COALESCE(va.make,'') || ' ' || COALESCE(va.model,'') || ' (' || COALESCE(va.plate,'') || ')')
END::text,
COALESCE(t.preferred_vehicle_id, ob.vehicle_preference_id),
CASE WHEN vpref.id IS NULL THEN ''
ELSE (COALESCE(vpref.make,'') || ' ' || COALESCE(vpref.model,'') || ' (' || COALESCE(vpref.plate,'') || ')')
END::text
FROM trips t
LEFT JOIN vehicles v  ON v.id = COALESCE(t.vehicle_actual_id, t.vehicle_planned_id)
LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
LEFT JOIN bookings ob ON ob.id = t.origin_booking_id
LEFT JOIN vehicles vpref ON vpref.id = COALESCE(t.preferred_vehicle_id, ob.vehicle_preference_id)
WHERE t.driver_id = v_driver_id
AND t.trip_date >= current_date - interval '1 day'
ORDER BY t.trip_date ASC, t.departure_time ASC;
END;
$function$
