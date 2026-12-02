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

$function$
