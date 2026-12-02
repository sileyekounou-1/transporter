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
$function$
