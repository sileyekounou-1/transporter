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

$function$
