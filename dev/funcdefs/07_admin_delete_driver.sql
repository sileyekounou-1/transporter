CREATE OR REPLACE FUNCTION public.admin_delete_driver(p_driver_id uuid)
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
SELECT 1 FROM drivers WHERE id = p_driver_id
) THEN
RAISE EXCEPTION 'Driver not found';
END IF;

IF EXISTS (
SELECT 1 FROM trips
WHERE is_locked = true
AND driver_id = p_driver_id
) THEN
RAISE EXCEPTION 'Cannot delete: driver is assigned to a locked trip';
END IF;

UPDATE trips SET driver_id = NULL WHERE driver_id = p_driver_id;
UPDATE bookings SET ticket_scanned_by = NULL WHERE ticket_scanned_by = p_driver_id;
UPDATE trip_signatures SET driver_id = NULL WHERE driver_id = p_driver_id;
DELETE FROM ratings WHERE driver_id = p_driver_id;

DELETE FROM drivers WHERE id = p_driver_id;

INSERT INTO audit_logs (action, actor_id, target_type, target_id, detail)
VALUES (
'driver.deleted',
auth.uid(),
'driver',
p_driver_id,
jsonb_build_object('driver_id', p_driver_id)
);
END;

$function$
