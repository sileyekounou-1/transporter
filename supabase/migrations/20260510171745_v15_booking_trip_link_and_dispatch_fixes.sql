/*
  # V15 - Liaison automatique bookings <-> trips + corrections dispatch/driver

  Trigger + backfill pour remplir bookings.trip_id; reecriture de
  admin_list_trips_for_dispatch, get_driver_trips, get_driver_manifest avec
  comptage correct des passagers (SUM, incluant confirmed + payment_initiated +
  pending_payment). Nouvelles RPC admin_list_trip_bookings et
  driver_list_usable_vehicles.
*/

CREATE OR REPLACE FUNCTION bookings_set_trip_id()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_trip_id uuid;
  v_departure time;
  v_day_disabled boolean;
BEGIN
  IF NEW.trip_date IS NULL OR NEW.direction IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT id INTO v_trip_id FROM trips
   WHERE trip_date = NEW.trip_date AND direction = NEW.direction;

  IF v_trip_id IS NULL THEN
    SELECT EXISTS(SELECT 1 FROM trip_day_disabled WHERE day = NEW.trip_date) INTO v_day_disabled;
    IF NOT v_day_disabled THEN
      v_departure := CASE WHEN NEW.direction = 'cotonou_to_lome' THEN time '07:00' ELSE time '16:00' END;
      INSERT INTO trips(trip_date, direction, departure_time, capacity, status)
      VALUES (NEW.trip_date, NEW.direction, v_departure, 3, 'open')
      ON CONFLICT (trip_date, direction) DO NOTHING
      RETURNING id INTO v_trip_id;

      IF v_trip_id IS NULL THEN
        SELECT id INTO v_trip_id FROM trips
         WHERE trip_date = NEW.trip_date AND direction = NEW.direction;
      END IF;
    END IF;
  END IF;

  NEW.trip_id := v_trip_id;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS bookings_set_trip_id_trigger ON bookings;
CREATE TRIGGER bookings_set_trip_id_trigger
  BEFORE INSERT OR UPDATE OF trip_date, direction
  ON bookings
  FOR EACH ROW
  EXECUTE FUNCTION bookings_set_trip_id();

DO $$
DECLARE
  v_b RECORD;
  v_trip_id uuid;
  v_departure time;
BEGIN
  FOR v_b IN SELECT id, trip_date, direction FROM bookings WHERE trip_id IS NULL LOOP
    SELECT id INTO v_trip_id FROM trips
     WHERE trip_date = v_b.trip_date AND direction = v_b.direction;

    IF v_trip_id IS NULL AND NOT EXISTS (SELECT 1 FROM trip_day_disabled WHERE day = v_b.trip_date) THEN
      v_departure := CASE WHEN v_b.direction = 'cotonou_to_lome' THEN time '07:00' ELSE time '16:00' END;
      INSERT INTO trips(trip_date, direction, departure_time, capacity, status)
      VALUES (v_b.trip_date, v_b.direction, v_departure, 3, 'open')
      ON CONFLICT (trip_date, direction) DO NOTHING
      RETURNING id INTO v_trip_id;
      IF v_trip_id IS NULL THEN
        SELECT id INTO v_trip_id FROM trips
         WHERE trip_date = v_b.trip_date AND direction = v_b.direction;
      END IF;
    END IF;

    IF v_trip_id IS NOT NULL THEN
      UPDATE bookings SET trip_id = v_trip_id WHERE id = v_b.id;
    END IF;
  END LOOP;
END $$;

DROP FUNCTION IF EXISTS admin_list_trips_for_dispatch(date, date);
CREATE OR REPLACE FUNCTION admin_list_trips_for_dispatch(
  p_from_date date DEFAULT NULL,
  p_to_date date DEFAULT NULL
)
RETURNS TABLE (
  trip_id uuid,
  trip_date date,
  direction text,
  departure_time time,
  status text,
  capacity int,
  passenger_count bigint,
  confirmed_count bigint,
  pending_count bigint,
  revenue_xof bigint,
  driver_id uuid,
  driver_name text,
  driver_status text,
  driver_rating numeric,
  vehicle_planned_id uuid,
  vehicle_planned_label text,
  vehicle_actual_id uuid,
  vehicle_actual_label text,
  is_day_disabled boolean,
  disabled_reason text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role NOT IN ('super_admin','admin','agent') THEN RETURN; END IF;

  RETURN QUERY
  SELECT
    t.id,
    t.trip_date,
    t.direction,
    t.departure_time,
    t.status,
    COALESCE(t.capacity, 3)::int,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id
         AND b.status IN ('confirmed','payment_initiated','pending_payment')
    ), 0)::bigint,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id AND b.status = 'confirmed'
    ), 0)::bigint,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id AND b.status IN ('payment_initiated','pending_payment')
    ), 0)::bigint,
    COALESCE((
      SELECT SUM(b.amount) FROM bookings b
       WHERE b.trip_id = t.id AND b.status = 'confirmed'
    ), 0)::bigint,
    t.driver_id,
    (COALESCE(d.first_name,'') || ' ' || COALESCE(d.last_name,''))::text,
    d.status::text,
    COALESCE(d.rating_avg, 0)::numeric,
    t.vehicle_planned_id,
    CASE WHEN vp.id IS NULL THEN ''
         ELSE (COALESCE(vp.make,'') || ' ' || COALESCE(vp.model,'') || ' (' || COALESCE(vp.plate,'') || ')')
    END::text,
    t.vehicle_actual_id,
    CASE WHEN va.id IS NULL THEN ''
         ELSE (COALESCE(va.make,'') || ' ' || COALESCE(va.model,'') || ' (' || COALESCE(va.plate,'') || ')')
    END::text,
    EXISTS(SELECT 1 FROM trip_day_disabled dd WHERE dd.day = t.trip_date),
    COALESCE((SELECT dd.reason FROM trip_day_disabled dd WHERE dd.day = t.trip_date), '')::text
  FROM trips t
  LEFT JOIN drivers d ON d.id = t.driver_id
  LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
  LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
  WHERE (p_from_date IS NULL OR t.trip_date >= p_from_date)
    AND (p_to_date IS NULL OR t.trip_date <= p_to_date)
  ORDER BY t.trip_date ASC, t.departure_time ASC;
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_list_trips_for_dispatch(date,date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_list_trips_for_dispatch(date,date) TO authenticated;

DROP FUNCTION IF EXISTS get_driver_trips(text);
CREATE OR REPLACE FUNCTION get_driver_trips(p_token text)
RETURNS TABLE (
  trip_id uuid,
  trip_date date,
  direction text,
  departure_time time,
  status text,
  capacity int,
  passenger_count bigint,
  confirmed_count bigint,
  vehicle_plate text,
  vehicle_planned_id uuid,
  vehicle_planned_label text,
  vehicle_actual_id uuid,
  vehicle_actual_label text,
  is_day_disabled boolean,
  disabled_reason text
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT dat.driver_id INTO v_driver_id
    FROM driver_access_tokens dat
   WHERE dat.token = p_token AND dat.status = 'active';
  IF v_driver_id IS NULL THEN RETURN; END IF;

  RETURN QUERY
  SELECT
    t.id,
    t.trip_date,
    t.direction,
    t.departure_time,
    t.status,
    COALESCE(t.capacity, 3)::int,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id
         AND b.status IN ('confirmed','payment_initiated','pending_payment')
    ), 0)::bigint,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id AND b.status = 'confirmed'
    ), 0)::bigint,
    COALESCE(v.plate, '')::text,
    t.vehicle_planned_id,
    CASE WHEN vp.id IS NULL THEN ''
         ELSE (COALESCE(vp.make,'') || ' ' || COALESCE(vp.model,'') || ' (' || COALESCE(vp.plate,'') || ')')
    END::text,
    t.vehicle_actual_id,
    CASE WHEN va.id IS NULL THEN ''
         ELSE (COALESCE(va.make,'') || ' ' || COALESCE(va.model,'') || ' (' || COALESCE(va.plate,'') || ')')
    END::text,
    EXISTS(SELECT 1 FROM trip_day_disabled dd WHERE dd.day = t.trip_date),
    COALESCE((SELECT dd.reason FROM trip_day_disabled dd WHERE dd.day = t.trip_date), '')::text
  FROM trips t
  LEFT JOIN vehicles v  ON v.id = COALESCE(t.vehicle_actual_id, t.vehicle_planned_id)
  LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
  LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
  WHERE t.driver_id = v_driver_id
    AND t.trip_date >= current_date - interval '1 day'
  ORDER BY t.trip_date ASC, t.departure_time ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_trips(text) TO anon, authenticated;

DROP FUNCTION IF EXISTS get_driver_manifest(text, uuid);
CREATE OR REPLACE FUNCTION get_driver_manifest(p_token text, p_trip_id uuid)
RETURNS TABLE (
  booking_reference text,
  first_name text,
  last_name text,
  whatsapp text,
  formula text,
  passenger_count int,
  location_name text,
  baggage_count int,
  urgent boolean,
  notes text,
  status text,
  is_paid boolean
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT dat.driver_id INTO v_driver_id
    FROM driver_access_tokens dat
   WHERE dat.token = p_token AND dat.status = 'active';
  IF v_driver_id IS NULL THEN RETURN; END IF;

  IF NOT EXISTS (SELECT 1 FROM trips WHERE id = p_trip_id AND driver_id = v_driver_id) THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT
    b.reference,
    b.first_name,
    b.last_name,
    b.whatsapp,
    b.formula,
    b.passenger_count,
    COALESCE(l.name, '')::text,
    COALESCE(b.baggage_count, 0),
    COALESCE(b.urgent, false),
    COALESCE(b.notes, '')::text,
    b.status,
    (b.status = 'confirmed')
  FROM bookings b
  LEFT JOIN embarkation_locations l ON l.id = b.location_id
  WHERE b.trip_id = p_trip_id
    AND b.status IN ('confirmed','payment_initiated')
  ORDER BY (b.status = 'confirmed') DESC, b.created_at ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_manifest(text, uuid) TO anon, authenticated;

CREATE OR REPLACE FUNCTION admin_list_trip_bookings(p_trip_id uuid)
RETURNS TABLE (
  booking_id uuid,
  reference text,
  first_name text,
  last_name text,
  whatsapp text,
  passenger_count int,
  formula text,
  status text,
  amount int,
  urgent boolean,
  location_name text,
  baggage_count int,
  notes text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role NOT IN ('super_admin','admin','agent') THEN RETURN; END IF;

  RETURN QUERY
  SELECT
    b.id,
    b.reference,
    b.first_name,
    b.last_name,
    b.whatsapp,
    b.passenger_count,
    b.formula,
    b.status,
    COALESCE(b.amount, 0),
    COALESCE(b.urgent, false),
    COALESCE(l.name, '')::text,
    COALESCE(b.baggage_count, 0),
    COALESCE(b.notes, '')::text,
    b.created_at
  FROM bookings b
  LEFT JOIN embarkation_locations l ON l.id = b.location_id
  WHERE b.trip_id = p_trip_id
    AND b.status NOT IN ('expired','cancelled','rejected')
  ORDER BY
    CASE b.status
      WHEN 'confirmed' THEN 1
      WHEN 'payment_initiated' THEN 2
      WHEN 'pending_payment' THEN 3
      ELSE 9
    END,
    b.created_at ASC;
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_list_trip_bookings(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_list_trip_bookings(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION driver_list_usable_vehicles(p_token text)
RETURNS TABLE (id uuid, label text, status text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT dat.driver_id INTO v_driver_id
    FROM driver_access_tokens dat
   WHERE dat.token = p_token AND dat.status = 'active';
  IF v_driver_id IS NULL THEN RETURN; END IF;

  RETURN QUERY
  SELECT v.id,
         (COALESCE(v.make,'') || ' ' || COALESCE(v.model,'') || ' (' || COALESCE(v.plate,'') || ')')::text,
         v.status::text
    FROM vehicles v
   WHERE v.status IN ('active','maintenance')
   ORDER BY v.make, v.model;
END;
$$;

REVOKE EXECUTE ON FUNCTION driver_list_usable_vehicles(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION driver_list_usable_vehicles(text) TO anon, authenticated;
