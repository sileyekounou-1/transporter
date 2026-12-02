CREATE OR REPLACE FUNCTION public.admin_list_trip_bookings(p_trip_id uuid)
 RETURNS TABLE(booking_id uuid, reference text, first_name text, last_name text, whatsapp text, passenger_count integer, formula text, status text, amount integer, urgent boolean, location_name text, baggage_count integer, notes text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_role text;
v_service text;
BEGIN
SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
IF v_role NOT IN ('super_admin','admin','agent') THEN RETURN; END IF;

SELECT service_type INTO v_service FROM trips WHERE id = p_trip_id;
IF v_service IS NULL THEN RETURN; END IF;

RETURN QUERY
SELECT
b.id,
b.reference,
b.first_name,
b.last_name,
b.whatsapp,
b.passenger_count,
b.formula,
b.status,
COALESCE(b.amount, 0),
COALESCE(b.urgent, false),
COALESCE(l.name, '')::text,
COALESCE(b.baggage_count, 0),
COALESCE(b.notes, '')::text,
b.created_at
FROM bookings b
LEFT JOIN embarkation_locations l ON l.id = b.location_id
WHERE b.trip_id = p_trip_id
AND b.formula = v_service
AND b.status NOT IN ('expired','cancelled','rejected')
ORDER BY
CASE b.status
WHEN 'confirmed' THEN 1
WHEN 'payment_initiated' THEN 2
WHEN 'pending_payment' THEN 3
ELSE 9
END,
b.created_at ASC;
END;

$function$
