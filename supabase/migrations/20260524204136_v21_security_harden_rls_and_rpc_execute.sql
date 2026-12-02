/*
  # Security hardening: RLS policies and RPC execute permissions

  1. RLS Policy Fixes
    - Replace always-true INSERT policy on `booking_passengers` with a check
      that the referenced booking actually exists (prevents orphan inserts)
    - Replace always-true INSERT policy on `review_flags` with a check
      that the referenced rating exists (prevents orphan flag inserts)
    - Replace always-true INSERT policy on `review_photos` with a check
      that the referenced rating exists (prevents orphan photo inserts)

  2. Trigger / Internal Functions -- Revoke all RPC access
    - `bookings_enforce_service_type` (trigger function, not callable via RPC)
    - `bookings_set_trip_id` (trigger function, not callable via RPC)
    - `handle_privatisation_lock` (trigger function, not callable via RPC)

  3. Admin-Only Functions -- Revoke `anon` execute
    These functions already verify the caller is an admin internally via
    auth.uid() checks, but should not be invocable by unauthenticated users.
    - admin_assign_trip
    - admin_assign_trip_v2
    - admin_bulk_update_bookings
    - admin_compliance_report
    - admin_compute_partner_commissions
    - admin_confirm_vehicle_actual
    - admin_delete_driver
    - admin_delete_vehicle
    - admin_list_active_drivers
    - admin_list_trip_bookings
    - admin_list_trips_for_dispatch
    - admin_list_vehicles_for_trip
    - admin_revenue_breakdown
    - moderate_review
    - prune_old_admin_sessions
    - touch_admin_session
    - revoke_admin_session
    - register_admin_session
    - password_record

  4. Unused / Internal-Only Functions -- Revoke `anon` execute
    These are not called from any public frontend page.
    - admin_resolve_incident
    - anonymise_booking
    - export_booking_data
    - pick_available_driver
    - pick_available_vehicle
    - get_trip_live_stats

  5. Important Notes
    - Functions called from driver/agent/partner portals (token-based auth)
      KEEP anon access because those portals use the anon Supabase client
    - `admin_list_active_vehicles` keeps anon because it is called from
      the driver portal (driver-features.tsx) in addition to admin dispatch
    - Public-facing functions (check_trip_availability, public_reviews, etc.)
      keep anon+authenticated access as they serve unauthenticated users
    - All SECURITY DEFINER functions already have internal authorization
      checks; this migration adds defense-in-depth at the execute level
*/

-- ============================================================
-- PART 1: Fix always-true RLS policies
-- ============================================================

-- 1a. booking_passengers: require that the referenced booking exists
DROP POLICY IF EXISTS "anon insert passengers" ON booking_passengers;
CREATE POLICY "insert passengers for existing booking"
  ON booking_passengers
  FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM bookings WHERE bookings.id = booking_id
    )
  );

-- 1b. review_flags: require that the referenced rating exists
DROP POLICY IF EXISTS "anon flags review" ON review_flags;
CREATE POLICY "flag existing review only"
  ON review_flags
  FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM ratings WHERE ratings.id = rating_id
    )
  );

-- 1c. review_photos: require that the referenced rating exists
DROP POLICY IF EXISTS "anon inserts review photos" ON review_photos;
CREATE POLICY "insert photos for existing review only"
  ON review_photos
  FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM ratings WHERE ratings.id = rating_id
    )
  );

-- ============================================================
-- PART 2: Revoke all execute from trigger / internal functions
-- These are trigger functions and must not be callable via RPC.
-- ============================================================

REVOKE EXECUTE ON FUNCTION bookings_enforce_service_type() FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION bookings_set_trip_id() FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION handle_privatisation_lock() FROM anon, authenticated, public;

-- ============================================================
-- PART 3: Revoke anon execute from admin-only functions
-- These are only called from the authenticated admin panel.
-- ============================================================

-- admin_assign_trip (original v1)
REVOKE EXECUTE ON FUNCTION admin_assign_trip(uuid, uuid, uuid, text) FROM anon;

-- admin_assign_trip_v2
REVOKE EXECUTE ON FUNCTION admin_assign_trip_v2(uuid, uuid, uuid, text) FROM anon;

-- admin_bulk_update_bookings
REVOKE EXECUTE ON FUNCTION admin_bulk_update_bookings(uuid[], text) FROM anon;

-- admin_compliance_report
REVOKE EXECUTE ON FUNCTION admin_compliance_report(date, date) FROM anon;

-- admin_compute_partner_commissions
REVOKE EXECUTE ON FUNCTION admin_compute_partner_commissions(date, date) FROM anon;

-- admin_confirm_vehicle_actual
REVOKE EXECUTE ON FUNCTION admin_confirm_vehicle_actual(uuid, uuid, text) FROM anon;

-- admin_delete_driver
REVOKE EXECUTE ON FUNCTION admin_delete_driver(uuid) FROM anon;

-- admin_delete_vehicle
REVOKE EXECUTE ON FUNCTION admin_delete_vehicle(uuid) FROM anon;

-- admin_list_active_drivers
REVOKE EXECUTE ON FUNCTION admin_list_active_drivers() FROM anon;

-- admin_list_trip_bookings
REVOKE EXECUTE ON FUNCTION admin_list_trip_bookings(uuid) FROM anon;

-- admin_list_trips_for_dispatch
REVOKE EXECUTE ON FUNCTION admin_list_trips_for_dispatch(date, date) FROM anon;

-- admin_list_vehicles_for_trip
REVOKE EXECUTE ON FUNCTION admin_list_vehicles_for_trip(uuid) FROM anon;

-- admin_revenue_breakdown
REVOKE EXECUTE ON FUNCTION admin_revenue_breakdown(date, date) FROM anon;

-- moderate_review
REVOKE EXECUTE ON FUNCTION moderate_review(uuid, text) FROM anon;

-- prune_old_admin_sessions
REVOKE EXECUTE ON FUNCTION prune_old_admin_sessions() FROM anon;

-- touch_admin_session
REVOKE EXECUTE ON FUNCTION touch_admin_session(uuid) FROM anon;

-- revoke_admin_session
REVOKE EXECUTE ON FUNCTION revoke_admin_session(uuid) FROM anon;

-- register_admin_session
REVOKE EXECUTE ON FUNCTION register_admin_session(text, text, text) FROM anon;

-- password_record
REVOKE EXECUTE ON FUNCTION password_record(text) FROM anon;

-- ============================================================
-- PART 4: Revoke anon execute from unused / internal functions
-- ============================================================

-- admin_resolve_incident (admin-only, not called from anon context)
REVOKE EXECUTE ON FUNCTION admin_resolve_incident(uuid, text) FROM anon;

-- anonymise_booking (GDPR helper, admin-only)
REVOKE EXECUTE ON FUNCTION anonymise_booking(text, text) FROM anon;

-- export_booking_data (GDPR helper, admin-only)
REVOKE EXECUTE ON FUNCTION export_booking_data(text, text) FROM anon;

-- pick_available_driver (internal dispatch helper)
REVOKE EXECUTE ON FUNCTION pick_available_driver(date, uuid) FROM anon;

-- pick_available_vehicle (internal dispatch helper)
REVOKE EXECUTE ON FUNCTION pick_available_vehicle(date, uuid) FROM anon;

-- get_trip_live_stats (not used in frontend)
REVOKE EXECUTE ON FUNCTION get_trip_live_stats(uuid) FROM anon;
