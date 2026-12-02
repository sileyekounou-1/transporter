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

$function$
