-- v25 revert: Restore SECURITY DEFINER functions in public schema (batch 1/3: admin + agent + anonymise + check_trip)
-- This replaces the SECURITY INVOKER wrappers with the original SECURITY DEFINER function bodies

CREATE OR REPLACE FUNCTION public.admin_assign_trip(p_trip_id uuid, p_driver_id uuid, p_vehicle_planned_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_role text;
v_trip trips%ROWTYPE;
v_driver_status text;
v_vehicle_status text;
BEGIN
SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
IF v_role NOT IN ('super_admin','admin') THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
SELECT * INTO v_trip FROM trips WHERE id = p_trip_id;
IF NOT FOUND THEN
RETURN jsonb_build_object('ok', false, 'error', 'trip_not_found');
END IF;
IF p_driver_id IS NOT NULL THEN
SELECT status INTO v_driver_status FROM drivers WHERE id = p_driver_id;
IF v_driver_status IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'driver_not_found'); END IF;
IF v_driver_status <> 'active' THEN RETURN jsonb_build_object('ok', false, 'error', 'driver_not_active'); END IF;
END IF;
IF p_vehicle_planned_id IS NOT NULL THEN
SELECT status INTO v_vehicle_status FROM vehicles WHERE id = p_vehicle_planned_id;
IF v_vehicle_status IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_found'); END IF;
IF v_vehicle_status <> 'active' THEN RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_active'); END IF;
END IF;
UPDATE trips SET driver_id = p_driver_id, vehicle_planned_id = p_vehicle_planned_id WHERE id = p_trip_id;
INSERT INTO trip_assignment_history(trip_id, actor_user_id, actor_kind, action, before_driver_id, after_driver_id, before_vehicle_planned_id, after_vehicle_planned_id, before_vehicle_actual_id, after_vehicle_actual_id, reason)
VALUES (p_trip_id, auth.uid(), 'admin', 'assign_driver', v_trip.driver_id, p_driver_id, v_trip.vehicle_planned_id, p_vehicle_planned_id, v_trip.vehicle_actual_id, v_trip.vehicle_actual_id, COALESCE(p_reason,''));
INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
VALUES (auth.uid(), 'trip.assign', 'trips', p_trip_id::text, jsonb_build_object('driver_id', p_driver_id, 'vehicle_planned_id', p_vehicle_planned_id, 'reason', p_reason), true);
IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM v_trip.driver_id THEN
INSERT INTO driver_notifications(driver_id, kind, title, body, metadata)
VALUES (p_driver_id, 'trip_assigned', 'Nouveau trajet assigne', 'Un trajet du ' || v_trip.trip_date::text || ' vous a ete assigne.', jsonb_build_object('trip_id', p_trip_id, 'trip_date', v_trip.trip_date, 'direction', v_trip.direction));
END IF;
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_assign_trip_v2(p_trip_id uuid, p_driver_id uuid, p_vehicle_planned_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_role text;
v_trip trips%ROWTYPE;
v_driver_status text;
v_vehicle_status text;
v_pref_id uuid;
v_warning text := NULL;
v_conflict uuid;
BEGIN
SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
IF v_role NOT IN ('super_admin','admin') THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
SELECT * INTO v_trip FROM trips WHERE id = p_trip_id;
IF NOT FOUND THEN
RETURN jsonb_build_object('ok', false, 'error', 'trip_not_found');
END IF;
IF p_driver_id IS NOT NULL THEN
SELECT status INTO v_driver_status FROM drivers WHERE id = p_driver_id;
IF v_driver_status IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'driver_not_found');
END IF;
IF v_driver_status <> 'active' THEN
RETURN jsonb_build_object('ok', false, 'error', 'driver_not_active');
END IF;
SELECT id INTO v_conflict FROM trips
WHERE trip_date = v_trip.trip_date
AND driver_id = p_driver_id
AND is_locked = true
AND id <> p_trip_id;
IF v_conflict IS NOT NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'driver_locked_by_privatisation');
END IF;
END IF;
IF p_vehicle_planned_id IS NOT NULL THEN
SELECT status INTO v_vehicle_status FROM vehicles WHERE id = p_vehicle_planned_id;
IF v_vehicle_status IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_found');
END IF;
IF v_vehicle_status NOT IN ('active','maintenance') THEN
RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_usable');
END IF;
SELECT id INTO v_conflict FROM trips
WHERE trip_date = v_trip.trip_date
AND vehicle_planned_id = p_vehicle_planned_id
AND is_locked = true
AND id <> p_trip_id;
IF v_conflict IS NOT NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'vehicle_locked_by_privatisation');
END IF;
END IF;
IF v_trip.service_type = 'privatisation' AND v_trip.is_locked = true AND v_trip.origin_booking_id IS NOT NULL THEN
SELECT vehicle_preference_id INTO v_pref_id FROM bookings WHERE id = v_trip.origin_booking_id;
IF v_pref_id IS NOT NULL AND p_vehicle_planned_id IS DISTINCT FROM v_pref_id THEN
RETURN jsonb_build_object('ok', false, 'error', 'vehicle_locked_by_client');
END IF;
END IF;
IF v_trip.service_type = 'privatisation' AND v_trip.origin_booking_id IS NOT NULL THEN
SELECT vehicle_preference_id INTO v_pref_id FROM bookings WHERE id = v_trip.origin_booking_id;
IF v_pref_id IS NOT NULL AND p_vehicle_planned_id IS NOT NULL AND p_vehicle_planned_id <> v_pref_id THEN
v_warning := 'vehicle_mismatch_preference';
END IF;
END IF;
UPDATE trips
SET driver_id = p_driver_id,
vehicle_planned_id = p_vehicle_planned_id
WHERE id = p_trip_id;
INSERT INTO trip_assignment_history(
trip_id, actor_user_id, actor_kind, action,
before_driver_id, after_driver_id,
before_vehicle_planned_id, after_vehicle_planned_id,
before_vehicle_actual_id, after_vehicle_actual_id,
reason
) VALUES (
p_trip_id, auth.uid(), 'admin', 'assign_driver',
v_trip.driver_id, p_driver_id,
v_trip.vehicle_planned_id, p_vehicle_planned_id,
v_trip.vehicle_actual_id, v_trip.vehicle_actual_id,
COALESCE(p_reason,'') || CASE WHEN v_warning IS NOT NULL THEN ' [' || v_warning || ']' ELSE '' END
);
IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM v_trip.driver_id THEN
INSERT INTO driver_notifications(driver_id, kind, title, body, metadata)
VALUES (
p_driver_id,
'trip_assigned',
CASE WHEN v_trip.service_type = 'privatisation' THEN 'Privatisation VIP assignee' ELSE 'Trajet covoiturage assigne' END,
'Trajet du ' || v_trip.trip_date::text || ' (' || v_trip.direction || ') vous a ete assigne.',
jsonb_build_object('trip_id', p_trip_id, 'trip_date', v_trip.trip_date, 'direction', v_trip.direction, 'service_type', v_trip.service_type)
);
END IF;
RETURN jsonb_build_object('ok', true, 'warning', v_warning);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_bulk_update_bookings(p_ids uuid[], p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_count int;
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
IF p_status NOT IN ('confirmed','cancelled','completed','no_show','expired') THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_status');
END IF;
UPDATE bookings SET status = p_status, updated_at = now() WHERE id = ANY(p_ids);
GET DIAGNOSTICS v_count = ROW_COUNT;
RETURN jsonb_build_object('ok', true, 'count', v_count);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_compliance_report(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_data jsonb;
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
SELECT jsonb_build_object(
'period_start', p_from, 'period_end', p_to,
'bookings_total', (SELECT COUNT(*) FROM bookings WHERE trip_date BETWEEN p_from AND p_to),
'bookings_confirmed', (SELECT COUNT(*) FROM bookings WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to),
'incidents', (SELECT COUNT(*) FROM driver_incidents WHERE reported_at BETWEEN p_from AND p_to + 1),
'audit_events', (SELECT COUNT(*) FROM audit_logs WHERE created_at BETWEEN p_from AND p_to + 1),
'revenue', (SELECT COALESCE(SUM(amount),0) FROM bookings WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to),
'ratings_pending_moderation', (SELECT COUNT(*) FROM ratings WHERE moderation_status = 'pending'),
'yellow_card_missing', (SELECT COUNT(*) FROM bookings WHERE has_yellow_card = false AND status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to)
) INTO v_data;
INSERT INTO compliance_reports(period_start, period_end, kind, data, generated_by)
VALUES (p_from, p_to, 'custom', v_data, auth.uid());
RETURN v_data;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_compute_partner_commissions(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_count int;
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
INSERT INTO partner_payouts(partner_id, period_start, period_end, bookings_count, gross_amount, commission_amount, status)
SELECT
b.partner_id, p_from, p_to,
COUNT(*), SUM(b.amount),
(SUM(b.amount * COALESCE(p.commission_pct,0) / 100))::int,
'pending'
FROM bookings b
JOIN accommodation_partners p ON p.id = b.partner_id
WHERE b.partner_id IS NOT NULL
AND b.status IN ('confirmed','completed')
AND b.trip_date BETWEEN p_from AND p_to
GROUP BY b.partner_id;
GET DIAGNOSTICS v_count = ROW_COUNT;
RETURN jsonb_build_object('ok', true, 'payouts_created', v_count);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_confirm_vehicle_actual(p_trip_id uuid, p_vehicle_actual_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_role text;
v_trip trips%ROWTYPE;
v_vehicle_status text;
BEGIN
SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
IF v_role NOT IN ('super_admin','admin') THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
SELECT * INTO v_trip FROM trips WHERE id = p_trip_id;
IF NOT FOUND THEN
RETURN jsonb_build_object('ok', false, 'error', 'trip_not_found');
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
p_trip_id, auth.uid(), 'admin', 'confirm_vehicle_actual',
v_trip.driver_id, v_trip.driver_id,
v_trip.vehicle_planned_id, v_trip.vehicle_planned_id,
v_trip.vehicle_actual_id, p_vehicle_actual_id,
COALESCE(p_reason,'')
);
INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
VALUES (auth.uid(), 'trip.confirm_vehicle_actual', 'trips', p_trip_id::text,
jsonb_build_object('vehicle_actual_id', p_vehicle_actual_id, 'reason', p_reason),
true);
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_delete_driver(p_driver_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
IF NOT EXISTS (
SELECT 1 FROM admin_users WHERE user_id = auth.uid()
) THEN
RAISE EXCEPTION 'Forbidden: caller is not an admin';
END IF;
IF NOT EXISTS (
SELECT 1 FROM drivers WHERE id = p_driver_id
) THEN
RAISE EXCEPTION 'Driver not found';
END IF;
IF EXISTS (
SELECT 1 FROM trips
WHERE is_locked = true
AND driver_id = p_driver_id
) THEN
RAISE EXCEPTION 'Cannot delete: driver is assigned to a locked trip';
END IF;
UPDATE trips SET driver_id = NULL WHERE driver_id = p_driver_id;
UPDATE bookings SET ticket_scanned_by = NULL WHERE ticket_scanned_by = p_driver_id;
UPDATE trip_signatures SET driver_id = NULL WHERE driver_id = p_driver_id;
DELETE FROM ratings WHERE driver_id = p_driver_id;
DELETE FROM drivers WHERE id = p_driver_id;
INSERT INTO audit_logs (action, actor_id, target_type, target_id, detail)
VALUES (
'driver.deleted',
auth.uid(),
'driver',
p_driver_id,
jsonb_build_object('driver_id', p_driver_id)
);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_delete_vehicle(p_vehicle_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
IF NOT EXISTS (
SELECT 1 FROM admin_users WHERE user_id = auth.uid()
) THEN
RAISE EXCEPTION 'Forbidden: caller is not an admin';
END IF;
IF NOT EXISTS (
SELECT 1 FROM vehicles WHERE id = p_vehicle_id
) THEN
RAISE EXCEPTION 'Vehicle not found';
END IF;
IF EXISTS (
SELECT 1 FROM trips
WHERE is_locked = true
AND (vehicle_planned_id = p_vehicle_id
OR vehicle_actual_id = p_vehicle_id
OR preferred_vehicle_id = p_vehicle_id)
) THEN
RAISE EXCEPTION 'Cannot delete: vehicle is assigned to a locked trip';
END IF;
UPDATE trips SET vehicle_planned_id = NULL   WHERE vehicle_planned_id = p_vehicle_id;
UPDATE trips SET vehicle_actual_id = NULL    WHERE vehicle_actual_id = p_vehicle_id;
UPDATE trips SET preferred_vehicle_id = NULL WHERE preferred_vehicle_id = p_vehicle_id;
UPDATE bookings SET vehicle_preference_id = NULL WHERE vehicle_preference_id = p_vehicle_id;
DELETE FROM vehicles WHERE id = p_vehicle_id;
INSERT INTO audit_logs (action, actor_id, target_type, target_id, detail)
VALUES (
'vehicle.deleted',
auth.uid(),
'vehicle',
p_vehicle_id,
jsonb_build_object('vehicle_id', p_vehicle_id)
);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_active_drivers()
 RETURNS TABLE(id uuid, full_name text, rating_avg numeric, rating_count integer)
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
SELECT d.id,
(COALESCE(d.first_name,'') || ' ' || COALESCE(d.last_name,''))::text,
COALESCE(d.rating_avg, 0)::numeric,
COALESCE(d.rating_count, 0)::int
FROM drivers d
WHERE d.status = 'active'
ORDER BY d.first_name, d.last_name;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_active_vehicles()
 RETURNS TABLE(id uuid, label text, status text)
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
SELECT v.id,
(COALESCE(v.make,'') || ' ' || COALESCE(v.model,'') || ' (' || COALESCE(v.plate,'') || ')')::text,
v.status::text
FROM vehicles v
WHERE v.status IN ('active','maintenance')
ORDER BY v.make, v.model;
END;
$function$;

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
$function$;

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
$function$;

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
$function$;

CREATE OR REPLACE FUNCTION public.admin_resolve_incident(p_incident_id uuid, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
UPDATE driver_incidents
SET resolved_at = now(), resolution_notes = COALESCE(p_notes,'')
WHERE id = p_incident_id;
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_revenue_breakdown(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.agent_stats(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.anonymise_booking(p_reference text, p_whatsapp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.check_trip_availability(p_direction text, p_trip_date date, p_passenger_count integer, p_formula text, p_departure_time text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;