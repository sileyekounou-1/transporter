-- v25 revert: Re-apply v22 REVOKE/GRANT restrictions for all 53 SECURITY DEFINER functions
-- Step 1: REVOKE EXECUTE from the public pseudo-role on all security definer functions

-- admin functions
REVOKE EXECUTE ON FUNCTION public.admin_assign_trip(uuid, uuid, uuid, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_assign_trip_v2(uuid, uuid, uuid, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_bulk_update_bookings(uuid[], text) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_compliance_report(date, date) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_compute_partner_commissions(date, date) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_confirm_vehicle_actual(uuid, uuid, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_delete_driver(uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_delete_vehicle(uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_list_active_drivers() FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_list_active_vehicles() FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_list_trip_bookings(uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_list_trips_for_dispatch(date, date) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_list_vehicles_for_trip(uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_resolve_incident(uuid, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.admin_revenue_breakdown(date, date) FROM public;

-- public/token-auth functions
REVOKE EXECUTE ON FUNCTION public.agent_stats(text) FROM public;
REVOKE EXECUTE ON FUNCTION public.anonymise_booking(text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.check_trip_availability(text, date, integer, text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.client_cancel_booking(text, text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_check_in(text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_confirm_vehicle_actual(text, uuid, uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_earnings_summary(text) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_list_notifications(text, integer) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_list_usable_vehicles(text) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_mark_notification_read(text, uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_push_location(text, uuid, numeric, numeric, numeric, numeric, numeric) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_report_incident(text, uuid, text, text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_report_incident(text, uuid, text, text, text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_scan_ticket(text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_set_available(text, boolean) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_sign_manifest(text, uuid, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.driver_trip_transition(text, uuid, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.export_booking_data(text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.flag_review(uuid, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.get_driver_by_token(text) FROM public;
REVOKE EXECUTE ON FUNCTION public.get_driver_manifest(text, uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.get_driver_trip_vehicles(text, uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.get_driver_trips(text) FROM public;
REVOKE EXECUTE ON FUNCTION public.get_trip_live_stats(uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.increment_coupon_use(uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.moderate_review(uuid, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.partner_stats(text) FROM public;
REVOKE EXECUTE ON FUNCTION public.partner_upload_doc(text, text, text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.password_record(text) FROM public;
REVOKE EXECUTE ON FUNCTION public.pick_available_driver(date, uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.pick_available_vehicle(date, uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.prune_old_admin_sessions() FROM public;
REVOKE EXECUTE ON FUNCTION public.public_reviews(integer) FROM public;
REVOKE EXECUTE ON FUNCTION public.rate_limit_hit(text, text, integer, integer) FROM public;
REVOKE EXECUTE ON FUNCTION public.record_login_attempt(text, boolean, text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.register_admin_session(text, text, text) FROM public;
REVOKE EXECUTE ON FUNCTION public.revoke_admin_session(uuid) FROM public;
REVOKE EXECUTE ON FUNCTION public.touch_admin_session(uuid) FROM public;

-- Step 2: GRANT to anon + authenticated for public/token-auth functions
-- These are callable by unauthenticated (anon) or authenticated users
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

-- Step 3: GRANT to authenticated only for admin/internal functions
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