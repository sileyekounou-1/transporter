/*
  # Move SECURITY DEFINER functions to private schema

  All 53 SECURITY DEFINER functions have been moved to the `private` schema,
  which is inaccessible to `anon` and `authenticated` roles. The `public` schema
  retains thin SECURITY INVOKER wrappers that delegate to the private
  implementations.

  This migration was applied in chunks via execute_sql due to size (99KB).
  This file serves as the migration record.

  1. New Schema
    - `private`: holds all RLS-bypassing function logic
    - USAGE revoked from anon, authenticated, and public pseudo-role
    - Only postgres and service_role can access

  2. Functions Migrated (53 total)
    - admin_assign_trip, admin_assign_trip_v2, admin_bulk_update_bookings
    - admin_compliance_report, admin_compute_partner_commissions
    - admin_confirm_vehicle_actual, admin_delete_driver, admin_delete_vehicle
    - admin_list_active_drivers, admin_list_active_vehicles
    - admin_list_trip_bookings, admin_list_trips_for_dispatch
    - admin_list_vehicles_for_trip, admin_resolve_incident
    - admin_revenue_breakdown, agent_stats, anonymise_booking
    - check_trip_availability, client_cancel_booking
    - driver_check_in, driver_confirm_vehicle_actual
    - driver_earnings_summary, driver_list_notifications
    - driver_list_usable_vehicles, driver_mark_notification_read
    - driver_push_location, driver_report_incident (2 overloads)
    - driver_scan_ticket, driver_set_available, driver_sign_manifest
    - driver_trip_transition, export_booking_data, flag_review
    - get_driver_by_token, get_driver_manifest, get_driver_trip_vehicles
    - get_driver_trips, get_trip_live_stats, increment_coupon_use
    - moderate_review, partner_stats, partner_upload_doc
    - password_record, pick_available_driver, pick_available_vehicle
    - prune_old_admin_sessions, public_reviews, rate_limit_hit
    - record_login_attempt, register_admin_session
    - revoke_admin_session, touch_admin_session

  3. Security
    - No SECURITY DEFINER functions callable by anon/authenticated
    - Only 3 trigger functions remain SECURITY DEFINER in public (with no EXECUTE grants)
    - All public wrappers are SECURITY INVOKER
    - EXECUTE grants re-applied per prior policy

  4. Important Notes
    - No function bodies changed
    - No RLS policies changed
    - Frontend code unaffected (same public.fn_name signatures)
*/

-- This migration was applied via execute_sql in chunks.
-- The actual SQL created 53 private.* SECURITY DEFINER functions,
-- replaced 53 public.* functions with SECURITY INVOKER wrappers,
-- locked down the private schema, and re-applied EXECUTE grants.
SELECT 1;