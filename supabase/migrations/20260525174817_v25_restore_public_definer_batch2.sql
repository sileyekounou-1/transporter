-- v25 revert: Restore SECURITY DEFINER functions in public schema (batch 2/3: client + driver + export + flag + get_driver)

CREATE OR REPLACE FUNCTION public.client_cancel_booking(p_reference text, p_whatsapp text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_booking record;
v_hours_to_departure numeric;
BEGIN
SELECT * INTO v_booking FROM bookings
WHERE reference = p_reference AND whatsapp = p_whatsapp
LIMIT 1;
IF v_booking.id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_found');
END IF;
IF v_booking.status IN ('cancelled','expired','completed') THEN
RETURN jsonb_build_object('ok', false, 'error', 'already_finalised');
END IF;
v_hours_to_departure := EXTRACT(EPOCH FROM (
(v_booking.trip_date::timestamp + v_booking.departure_time::interval) - now()
)) / 3600.0;
IF v_hours_to_departure < 24 THEN
RETURN jsonb_build_object('ok', false, 'error', 'too_late', 'hours', v_hours_to_departure);
END IF;
UPDATE bookings
SET status = 'cancelled',
cancelled_at = now(),
cancellation_reason = COALESCE(p_reason,''),
updated_at = now()
WHERE id = v_booking.id;
INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
VALUES ('booking.cancel.self', 'bookings', v_booking.id::text,
jsonb_build_object('reason', p_reason), true);
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_check_in(p_token text, p_booking_ref text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
UPDATE bookings b SET check_in_at = now()
FROM trips t
WHERE b.reference = p_booking_ref
AND b.trip_id = t.id
AND t.driver_id = v_driver_id;
IF NOT FOUND THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_found');
END IF;
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_confirm_vehicle_actual(p_token text, p_trip_id uuid, p_vehicle_actual_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
v_trip trips%ROWTYPE;
v_vehicle_status text;
BEGIN
SELECT driver_id INTO v_driver_id
FROM driver_access_tokens
WHERE token = p_token AND revoked_at IS NULL;
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
SELECT * INTO v_trip FROM trips WHERE id = p_trip_id AND driver_id = v_driver_id;
IF NOT FOUND THEN
RETURN jsonb_build_object('ok', false, 'error', 'trip_not_assigned');
END IF;
SELECT status INTO v_vehicle_status FROM vehicles WHERE id = p_vehicle_actual_id;
IF v_vehicle_status IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_found');
END IF;
IF v_vehicle_status NOT IN ('active','maintenance') THEN
RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_usable');
END IF;
UPDATE trips SET vehicle_actual_id = p_vehicle_actual_id WHERE id = p_trip_id;
INSERT INTO trip_assignment_history(
trip_id, actor_user_id, actor_kind, action,
before_driver_id, after_driver_id,
before_vehicle_planned_id, after_vehicle_planned_id,
before_vehicle_actual_id, after_vehicle_actual_id,
reason
) VALUES (
p_trip_id, NULL, 'driver', 'confirm_vehicle_actual',
v_trip.driver_id, v_trip.driver_id,
v_trip.vehicle_planned_id, v_trip.vehicle_planned_id,
v_trip.vehicle_actual_id, p_vehicle_actual_id,
'driver self-confirm'
);
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_earnings_summary(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_driver_id uuid; v_data jsonb;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
SELECT jsonb_build_object(
'ok', true,
'total_pending', COALESCE(SUM(CASE WHEN status='pending' THEN amount ELSE 0 END),0),
'total_paid', COALESCE(SUM(CASE WHEN status='paid' THEN amount ELSE 0 END),0),
'this_month', COALESCE(SUM(CASE WHEN created_at >= date_trunc('month', now()) THEN amount ELSE 0 END),0),
'items', COALESCE(jsonb_agg(jsonb_build_object(
'id', id, 'amount', amount, 'status', status, 'created_at', created_at, 'paid_at', paid_at, 'note', note
) ORDER BY created_at DESC) FILTER (WHERE id IS NOT NULL), '[]'::jsonb)
) INTO v_data
FROM driver_earnings
WHERE driver_id = v_driver_id;
RETURN v_data;
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_list_notifications(p_token text, p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, kind text, title text, body text, metadata jsonb, read_at timestamp with time zone, created_at timestamp with time zone)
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
SELECT n.id, n.kind, n.title, n.body, n.metadata, n.read_at, n.created_at
FROM driver_notifications n
WHERE n.driver_id = v_driver_id
ORDER BY n.created_at DESC
LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 20), 100));
END;
$function$;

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
$function$;

CREATE OR REPLACE FUNCTION public.driver_mark_notification_read(p_token text, p_notification_id uuid)
 RETURNS jsonb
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
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
UPDATE driver_notifications
SET read_at = now()
WHERE id = p_notification_id AND driver_id = v_driver_id AND read_at IS NULL;
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_push_location(p_token text, p_trip_id uuid, p_lat numeric, p_lng numeric, p_accuracy numeric, p_speed numeric, p_heading numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_driver_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
INSERT INTO driver_locations(driver_id, trip_id, lat, lng, accuracy, speed, heading)
VALUES (v_driver_id, p_trip_id, p_lat, p_lng, COALESCE(p_accuracy,0), COALESCE(p_speed,0), COALESCE(p_heading,0));
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_report_incident(p_token text, p_trip_id uuid, p_kind text, p_severity text, p_description text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
v_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
INSERT INTO driver_incidents(driver_id, trip_id, kind, severity, description)
VALUES (v_driver_id, p_trip_id, COALESCE(p_kind,'other'), COALESCE(p_severity,'low'), COALESCE(p_description,''))
RETURNING id INTO v_id;
UPDATE drivers SET incidents_count = COALESCE(incidents_count,0) + 1 WHERE id = v_driver_id;
RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_report_incident(p_token text, p_trip_id uuid, p_kind text, p_severity text, p_description text, p_attachment_url text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
v_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
INSERT INTO driver_incidents(driver_id, trip_id, kind, severity, description, attachment_url)
VALUES (
v_driver_id,
p_trip_id,
COALESCE(p_kind,'other'),
COALESCE(p_severity,'low'),
COALESCE(p_description,''),
COALESCE(p_attachment_url,'')
)
RETURNING id INTO v_id;
UPDATE drivers SET incidents_count = COALESCE(incidents_count,0) + 1 WHERE id = v_driver_id;
RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_scan_ticket(p_token text, p_reference text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_driver_id uuid; v_booking record;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
SELECT b.* INTO v_booking FROM bookings b WHERE b.reference = p_reference LIMIT 1;
IF v_booking.id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_found');
END IF;
IF v_booking.status NOT IN ('confirmed','completed') THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_confirmed', 'status', v_booking.status);
END IF;
IF v_booking.ticket_valid_until IS NOT NULL AND v_booking.ticket_valid_until < now() THEN
RETURN jsonb_build_object('ok', false, 'error', 'expired');
END IF;
IF v_booking.ticket_used_at IS NOT NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'already_used', 'used_at', v_booking.ticket_used_at);
END IF;
UPDATE bookings SET
ticket_used_at = now(),
ticket_scanned_by = v_driver_id,
check_in_at = COALESCE(check_in_at, now()),
updated_at = now()
WHERE id = v_booking.id;
RETURN jsonb_build_object('ok', true,
'booking', jsonb_build_object(
'reference', v_booking.reference,
'first_name', v_booking.first_name,
'last_name', v_booking.last_name,
'passenger_count', v_booking.passenger_count,
'formula', v_booking.formula
));
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_set_available(p_token text, p_available boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
UPDATE drivers SET available = COALESCE(p_available, true) WHERE id = v_driver_id;
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_sign_manifest(p_token text, p_trip_id uuid, p_signature text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_driver_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
INSERT INTO trip_signatures(trip_id, driver_id, signature_data)
VALUES (p_trip_id, v_driver_id, COALESCE(p_signature,''));
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_trip_transition(p_token text, p_trip_id uuid, p_action text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
IF NOT EXISTS (SELECT 1 FROM trips WHERE id = p_trip_id AND driver_id = v_driver_id) THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_your_trip');
END IF;
IF p_action = 'start' THEN
UPDATE trips SET status='in_progress', actual_departure=now() WHERE id=p_trip_id;
ELSIF p_action = 'end' THEN
UPDATE trips SET status='done', actual_arrival=now() WHERE id=p_trip_id;
ELSE
RETURN jsonb_build_object('ok', false, 'error', 'invalid_action');
END IF;
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.export_booking_data(p_reference text, p_whatsapp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_data jsonb;
BEGIN
SELECT to_jsonb(b.*) INTO v_data
FROM bookings b
WHERE b.reference = p_reference AND b.whatsapp = p_whatsapp
LIMIT 1;
IF v_data IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_found');
END IF;
RETURN jsonb_build_object('ok', true, 'booking', v_data);
END;
$function$;

CREATE OR REPLACE FUNCTION public.flag_review(p_rating_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
INSERT INTO review_flags(rating_id, reason) VALUES (p_rating_id, COALESCE(p_reason,''));
UPDATE ratings SET flag_count = COALESCE(flag_count,0) + 1 WHERE id = p_rating_id;
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_driver_by_token(p_token text)
 RETURNS TABLE(driver_id uuid, first_name text, last_name text, whatsapp text, rating_avg numeric, rating_count integer, available boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
UPDATE driver_access_tokens SET last_used_at = now()
WHERE token = p_token AND status = 'active';
RETURN QUERY
SELECT d.id, d.first_name, d.last_name, d.whatsapp, d.rating_avg, d.rating_count, COALESCE(d.available, true)
FROM driver_access_tokens t
JOIN drivers d ON d.id = t.driver_id
WHERE t.token = p_token AND t.status = 'active';
END;
$function$;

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
$function$;