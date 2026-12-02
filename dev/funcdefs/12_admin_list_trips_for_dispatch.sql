CREATE OR REPLACE FUNCTION public.admin_list_trips_for_dispatch(p_from_date date DEFAULT NULL::date, p_to_date date DEFAULT NULL::date)
 RETURNS TABLE(trip_id uuid, trip_date date, direction text, departure_time time without time zone, status text, service_type text, origin_booking_id uuid, is_locked boolean, capacity integer, passenger_count bigint, confirmed_count bigint, pending_count bigint, revenue_xof bigint, driver_id uuid, driver_name text, driver_status text, driver_rating numeric, vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text, preferred_vehicle_id uuid, preferred_vehicle_label text)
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
SELECT
t.id,
t.trip_date,
t.direction,
t.departure_time,
t.status,
t.service_type,
t.origin_booking_id,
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
COALESCE((
SELECT SUM(b.passenger_count) FROM bookings b
WHERE b.trip_id = t.id
AND b.formula = t.service_type
AND b.status IN ('payment_initiated','pending_payment')
), 0)::bigint,
COALESCE((
SELECT SUM(b.amount) FROM bookings b
WHERE b.trip_id = t.id
AND b.formula = t.service_type
AND b.status = 'confirmed'
), 0)::bigint,
t.driver_id,
(COALESCE(d.first_name,'') || ' ' || COALESCE(d.last_name,''))::text,
d.status::text,
COALESCE(d.rating_avg, 0)::numeric,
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
LEFT JOIN drivers d ON d.id = t.driver_id
LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
LEFT JOIN bookings ob ON ob.id = t.origin_booking_id
LEFT JOIN vehicles vpref ON vpref.id = COALESCE(t.preferred_vehicle_id, ob.vehicle_preference_id)
WHERE (p_from_date IS NULL OR t.trip_date >= p_from_date)
AND (p_to_date IS NULL OR t.trip_date <= p_to_date)
AND (
t.origin_booking_id IS NOT NULL
OR EXISTS (
SELECT 1 FROM bookings b
WHERE b.trip_id = t.id
AND b.formula = t.service_type
AND b.status NOT IN ('expired','cancelled','rejected')
)
)
ORDER BY t.trip_date ASC, t.departure_time ASC, t.service_type ASC;
END;

$function$
