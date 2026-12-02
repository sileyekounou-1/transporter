-- Hard guard against double-booking the same vehicle for privatisation on the same
-- date + direction. check_privatisation_slot is a read-time check (TOCTOU); this index
-- makes the second concurrent booking fail atomically instead of silently double-booking.
CREATE UNIQUE INDEX IF NOT EXISTS trips_priv_vehicle_date_dir_uniq
  ON public.trips (trip_date, direction, preferred_vehicle_id)
  WHERE service_type = 'privatisation' AND preferred_vehicle_id IS NOT NULL;
