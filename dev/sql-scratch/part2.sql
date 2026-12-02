-- -----------------------------------------------------------------------------
-- admin_resolve_incident
-- -----------------------------------------------------------------------------

-- private.admin_resolve_incident: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_resolve_incident(p_incident_id uuid, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
UPDATE driver_incidents
SET resolved_at = now(), resolution_notes = COALESCE(p_notes,'')
WHERE id = p_incident_id;
RETURN jsonb_build_object('ok', true);
END;

$definer$;

-- public.admin_resolve_incident: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_resolve_incident(p_incident_id uuid, p_notes text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_resolve_incident(p_incident_id, p_notes);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_revenue_breakdown
-- -----------------------------------------------------------------------------

-- private.admin_revenue_breakdown: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_revenue_breakdown(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE
v_role text;
v_result jsonb;
BEGIN
SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
IF v_role IS NULL OR v_role NOT IN ('super_admin', 'admin') THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;

SELECT jsonb_build_object(
'by_formula', (SELECT jsonb_object_agg(formula, total) FROM (
SELECT formula, SUM(amount) AS total FROM bookings
WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to
GROUP BY formula
) x),
'by_direction', (SELECT jsonb_object_agg(direction, total) FROM (
SELECT direction, SUM(amount) AS total FROM bookings
WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to
GROUP BY direction
) x),
'by_day', (SELECT jsonb_agg(jsonb_build_object('day', d, 'total', total) ORDER BY d) FROM (
SELECT trip_date AS d, SUM(amount) AS total FROM bookings
WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to
GROUP BY trip_date
) x)
) INTO v_result;

RETURN v_result;
END;

$definer$;

-- public.admin_revenue_breakdown: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_revenue_breakdown(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_revenue_breakdown(p_from, p_to);
$invoker$;

-- -----------------------------------------------------------------------------
-- agent_stats
-- -----------------------------------------------------------------------------

-- private.agent_stats: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.agent_stats(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE v_agent record; v_data jsonb;
BEGIN
SELECT * INTO v_agent FROM agent_profiles WHERE access_token = p_token AND is_active = true;
IF v_agent.id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
SELECT jsonb_build_object(
'ok', true,
'agent', jsonb_build_object('name', v_agent.name, 'code', v_agent.code, 'commission_pct', v_agent.commission_pct),
'count', COUNT(*),
'confirmed', COUNT(*) FILTER (WHERE status='confirmed'),
'completed', COUNT(*) FILTER (WHERE status='completed'),
'gross', COALESCE(SUM(amount) FILTER (WHERE status IN ('confirmed','completed')), 0),
'commission', COALESCE(SUM(commission_amount) FILTER (WHERE status IN ('confirmed','completed')), 0),
'items', COALESCE(jsonb_agg(jsonb_build_object(
'reference', reference, 'status', status, 'amount', amount, 'trip_date', trip_date,
'direction', direction, 'created_at', created_at, 'commission_amount', commission_amount
) ORDER BY created_at DESC) FILTER (WHERE id IS NOT NULL), '[]'::jsonb)
) INTO v_data
FROM bookings WHERE agent_code = v_agent.code;
RETURN v_data;
END;

$definer$;

-- public.agent_stats: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.agent_stats(p_token text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.agent_stats(p_token);
$invoker$;

-- -----------------------------------------------------------------------------
-- anonymise_booking
-- -----------------------------------------------------------------------------

-- private.anonymise_booking: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.anonymise_booking(p_reference text, p_whatsapp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE
v_id uuid;
BEGIN
SELECT id INTO v_id FROM bookings
WHERE reference = p_reference AND whatsapp = p_whatsapp
LIMIT 1;
IF v_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_found');
END IF;
UPDATE bookings SET
first_name = 'Anonymised',
last_name = v_id::text,
nationality = '',
whatsapp = '',
email = '',
emergency_contact = '',
notes = '',
id_document_url = '',
yellow_card_url = '',
updated_at = now()
WHERE id = v_id;
INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
VALUES ('booking.anonymise', 'bookings', v_id::text, '{}'::jsonb, true);
RETURN jsonb_build_object('ok', true);
END;

$definer$;

-- public.anonymise_booking: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.anonymise_booking(p_reference text, p_whatsapp text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.anonymise_booking(p_reference, p_whatsapp);
$invoker$;

-- -----------------------------------------------------------------------------
-- check_trip_availability
-- -----------------------------------------------------------------------------

-- private.check_trip_availability: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.check_trip_availability(p_direction text, p_trip_date date, p_passenger_count integer, p_formula text, p_departure_time text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE
v_tz text;
v_today date;
v_now_min int;
v_hour int;
v_min int;
v_slot_min int;
v_seats_used int;
v_conflict int;
v_capacity constant int := 3;
BEGIN
IF p_direction NOT IN ('cotonou_to_lome','lome_to_cotonou') THEN
RETURN jsonb_build_object('ok', false, 'reason', 'invalid_direction');
END IF;

v_tz := CASE WHEN p_direction = 'cotonou_to_lome' THEN 'Africa/Porto-Novo' ELSE 'Africa/Lome' END;
v_today := (now() AT TIME ZONE v_tz)::date;

IF p_trip_date < v_today THEN
RETURN jsonb_build_object('ok', false, 'reason', 'past_date');
END IF;

-- Same-day past-time check (for privatisation uses p_departure_time; otherwise uses direction default)
IF p_trip_date = v_today THEN
v_now_min := EXTRACT(HOUR FROM (now() AT TIME ZONE v_tz))::int * 60
+ EXTRACT(MINUTE FROM (now() AT TIME ZONE v_tz))::int;
IF p_departure_time IS NOT NULL AND p_departure_time <> '' THEN
v_hour := split_part(p_departure_time, ':', 1)::int;
v_min := COALESCE(NULLIF(split_part(p_departure_time, ':', 2), ''), '0')::int;
v_slot_min := v_hour * 60 + v_min;
IF v_slot_min <= v_now_min THEN
RETURN jsonb_build_object('ok', false, 'reason', 'past_time');
END IF;
END IF;
END IF;

IF p_formula = 'privatisation' THEN
IF p_departure_time IS NULL OR p_departure_time = '' THEN
RETURN jsonb_build_object('ok', false, 'reason', 'time_required');
END IF;
v_hour := split_part(p_departure_time, ':', 1)::int;
SELECT count(*) INTO v_conflict
FROM bookings b
WHERE b.direction = p_direction
AND b.trip_date = p_trip_date
AND b.formula = 'privatisation'
AND b.status IN ('confirmed','payment_initiated','pending_payment')
AND EXTRACT(HOUR FROM (b.departure_time)::time) = v_hour;
IF v_conflict > 0 THEN
RETURN jsonb_build_object('ok', false, 'reason', 'slot_taken', 'remaining', 0);
END IF;
RETURN jsonb_build_object('ok', true, 'remaining', 1);
ELSE
SELECT COALESCE(SUM(passenger_count), 0) INTO v_seats_used
FROM bookings b
WHERE b.direction = p_direction
AND b.trip_date = p_trip_date
AND b.formula = 'covoiturage'
AND b.status IN ('confirmed','payment_initiated','pending_payment');
IF v_seats_used + COALESCE(p_passenger_count, 1) > v_capacity THEN
RETURN jsonb_build_object('ok', false, 'reason', 'full', 'remaining', GREATEST(0, v_capacity - v_seats_used));
END IF;
RETURN jsonb_build_object('ok', true, 'remaining', v_capacity - v_seats_used - COALESCE(p_passenger_count, 1));
END IF;
END;

$definer$;

-- public.check_trip_availability: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.check_trip_availability(p_direction text, p_trip_date date, p_passenger_count integer, p_formula text, p_departure_time text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.check_trip_availability(p_direction, p_trip_date, p_passenger_count, p_formula, p_departure_time);
$invoker$;

-- -----------------------------------------------------------------------------
-- client_cancel_booking
-- -----------------------------------------------------------------------------

-- private.client_cancel_booking: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.client_cancel_booking(p_reference text, p_whatsapp text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.client_cancel_booking: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.client_cancel_booking(p_reference text, p_whatsapp text, p_reason text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.client_cancel_booking(p_reference, p_whatsapp, p_reason);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_check_in
-- -----------------------------------------------------------------------------

-- private.driver_check_in: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_check_in(p_token text, p_booking_ref text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_check_in: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_check_in(p_token text, p_booking_ref text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_check_in(p_token, p_booking_ref);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_confirm_vehicle_actual
-- -----------------------------------------------------------------------------

-- private.driver_confirm_vehicle_actual: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_confirm_vehicle_actual(p_token text, p_trip_id uuid, p_vehicle_actual_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_confirm_vehicle_actual: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_confirm_vehicle_actual(p_token text, p_trip_id uuid, p_vehicle_actual_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_confirm_vehicle_actual(p_token, p_trip_id, p_vehicle_actual_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_earnings_summary
-- -----------------------------------------------------------------------------

-- private.driver_earnings_summary: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_earnings_summary(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_earnings_summary: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_earnings_summary(p_token text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_earnings_summary(p_token);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_list_notifications
-- -----------------------------------------------------------------------------

-- private.driver_list_notifications: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_list_notifications(p_token text, p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, kind text, title text, body text, metadata jsonb, read_at timestamp with time zone, created_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_list_notifications: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_list_notifications(p_token text, p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, kind text, title text, body text, metadata jsonb, read_at timestamp with time zone, created_at timestamp with time zone)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.driver_list_notifications(p_token, p_limit);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_list_usable_vehicles
-- -----------------------------------------------------------------------------

-- private.driver_list_usable_vehicles: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_list_usable_vehicles(p_token text)
 RETURNS TABLE(id uuid, label text, status text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_list_usable_vehicles: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_list_usable_vehicles(p_token text)
 RETURNS TABLE(id uuid, label text, status text)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.driver_list_usable_vehicles(p_token);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_mark_notification_read
-- -----------------------------------------------------------------------------

-- private.driver_mark_notification_read: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_mark_notification_read(p_token text, p_notification_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_mark_notification_read: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_mark_notification_read(p_token text, p_notification_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_mark_notification_read(p_token, p_notification_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_push_location
-- -----------------------------------------------------------------------------

-- private.driver_push_location: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_push_location(p_token text, p_trip_id uuid, p_lat numeric, p_lng numeric, p_accuracy numeric, p_speed numeric, p_heading numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_push_location: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_push_location(p_token text, p_trip_id uuid, p_lat numeric, p_lng numeric, p_accuracy numeric, p_speed numeric, p_heading numeric)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_push_location(p_token, p_trip_id, p_lat, p_lng, p_accuracy, p_speed, p_heading);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_report_incident
-- -----------------------------------------------------------------------------

-- private.driver_report_incident: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_report_incident(p_token text, p_trip_id uuid, p_kind text, p_severity text, p_description text, p_attachment_url text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_report_incident: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_report_incident(p_token text, p_trip_id uuid, p_kind text, p_severity text, p_description text, p_attachment_url text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_report_incident(p_token, p_trip_id, p_kind, p_severity, p_description, p_attachment_url);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_report_incident
-- -----------------------------------------------------------------------------

-- private.driver_report_incident: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_report_incident(p_token text, p_trip_id uuid, p_kind text, p_severity text, p_description text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_report_incident: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_report_incident(p_token text, p_trip_id uuid, p_kind text, p_severity text, p_description text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_report_incident(p_token, p_trip_id, p_kind, p_severity, p_description);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_scan_ticket
-- -----------------------------------------------------------------------------

-- private.driver_scan_ticket: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_scan_ticket(p_token text, p_reference text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_scan_ticket: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_scan_ticket(p_token text, p_reference text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_scan_ticket(p_token, p_reference);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_set_available
-- -----------------------------------------------------------------------------

-- private.driver_set_available: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_set_available(p_token text, p_available boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_set_available: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_set_available(p_token text, p_available boolean)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_set_available(p_token, p_available);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_sign_manifest
-- -----------------------------------------------------------------------------

-- private.driver_sign_manifest: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_sign_manifest(p_token text, p_trip_id uuid, p_signature text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_sign_manifest: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_sign_manifest(p_token text, p_trip_id uuid, p_signature text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_sign_manifest(p_token, p_trip_id, p_signature);
$invoker$;

-- -----------------------------------------------------------------------------
-- driver_trip_transition
-- -----------------------------------------------------------------------------

-- private.driver_trip_transition: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.driver_trip_transition(p_token text, p_trip_id uuid, p_action text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.driver_trip_transition: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.driver_trip_transition(p_token text, p_trip_id uuid, p_action text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.driver_trip_transition(p_token, p_trip_id, p_action);
$invoker$;

-- -----------------------------------------------------------------------------
-- export_booking_data
-- -----------------------------------------------------------------------------

-- private.export_booking_data: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.export_booking_data(p_reference text, p_whatsapp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.export_booking_data: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.export_booking_data(p_reference text, p_whatsapp text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.export_booking_data(p_reference, p_whatsapp);
$invoker$;

