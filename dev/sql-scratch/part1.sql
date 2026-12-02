-- =============================================================================
-- Migration: Move SECURITY DEFINER logic to private schema, public = thin wrappers
-- Generated: 2026-05-24
-- =============================================================================

-- Ensure private schema exists
CREATE SCHEMA IF NOT EXISTS private;

-- -----------------------------------------------------------------------------
-- admin_assign_trip
-- -----------------------------------------------------------------------------

-- private.admin_assign_trip: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_assign_trip(p_trip_id uuid, p_driver_id uuid, p_vehicle_planned_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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
IF v_driver_status IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'driver_not_found');
END IF;
IF v_driver_status <> 'active' THEN
RETURN jsonb_build_object('ok', false, 'error', 'driver_not_active');
END IF;
END IF;

IF p_vehicle_planned_id IS NOT NULL THEN
SELECT status INTO v_vehicle_status FROM vehicles WHERE id = p_vehicle_planned_id;
IF v_vehicle_status IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_found');
END IF;
IF v_vehicle_status <> 'active' THEN
RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_active');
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
COALESCE(p_reason,'')
);

INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
VALUES (auth.uid(), 'trip.assign', 'trips', p_trip_id::text,
jsonb_build_object('driver_id', p_driver_id, 'vehicle_planned_id', p_vehicle_planned_id, 'reason', p_reason),
true);

IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM v_trip.driver_id THEN
INSERT INTO driver_notifications(driver_id, kind, title, body, metadata)
VALUES (
p_driver_id,
'trip_assigned',
'Nouveau trajet assigne',
'Un trajet du ' || v_trip.trip_date::text || ' vous a ete assigne.',
jsonb_build_object('trip_id', p_trip_id, 'trip_date', v_trip.trip_date, 'direction', v_trip.direction)
);
END IF;

RETURN jsonb_build_object('ok', true);
END;

$definer$;

-- public.admin_assign_trip: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_assign_trip(p_trip_id uuid, p_driver_id uuid, p_vehicle_planned_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_assign_trip(p_trip_id, p_driver_id, p_vehicle_planned_id, p_reason);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_assign_trip_v2
-- -----------------------------------------------------------------------------

-- private.admin_assign_trip_v2: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_assign_trip_v2(p_trip_id uuid, p_driver_id uuid, p_vehicle_planned_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

-- Protéger le véhicule imposé par le client sur une privatisation verrouillée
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

$definer$;

-- public.admin_assign_trip_v2: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_assign_trip_v2(p_trip_id uuid, p_driver_id uuid, p_vehicle_planned_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_assign_trip_v2(p_trip_id, p_driver_id, p_vehicle_planned_id, p_reason);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_bulk_update_bookings
-- -----------------------------------------------------------------------------

-- private.admin_bulk_update_bookings: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_bulk_update_bookings(p_ids uuid[], p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.admin_bulk_update_bookings: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_bulk_update_bookings(p_ids uuid[], p_status text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_bulk_update_bookings(p_ids, p_status);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_compliance_report
-- -----------------------------------------------------------------------------

-- private.admin_compliance_report: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_compliance_report(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.admin_compliance_report: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_compliance_report(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_compliance_report(p_from, p_to);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_compute_partner_commissions
-- -----------------------------------------------------------------------------

-- private.admin_compute_partner_commissions: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_compute_partner_commissions(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.admin_compute_partner_commissions: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_compute_partner_commissions(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_compute_partner_commissions(p_from, p_to);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_confirm_vehicle_actual
-- -----------------------------------------------------------------------------

-- private.admin_confirm_vehicle_actual: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_confirm_vehicle_actual(p_trip_id uuid, p_vehicle_actual_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.admin_confirm_vehicle_actual: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_confirm_vehicle_actual(p_trip_id uuid, p_vehicle_actual_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_confirm_vehicle_actual(p_trip_id, p_vehicle_actual_id, p_reason);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_delete_driver
-- -----------------------------------------------------------------------------

-- private.admin_delete_driver: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_delete_driver(p_driver_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
BEGIN
-- Verify caller is admin
IF NOT EXISTS (
SELECT 1 FROM admin_users WHERE user_id = auth.uid()
) THEN
RAISE EXCEPTION 'Forbidden: caller is not an admin';
END IF;

-- Verify driver exists
IF NOT EXISTS (
SELECT 1 FROM drivers WHERE id = p_driver_id
) THEN
RAISE EXCEPTION 'Driver not found';
END IF;

-- Block if any locked trip references this driver
IF EXISTS (
SELECT 1 FROM trips
WHERE is_locked = true
AND driver_id = p_driver_id
) THEN
RAISE EXCEPTION 'Cannot delete: driver is assigned to a locked trip';
END IF;

-- Nullify FK references (NO ACTION constraints)
UPDATE trips SET driver_id = NULL WHERE driver_id = p_driver_id;
UPDATE bookings SET ticket_scanned_by = NULL WHERE ticket_scanned_by = p_driver_id;
UPDATE trip_signatures SET driver_id = NULL WHERE driver_id = p_driver_id;
DELETE FROM ratings WHERE driver_id = p_driver_id;

-- CASCADE tables (driver_access_tokens, driver_incidents, driver_locations,
-- driver_earnings, driver_notifications) are auto-deleted by FK CASCADE

-- Delete the driver
DELETE FROM drivers WHERE id = p_driver_id;

-- Audit log
INSERT INTO audit_logs (action, actor_id, target_type, target_id, detail)
VALUES (
'driver.deleted',
auth.uid(),
'driver',
p_driver_id,
jsonb_build_object('driver_id', p_driver_id)
);
END;

$definer$;

-- public.admin_delete_driver: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_delete_driver(p_driver_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_delete_driver(p_driver_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_delete_vehicle
-- -----------------------------------------------------------------------------

-- private.admin_delete_vehicle: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_delete_vehicle(p_vehicle_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
BEGIN
-- Verify caller is admin
IF NOT EXISTS (
SELECT 1 FROM admin_users WHERE user_id = auth.uid()
) THEN
RAISE EXCEPTION 'Forbidden: caller is not an admin';
END IF;

-- Verify vehicle exists
IF NOT EXISTS (
SELECT 1 FROM vehicles WHERE id = p_vehicle_id
) THEN
RAISE EXCEPTION 'Vehicle not found';
END IF;

-- Block if any locked trip references this vehicle
IF EXISTS (
SELECT 1 FROM trips
WHERE is_locked = true
AND (vehicle_planned_id = p_vehicle_id
OR vehicle_actual_id = p_vehicle_id
OR preferred_vehicle_id = p_vehicle_id)
) THEN
RAISE EXCEPTION 'Cannot delete: vehicle is assigned to a locked trip';
END IF;

-- Nullify FK references
UPDATE trips SET vehicle_planned_id = NULL   WHERE vehicle_planned_id = p_vehicle_id;
UPDATE trips SET vehicle_actual_id = NULL    WHERE vehicle_actual_id = p_vehicle_id;
UPDATE trips SET preferred_vehicle_id = NULL WHERE preferred_vehicle_id = p_vehicle_id;
UPDATE bookings SET vehicle_preference_id = NULL WHERE vehicle_preference_id = p_vehicle_id;

-- Delete the vehicle
DELETE FROM vehicles WHERE id = p_vehicle_id;

-- Audit log
INSERT INTO audit_logs (action, actor_id, target_type, target_id, detail)
VALUES (
'vehicle.deleted',
auth.uid(),
'vehicle',
p_vehicle_id,
jsonb_build_object('vehicle_id', p_vehicle_id)
);
END;

$definer$;

-- public.admin_delete_vehicle: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_delete_vehicle(p_vehicle_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.admin_delete_vehicle(p_vehicle_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_list_active_drivers
-- -----------------------------------------------------------------------------

-- private.admin_list_active_drivers: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_list_active_drivers()
 RETURNS TABLE(id uuid, full_name text, rating_avg numeric, rating_count integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.admin_list_active_drivers: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_list_active_drivers()
 RETURNS TABLE(id uuid, full_name text, rating_avg numeric, rating_count integer)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.admin_list_active_drivers();
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_list_active_vehicles
-- -----------------------------------------------------------------------------

-- private.admin_list_active_vehicles: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_list_active_vehicles()
 RETURNS TABLE(id uuid, label text, status text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.admin_list_active_vehicles: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_list_active_vehicles()
 RETURNS TABLE(id uuid, label text, status text)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.admin_list_active_vehicles();
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_list_trip_bookings
-- -----------------------------------------------------------------------------

-- private.admin_list_trip_bookings: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_list_trip_bookings(p_trip_id uuid)
 RETURNS TABLE(booking_id uuid, reference text, first_name text, last_name text, whatsapp text, passenger_count integer, formula text, status text, amount integer, urgent boolean, location_name text, baggage_count integer, notes text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.admin_list_trip_bookings: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_list_trip_bookings(p_trip_id uuid)
 RETURNS TABLE(booking_id uuid, reference text, first_name text, last_name text, whatsapp text, passenger_count integer, formula text, status text, amount integer, urgent boolean, location_name text, baggage_count integer, notes text, created_at timestamp with time zone)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.admin_list_trip_bookings(p_trip_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_list_trips_for_dispatch
-- -----------------------------------------------------------------------------

-- private.admin_list_trips_for_dispatch: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_list_trips_for_dispatch(p_from_date date DEFAULT NULL::date, p_to_date date DEFAULT NULL::date)
 RETURNS TABLE(trip_id uuid, trip_date date, direction text, departure_time time without time zone, status text, service_type text, origin_booking_id uuid, is_locked boolean, capacity integer, passenger_count bigint, confirmed_count bigint, pending_count bigint, revenue_xof bigint, driver_id uuid, driver_name text, driver_status text, driver_rating numeric, vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text, preferred_vehicle_id uuid, preferred_vehicle_label text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.admin_list_trips_for_dispatch: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_list_trips_for_dispatch(p_from_date date DEFAULT NULL::date, p_to_date date DEFAULT NULL::date)
 RETURNS TABLE(trip_id uuid, trip_date date, direction text, departure_time time without time zone, status text, service_type text, origin_booking_id uuid, is_locked boolean, capacity integer, passenger_count bigint, confirmed_count bigint, pending_count bigint, revenue_xof bigint, driver_id uuid, driver_name text, driver_status text, driver_rating numeric, vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text, preferred_vehicle_id uuid, preferred_vehicle_label text)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.admin_list_trips_for_dispatch(p_from_date, p_to_date);
$invoker$;

-- -----------------------------------------------------------------------------
-- admin_list_vehicles_for_trip
-- -----------------------------------------------------------------------------

-- private.admin_list_vehicles_for_trip: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.admin_list_vehicles_for_trip(p_trip_id uuid)
 RETURNS TABLE(id uuid, label text, status text, is_preferred boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.admin_list_vehicles_for_trip: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.admin_list_vehicles_for_trip(p_trip_id uuid)
 RETURNS TABLE(id uuid, label text, status text, is_preferred boolean)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.admin_list_vehicles_for_trip(p_trip_id);
$invoker$;

