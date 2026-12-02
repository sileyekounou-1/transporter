/*
  # Revoke public-role EXECUTE on all SECURITY DEFINER functions

  The previous migration (v21) revoked EXECUTE from `anon` directly, but many
  functions still had EXECUTE granted to the `public` pseudo-role. Since all
  Supabase roles (anon, authenticated) inherit from `public`, those functions
  remained callable by anonymous users.

  This migration:
  1. Revokes EXECUTE from `public` on every SECURITY DEFINER function in the
     public schema
  2. Explicitly re-grants EXECUTE only to the roles that legitimately need
     access, based on how each function is actually called in the application

  ## Access categories

  ### anon + authenticated (public pages & token-based portals)
  These are called from unauthenticated contexts (public reservation page,
  driver/agent/partner portals using token-based auth via anon client):
  - check_trip_availability, increment_coupon_use, public_reviews,
    flag_review, client_cancel_booking, list_disabled_days_public
  - get_driver_by_token, get_driver_trips, get_driver_manifest,
    get_driver_trip_vehicles, driver_trip_transition, driver_check_in,
    driver_report_incident (both overloads), driver_set_available,
    driver_scan_ticket, driver_push_location, driver_earnings_summary,
    driver_sign_manifest, driver_list_notifications,
    driver_mark_notification_read, driver_list_usable_vehicles,
    driver_confirm_vehicle_actual, admin_list_active_vehicles
  - agent_stats, partner_stats, partner_upload_doc
  - rate_limit_hit, record_login_attempt (pre-auth security flow)

  ### authenticated only (admin panels & admin security)
  - All admin_* functions (except admin_list_active_vehicles)
  - moderate_review, anonymise_booking, export_booking_data
  - register_admin_session, touch_admin_session, revoke_admin_session,
    prune_old_admin_sessions, password_record
  - pick_available_driver, pick_available_vehicle, get_trip_live_stats

  ### no public access (trigger functions)
  - bookings_enforce_service_type, bookings_set_trip_id,
    handle_privatisation_lock (already handled in v21)
*/

-- ============================================================
-- STEP 1: Revoke EXECUTE from public on ALL security definer
-- functions. This is the nuclear option -- cleans the slate.
-- ============================================================

DO $$
DECLARE
  fn record;
BEGIN
  FOR fn IN
    SELECT p.oid, p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON p.pronamespace = n.oid
    WHERE n.nspname = 'public'
      AND p.prosecdef = true
  LOOP
    EXECUTE format(
      'REVOKE EXECUTE ON FUNCTION public.%I(%s) FROM public',
      fn.proname, fn.args
    );
  END LOOP;
END $$;

-- ============================================================
-- STEP 2: Re-grant to anon + authenticated for functions that
-- need public/token-based access
-- ============================================================

-- Public reservation page
GRANT EXECUTE ON FUNCTION check_trip_availability(text, date, integer, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION increment_coupon_use(uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION list_disabled_days_public(date, date) TO anon, authenticated;

-- Public reviews page
GRANT EXECUTE ON FUNCTION public_reviews(integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION flag_review(uuid, text) TO anon, authenticated;

-- Public booking management
GRANT EXECUTE ON FUNCTION client_cancel_booking(text, text, text) TO anon, authenticated;

-- Pre-auth security flow (called before Supabase Auth login completes)
GRANT EXECUTE ON FUNCTION rate_limit_hit(text, text, integer, integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION record_login_attempt(text, boolean, text, text) TO anon, authenticated;

-- Driver portal (token-based auth, uses anon Supabase client)
GRANT EXECUTE ON FUNCTION get_driver_by_token(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_driver_trips(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_driver_manifest(text, uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_driver_trip_vehicles(text, uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_trip_transition(text, uuid, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_check_in(text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_report_incident(text, uuid, text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_report_incident(text, uuid, text, text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_set_available(text, boolean) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_scan_ticket(text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_push_location(text, uuid, numeric, numeric, numeric, numeric, numeric) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_earnings_summary(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_sign_manifest(text, uuid, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_list_notifications(text, integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_mark_notification_read(text, uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_list_usable_vehicles(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION driver_confirm_vehicle_actual(text, uuid, uuid) TO anon, authenticated;

-- admin_list_active_vehicles is also called from driver portal (anon context)
GRANT EXECUTE ON FUNCTION admin_list_active_vehicles() TO anon, authenticated;

-- Agent portal (token-based auth, uses anon Supabase client)
GRANT EXECUTE ON FUNCTION agent_stats(text) TO anon, authenticated;

-- Partner portal (token-based auth, uses anon Supabase client)
GRANT EXECUTE ON FUNCTION partner_stats(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION partner_upload_doc(text, text, text, text) TO anon, authenticated;

-- ============================================================
-- STEP 3: Re-grant to authenticated ONLY for admin functions
-- (these are called from authenticated Supabase sessions)
-- ============================================================

GRANT EXECUTE ON FUNCTION admin_assign_trip(uuid, uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_assign_trip_v2(uuid, uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_bulk_update_bookings(uuid[], text) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_compliance_report(date, date) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_compute_partner_commissions(date, date) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_confirm_vehicle_actual(uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_delete_driver(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_delete_vehicle(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_list_active_drivers() TO authenticated;
GRANT EXECUTE ON FUNCTION admin_list_trip_bookings(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_list_trips_for_dispatch(date, date) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_list_vehicles_for_trip(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_resolve_incident(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION admin_revenue_breakdown(date, date) TO authenticated;
GRANT EXECUTE ON FUNCTION moderate_review(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION anonymise_booking(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION export_booking_data(text, text) TO authenticated;

-- Admin session management
GRANT EXECUTE ON FUNCTION register_admin_session(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION touch_admin_session(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION revoke_admin_session(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION prune_old_admin_sessions() TO authenticated;
GRANT EXECUTE ON FUNCTION password_record(text) TO authenticated;

-- Internal dispatch helpers (used by other admin functions, but also callable from admin panel)
GRANT EXECUTE ON FUNCTION pick_available_driver(date, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION pick_available_vehicle(date, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION get_trip_live_stats(uuid) TO authenticated;

-- ============================================================
-- STEP 4: Trigger functions remain locked (no grants needed,
-- already handled by v21 -- verify they stay revoked)
-- ============================================================
-- bookings_enforce_service_type, bookings_set_trip_id,
-- handle_privatisation_lock: no grants issued above, so they
-- remain inaccessible via RPC.
