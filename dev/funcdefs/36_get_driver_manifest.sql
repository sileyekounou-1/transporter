CREATE OR REPLACE FUNCTION public.get_driver_manifest(p_token text, p_trip_id uuid)
 RETURNS TABLE(booking_reference text, first_name text, last_name text, whatsapp text, formula text, passenger_count integer, location_name text, baggage_count integer, urgent boolean, notes text, status text, is_paid boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
v_service text;
BEGIN
SELECT dat.driver_id INTO v_driver_id
FROM driver_access_tokens dat
WHERE dat.token = p_token AND dat.status = 'active';
IF v_driver_id IS NULL THEN RETURN; END IF;

SELECT service_type INTO v_service FROM trips
WHERE id = p_trip_id AND driver_id = v_driver_id;
IF v_service IS NULL THEN RETURN; END IF;

RETURN QUERY
SELECT
b.reference,
b.first_name,
b.last_name,
b.whatsapp,
b.formula,
b.passenger_count,
COALESCE(l.name, '')::text,
COALESCE(b.baggage_count, 0),
COALESCE(b.urgent, false),
COALESCE(b.notes, '')::text,
b.status,
(b.status = 'confirmed')
FROM bookings b
LEFT JOIN embarkation_locations l ON l.id = b.location_id
WHERE b.trip_id = p_trip_id
AND b.formula = v_service
AND b.status IN ('confirmed','payment_initiated')
ORDER BY (b.status = 'confirmed') DESC, b.created_at ASC;
END;
$function$
