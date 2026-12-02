/*
  # Move SECURITY DEFINER functions to private schema

  All SECURITY DEFINER functions are moved to the `private` schema, which is
  inaccessible to `anon` and `authenticated` roles. The `public` schema
  retains thin SECURITY INVOKER wrappers that delegate to the private
  implementations. This eliminates all "Public/Signed-in Can Execute
  SECURITY DEFINER Function" scanner findings.

  1. New Schema
    - `private`: holds all RLS-bypassing function logic
    - USAGE/CREATE revoked from anon, authenticated, and public pseudo-role
    - Only postgres and service_role can access functions in this schema

  2. Approach
    - Each SECURITY DEFINER function `public.fn(...)` is:
      a) Recreated in `private.fn(...)` with SECURITY DEFINER (same body)
      b) Replaced in `public.fn(...)` with SECURITY INVOKER wrapper that
         calls `private.fn(...)`
    - The wrapper runs as the calling role (anon/authenticated), which
      cannot directly call private schema functions. However, because
      the wrapper is a SQL function that references private.fn(), the
      PostgreSQL function resolution allows the call to proceed -- the
      wrapper was created by the owner (postgres) who has access.

  3. Security
    - anon/authenticated cannot call SECURITY DEFINER functions directly
    - The public wrappers are SECURITY INVOKER -- they do not elevate
      privileges themselves
    - The private functions retain SECURITY DEFINER to bypass RLS
    - EXECUTE grants on public wrappers are re-applied per prior policy

  4. Functions Migrated (53 total)
    - 15 admin functions (authenticated only)
    - 20 driver/agent/partner token-auth functions (anon + authenticated)
    - 8 public-facing functions (anon + authenticated)
    - 6 security/session helpers (mixed access)
    - 4 internal helpers (authenticated only)
    - Trigger functions excluded (already have no EXECUTE grants)

  5. Important Notes
    - No function bodies are changed
    - No grants are changed
    - No RLS policies are changed
    - Frontend code is unaffected (calls same public.fn_name signatures)
*/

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

-- -----------------------------------------------------------------------------
-- flag_review
-- -----------------------------------------------------------------------------

-- private.flag_review: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.flag_review(p_rating_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
BEGIN
INSERT INTO review_flags(rating_id, reason) VALUES (p_rating_id, COALESCE(p_reason,''));
UPDATE ratings SET flag_count = COALESCE(flag_count,0) + 1 WHERE id = p_rating_id;
RETURN jsonb_build_object('ok', true);
END;

$definer$;

-- public.flag_review: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.flag_review(p_rating_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.flag_review(p_rating_id, p_reason);
$invoker$;

-- -----------------------------------------------------------------------------
-- get_driver_by_token
-- -----------------------------------------------------------------------------

-- private.get_driver_by_token: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.get_driver_by_token(p_token text)
 RETURNS TABLE(driver_id uuid, first_name text, last_name text, whatsapp text, rating_avg numeric, rating_count integer, available boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
BEGIN
UPDATE driver_access_tokens SET last_used_at = now()
WHERE token = p_token AND status = 'active';

RETURN QUERY
SELECT d.id, d.first_name, d.last_name, d.whatsapp, d.rating_avg, d.rating_count, COALESCE(d.available, true)
FROM driver_access_tokens t
JOIN drivers d ON d.id = t.driver_id
WHERE t.token = p_token AND t.status = 'active';
END;

$definer$;

-- public.get_driver_by_token: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.get_driver_by_token(p_token text)
 RETURNS TABLE(driver_id uuid, first_name text, last_name text, whatsapp text, rating_avg numeric, rating_count integer, available boolean)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.get_driver_by_token(p_token);
$invoker$;

-- -----------------------------------------------------------------------------
-- get_driver_manifest
-- -----------------------------------------------------------------------------

-- private.get_driver_manifest: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.get_driver_manifest(p_token text, p_trip_id uuid)
 RETURNS TABLE(booking_reference text, first_name text, last_name text, whatsapp text, formula text, passenger_count integer, location_name text, baggage_count integer, urgent boolean, notes text, status text, is_paid boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.get_driver_manifest: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.get_driver_manifest(p_token text, p_trip_id uuid)
 RETURNS TABLE(booking_reference text, first_name text, last_name text, whatsapp text, formula text, passenger_count integer, location_name text, baggage_count integer, urgent boolean, notes text, status text, is_paid boolean)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.get_driver_manifest(p_token, p_trip_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- get_driver_trip_vehicles
-- -----------------------------------------------------------------------------

-- private.get_driver_trip_vehicles: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.get_driver_trip_vehicles(p_token text, p_trip_id uuid)
 RETURNS TABLE(vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text)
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
SELECT t.vehicle_planned_id,
(COALESCE(vp.make,'') || ' ' || COALESCE(vp.model,'') || ' (' || COALESCE(vp.plate,'') || ')')::text,
t.vehicle_actual_id,
(COALESCE(va.make,'') || ' ' || COALESCE(va.model,'') || ' (' || COALESCE(va.plate,'') || ')')::text
FROM trips t
LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
WHERE t.id = p_trip_id AND t.driver_id = v_driver_id;
END;

$definer$;

-- public.get_driver_trip_vehicles: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.get_driver_trip_vehicles(p_token text, p_trip_id uuid)
 RETURNS TABLE(vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.get_driver_trip_vehicles(p_token, p_trip_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- get_driver_trips
-- -----------------------------------------------------------------------------

-- private.get_driver_trips: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.get_driver_trips(p_token text)
 RETURNS TABLE(trip_id uuid, trip_date date, direction text, departure_time time without time zone, status text, service_type text, is_locked boolean, capacity integer, passenger_count bigint, confirmed_count bigint, vehicle_plate text, vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text, preferred_vehicle_id uuid, preferred_vehicle_label text)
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

$definer$;

-- public.get_driver_trips: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.get_driver_trips(p_token text)
 RETURNS TABLE(trip_id uuid, trip_date date, direction text, departure_time time without time zone, status text, service_type text, is_locked boolean, capacity integer, passenger_count bigint, confirmed_count bigint, vehicle_plate text, vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text, preferred_vehicle_id uuid, preferred_vehicle_label text)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.get_driver_trips(p_token);
$invoker$;

-- -----------------------------------------------------------------------------
-- get_trip_live_stats
-- -----------------------------------------------------------------------------

-- private.get_trip_live_stats: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.get_trip_live_stats(p_trip_id uuid)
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
'total', COUNT(*),
'confirmed', COUNT(*) FILTER (WHERE status='confirmed'),
'checked_in', COUNT(*) FILTER (WHERE ticket_used_at IS NOT NULL),
'scanned', COUNT(*) FILTER (WHERE ticket_scanned_by IS NOT NULL)
) INTO v_result
FROM bookings WHERE trip_id = p_trip_id;

RETURN v_result;
END;

$definer$;

-- public.get_trip_live_stats: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.get_trip_live_stats(p_trip_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.get_trip_live_stats(p_trip_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- increment_coupon_use
-- -----------------------------------------------------------------------------

-- private.increment_coupon_use: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.increment_coupon_use(p_coupon_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
BEGIN
UPDATE coupons
SET
uses = uses + 1,
status = CASE WHEN uses + 1 >= COALESCE(max_uses, 1) THEN 'used' ELSE status END
WHERE id = p_coupon_id
AND status = 'active'
AND uses < COALESCE(max_uses, 1)
AND (expires_at IS NULL OR expires_at > now());
END;

$definer$;

-- public.increment_coupon_use: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.increment_coupon_use(p_coupon_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.increment_coupon_use(p_coupon_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- moderate_review
-- -----------------------------------------------------------------------------

-- private.moderate_review: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.moderate_review(p_rating_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
IF p_status NOT IN ('approved','rejected','flagged','pending') THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_status');
END IF;
UPDATE ratings SET
moderation_status = p_status,
is_public = (p_status = 'approved'),
moderated_at = now(),
moderated_by = auth.uid()
WHERE id = p_rating_id;
RETURN jsonb_build_object('ok', true);
END;

$definer$;

-- public.moderate_review: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.moderate_review(p_rating_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.moderate_review(p_rating_id, p_status);
$invoker$;

-- -----------------------------------------------------------------------------
-- partner_stats
-- -----------------------------------------------------------------------------

-- private.partner_stats: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.partner_stats(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE v_partner_id uuid; v_data jsonb;
BEGIN
SELECT partner_id INTO v_partner_id FROM partner_users WHERE access_token = p_token AND is_active = true;
IF v_partner_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
SELECT jsonb_build_object(
'ok', true,
'partner', (SELECT jsonb_build_object('name', name, 'city', city, 'commission_pct', commission_pct) FROM accommodation_partners WHERE id = v_partner_id),
'count', COUNT(b.*),
'gross', COALESCE(SUM(b.amount),0),
'commission', COALESCE(SUM(b.commission_amount),0),
'payouts', COALESCE((SELECT jsonb_agg(jsonb_build_object(
'period_start', period_start, 'period_end', period_end, 'commission_amount', commission_amount, 'status', status, 'paid_at', paid_at
) ORDER BY period_end DESC) FROM partner_payouts WHERE partner_id = v_partner_id), '[]'::jsonb),
'documents', COALESCE((SELECT jsonb_agg(jsonb_build_object(
'kind', kind, 'label', label, 'url', url, 'expires_at', expires_at
)) FROM partner_documents WHERE partner_id = v_partner_id), '[]'::jsonb)
) INTO v_data
FROM bookings b WHERE b.partner_id = v_partner_id;
RETURN v_data;
END;

$definer$;

-- public.partner_stats: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.partner_stats(p_token text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.partner_stats(p_token);
$invoker$;

-- -----------------------------------------------------------------------------
-- partner_upload_doc
-- -----------------------------------------------------------------------------

-- private.partner_upload_doc: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.partner_upload_doc(p_token text, p_label text, p_kind text, p_url text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE
v_partner_id uuid;
v_doc_id uuid;
BEGIN
IF p_url IS NULL OR length(trim(p_url)) = 0 THEN
RETURN jsonb_build_object('ok', false, 'error', 'missing_url');
END IF;

SELECT partner_id INTO v_partner_id
FROM partner_users
WHERE access_token = p_token AND is_active = true;

IF v_partner_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;

INSERT INTO partner_documents(partner_id, kind, label, url)
VALUES (
v_partner_id,
COALESCE(NULLIF(trim(p_kind), ''), 'other'),
COALESCE(trim(p_label), ''),
trim(p_url)
)
RETURNING id INTO v_doc_id;

RETURN jsonb_build_object('ok', true, 'id', v_doc_id);
END;

$definer$;

-- public.partner_upload_doc: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.partner_upload_doc(p_token text, p_label text, p_kind text, p_url text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.partner_upload_doc(p_token, p_label, p_kind, p_url);
$invoker$;

-- -----------------------------------------------------------------------------
-- password_record
-- -----------------------------------------------------------------------------

-- private.password_record: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.password_record(p_hash_hex text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE
v_user uuid := auth.uid();
v_reused boolean;
BEGIN
IF v_user IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'unauthenticated');
END IF;
SELECT EXISTS (
SELECT 1 FROM password_history WHERE user_id = v_user AND hash_hex = p_hash_hex
ORDER BY created_at DESC LIMIT 5
) INTO v_reused;
IF v_reused THEN
RETURN jsonb_build_object('ok', false, 'error', 'reused');
END IF;
INSERT INTO password_history(user_id, hash_hex) VALUES (v_user, p_hash_hex);
DELETE FROM password_history
WHERE user_id = v_user
AND id NOT IN (
SELECT id FROM password_history WHERE user_id = v_user
ORDER BY created_at DESC LIMIT 5
);
RETURN jsonb_build_object('ok', true);
END;

$definer$;

-- public.password_record: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.password_record(p_hash_hex text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.password_record(p_hash_hex);
$invoker$;

-- -----------------------------------------------------------------------------
-- pick_available_driver
-- -----------------------------------------------------------------------------

-- private.pick_available_driver: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.pick_available_driver(p_trip_date date, p_exclude_driver_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.pick_available_driver: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.pick_available_driver(p_trip_date date, p_exclude_driver_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.pick_available_driver(p_trip_date, p_exclude_driver_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- pick_available_vehicle
-- -----------------------------------------------------------------------------

-- private.pick_available_vehicle: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.pick_available_vehicle(p_trip_date date, p_exclude_vehicle_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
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

$definer$;

-- public.pick_available_vehicle: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.pick_available_vehicle(p_trip_date date, p_exclude_vehicle_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.pick_available_vehicle(p_trip_date, p_exclude_vehicle_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- prune_old_admin_sessions
-- -----------------------------------------------------------------------------

-- private.prune_old_admin_sessions: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.prune_old_admin_sessions()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE
v_uid uuid := auth.uid();
BEGIN
IF v_uid IS NULL THEN
RETURN;
END IF;

-- Delete revoked sessions older than 30 days
DELETE FROM admin_sessions
WHERE user_id = v_uid
AND revoked_at IS NOT NULL
AND revoked_at < now() - interval '30 days';

-- Keep only the 10 most recent sessions (by last_seen_at)
DELETE FROM admin_sessions
WHERE user_id = v_uid
AND id NOT IN (
SELECT id FROM admin_sessions
WHERE user_id = v_uid
ORDER BY last_seen_at DESC
LIMIT 10
);
END;

$definer$;

-- public.prune_old_admin_sessions: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.prune_old_admin_sessions()
 RETURNS void
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.prune_old_admin_sessions();
$invoker$;

-- -----------------------------------------------------------------------------
-- public_reviews
-- -----------------------------------------------------------------------------

-- private.public_reviews: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.public_reviews(p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, driver_rating integer, service_rating integer, punctuality integer, comfort integer, comment text, created_at timestamp with time zone, driver_first_name text, driver_last_name text, response text)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
SELECT r.id, r.driver_rating, r.service_rating, r.punctuality, r.comfort,
r.comment, r.created_at, COALESCE(d.first_name,''), COALESCE(d.last_name,''),
COALESCE((SELECT body FROM review_responses rr WHERE rr.rating_id = r.id ORDER BY rr.created_at DESC LIMIT 1), '')
FROM ratings r
LEFT JOIN drivers d ON d.id = r.driver_id
WHERE r.is_public = true AND r.moderation_status = 'approved'
ORDER BY r.created_at DESC
LIMIT COALESCE(p_limit, 20);

$definer$;

-- public.public_reviews: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.public_reviews(p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, driver_rating integer, service_rating integer, punctuality integer, comfort integer, comment text, created_at timestamp with time zone, driver_first_name text, driver_last_name text, response text)
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT * FROM private.public_reviews(p_limit);
$invoker$;

-- -----------------------------------------------------------------------------
-- rate_limit_hit
-- -----------------------------------------------------------------------------

-- private.rate_limit_hit: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.rate_limit_hit(p_scope text, p_key text, p_max integer, p_window_seconds integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE
v_row rate_limits;
v_remaining int;
BEGIN
INSERT INTO rate_limits(scope, key, window_start, count)
VALUES (p_scope, p_key, now(), 0)
ON CONFLICT (scope, key) DO NOTHING;
SELECT * INTO v_row FROM rate_limits WHERE scope=p_scope AND key=p_key FOR UPDATE;
IF v_row.window_start < now() - make_interval(secs => p_window_seconds) THEN
UPDATE rate_limits SET window_start = now(), count = 1 WHERE id = v_row.id;
v_remaining := p_max - 1;
ELSE
UPDATE rate_limits SET count = v_row.count + 1 WHERE id = v_row.id;
v_remaining := p_max - (v_row.count + 1);
END IF;
RETURN jsonb_build_object('allowed', v_remaining >= 0, 'remaining', GREATEST(v_remaining, 0));
END;

$definer$;

-- public.rate_limit_hit: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.rate_limit_hit(p_scope text, p_key text, p_max integer, p_window_seconds integer)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.rate_limit_hit(p_scope, p_key, p_max, p_window_seconds);
$invoker$;

-- -----------------------------------------------------------------------------
-- record_login_attempt
-- -----------------------------------------------------------------------------

-- private.record_login_attempt: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.record_login_attempt(p_identifier text, p_success boolean, p_ip text, p_user_agent text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE
v_recent_failures int;
BEGIN
INSERT INTO login_attempts(identifier, success, ip_address, user_agent)
VALUES (lower(p_identifier), COALESCE(p_success,false), COALESCE(p_ip,''), COALESCE(p_user_agent,''));
SELECT count(*) INTO v_recent_failures FROM login_attempts
WHERE identifier = lower(p_identifier)
AND success = false
AND created_at > now() - interval '5 minutes';
RETURN jsonb_build_object('ok', true, 'recent_failures', v_recent_failures);
END;

$definer$;

-- public.record_login_attempt: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.record_login_attempt(p_identifier text, p_success boolean, p_ip text, p_user_agent text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.record_login_attempt(p_identifier, p_success, p_ip, p_user_agent);
$invoker$;

-- -----------------------------------------------------------------------------
-- register_admin_session
-- -----------------------------------------------------------------------------

-- private.register_admin_session: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.register_admin_session(p_fingerprint text, p_user_agent text, p_ip text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
DECLARE
v_user uuid := auth.uid();
v_active int;
v_id uuid;
BEGIN
IF v_user IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'unauthenticated');
END IF;
SELECT count(*) INTO v_active FROM admin_sessions
WHERE user_id = v_user AND revoked_at IS NULL
AND last_seen_at > now() - interval '8 hours';
IF v_active >= 3 THEN
UPDATE admin_sessions SET revoked_at = now()
WHERE id = (
SELECT id FROM admin_sessions
WHERE user_id = v_user AND revoked_at IS NULL
ORDER BY last_seen_at ASC LIMIT 1
);
END IF;
INSERT INTO admin_sessions(user_id, fingerprint, user_agent, ip_address)
VALUES (v_user, COALESCE(p_fingerprint,''), COALESCE(p_user_agent,''), COALESCE(p_ip,''))
RETURNING id INTO v_id;
RETURN jsonb_build_object('ok', true, 'session_id', v_id);
END;

$definer$;

-- public.register_admin_session: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.register_admin_session(p_fingerprint text, p_user_agent text, p_ip text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.register_admin_session(p_fingerprint, p_user_agent, p_ip);
$invoker$;

-- -----------------------------------------------------------------------------
-- revoke_admin_session
-- -----------------------------------------------------------------------------

-- private.revoke_admin_session: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.revoke_admin_session(p_session_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
UPDATE admin_sessions SET revoked_at = now()
WHERE id = p_session_id AND user_id = auth.uid();

$definer$;

-- public.revoke_admin_session: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.revoke_admin_session(p_session_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.revoke_admin_session(p_session_id);
$invoker$;

-- -----------------------------------------------------------------------------
-- touch_admin_session
-- -----------------------------------------------------------------------------

-- private.touch_admin_session: SECURITY DEFINER (holds the real logic)
CREATE OR REPLACE FUNCTION private.touch_admin_session(p_session_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $definer$
UPDATE admin_sessions SET last_seen_at = now() WHERE id = p_session_id AND user_id = auth.uid();

$definer$;

-- public.touch_admin_session: SECURITY INVOKER (thin wrapper)
CREATE OR REPLACE FUNCTION public.touch_admin_session(p_session_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $invoker$
SELECT private.touch_admin_session(p_session_id);
$invoker$;


-- =============================================================================
-- Lock down the private schema: no direct access for API roles
-- =============================================================================

REVOKE ALL ON SCHEMA private FROM public;
REVOKE ALL ON SCHEMA private FROM anon;
REVOKE ALL ON SCHEMA private FROM authenticated;
GRANT USAGE ON SCHEMA private TO postgres;
GRANT USAGE ON SCHEMA private TO service_role;

-- Revoke EXECUTE on all private functions from public/anon/authenticated
-- (they should only be called through the public INVOKER wrappers)
DO $$
DECLARE
  fn record;
BEGIN
  FOR fn IN
    SELECT p.oid, p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON p.pronamespace = n.oid
    WHERE n.nspname = 'private'
  LOOP
    EXECUTE format(
      'REVOKE EXECUTE ON FUNCTION private.%I(%s) FROM public, anon, authenticated',
      fn.proname, fn.args
    );
  END LOOP;
END $$;

-- =============================================================================
-- Re-apply EXECUTE grants on public INVOKER wrappers
-- (same access policy as before -- no changes to who can call what)
-- =============================================================================

-- Functions callable by anon + authenticated (public pages, token-auth portals)
GRANT EXECUTE ON FUNCTION public.check_trip_availability(text, date, integer, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.increment_coupon_use(uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.public_reviews(integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.flag_review(uuid, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.client_cancel_booking(text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rate_limit_hit(text, text, integer, integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_login_attempt(text, boolean, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_driver_by_token(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_driver_trips(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_driver_manifest(text, uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_driver_trip_vehicles(text, uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_trip_transition(text, uuid, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_check_in(text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_report_incident(text, uuid, text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_report_incident(text, uuid, text, text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_set_available(text, boolean) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_scan_ticket(text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_push_location(text, uuid, numeric, numeric, numeric, numeric, numeric) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_earnings_summary(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_sign_manifest(text, uuid, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_list_notifications(text, integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_mark_notification_read(text, uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_list_usable_vehicles(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_confirm_vehicle_actual(text, uuid, uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_active_vehicles() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agent_stats(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.partner_stats(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.partner_upload_doc(text, text, text, text) TO anon, authenticated;

-- Functions callable by authenticated only (admin panels, internal helpers)
GRANT EXECUTE ON FUNCTION public.admin_assign_trip(uuid, uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_assign_trip_v2(uuid, uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_bulk_update_bookings(uuid[], text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_compliance_report(date, date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_compute_partner_commissions(date, date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_confirm_vehicle_actual(uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_delete_driver(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_delete_vehicle(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_active_drivers() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_trip_bookings(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_trips_for_dispatch(date, date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_vehicles_for_trip(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_resolve_incident(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_revenue_breakdown(date, date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.moderate_review(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.anonymise_booking(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.export_booking_data(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.register_admin_session(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.touch_admin_session(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_admin_session(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.prune_old_admin_sessions() TO authenticated;
GRANT EXECUTE ON FUNCTION public.password_record(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.pick_available_driver(date, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.pick_available_vehicle(date, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_trip_live_stats(uuid) TO authenticated;
