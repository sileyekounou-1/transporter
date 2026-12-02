/*
  # Admin Delete Vehicle & Driver RPCs

  1. New Functions
    - `admin_delete_vehicle(p_vehicle_id uuid)` -- Safely deletes a vehicle by first
      nullifying all foreign key references in trips and bookings, then removing the row.
      Refuses deletion if the vehicle is assigned to a locked (active privatisation) trip.
    - `admin_delete_driver(p_driver_id uuid)` -- Safely deletes a driver by first
      nullifying foreign key references in trips, bookings, trip_signatures, and ratings,
      then removing the row. Cascading tables (driver_access_tokens, driver_incidents,
      driver_locations, driver_earnings, driver_notifications) are cleaned up automatically.
      Refuses deletion if the driver is assigned to a locked trip.

  2. Security
    - Both functions use SECURITY DEFINER to bypass RLS for the cleanup queries
    - Both verify the caller is an admin via admin_users table
    - Both log the action to audit_logs

  3. Important Notes
    - Vehicle/driver rows referenced by historical trips will have those references set to NULL
    - This preserves trip history while removing the vehicle/driver record
    - Locked trips (active privatisations) block deletion to prevent data corruption
*/

-- admin_delete_vehicle
CREATE OR REPLACE FUNCTION admin_delete_vehicle(p_vehicle_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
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
$$;

-- admin_delete_driver
CREATE OR REPLACE FUNCTION admin_delete_driver(p_driver_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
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
$$;
