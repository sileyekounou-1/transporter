/*
  # V16 - Service type (Privatisation VIP vs Covoiturage VIP) sur trips

  1. Modifications de schema
    - trips.service_type text DEFAULT 'covoiturage' CHECK IN ('covoiturage','privatisation')
    - trips.origin_booking_id uuid REFERENCES bookings(id) -> trace la reservation privatisation a l origine du trip
    - Suppression de l UNIQUE (trip_date, direction) existant, remplace par un index unique partiel qui n applique l unicite qu aux trips 'covoiturage'.
    - Les trips 'privatisation' peuvent coexister autant de fois que de reservations privatisation pour un meme (trip_date, direction).

  2. Fonctions mises a jour
    - bookings_set_trip_id() : route les reservations 'privatisation' vers un trip dedie (creation d un trip privatisation avec origin_booking_id = NEW.id, capacity = passenger_count). Les reservations 'covoiturage' continuent d aller sur le trip partage du jour.
    - ensure_daily_trips(from, to) : ne cree que les trips covoiturage par defaut.
    - admin_list_trips_for_dispatch() : expose service_type, origin_booking_id, preferred_vehicle_id et preferred_vehicle_label (pour les trips privatisation).
    - get_driver_trips() : expose service_type, preferred_vehicle_id et preferred_vehicle_label.

  3. Nouvelles RPC
    - admin_list_vehicles_for_trip(trip_id) : liste des vehicules actifs, avec un flag is_preferred (correspond a la preference client de la reservation origin privatisation).
    - admin_assign_trip_v2 : identique a admin_assign_trip mais verifie la preference vehicule pour les trips privatisation (warning metadata si un autre vehicule est choisi).

  4. Securite
    - Toutes les nouvelles RPC SECURITY DEFINER, REVOKE public + GRANT authenticated.
    - RLS existante conservee.

  5. Notes importantes
    - Aucun DROP destructif. Les trips existants gardent service_type='covoiturage'.
    - La contrainte unique partielle evite tout conflit avec les trips privatisation dupliques.
*/

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='trips' AND column_name='service_type') THEN
    ALTER TABLE trips ADD COLUMN service_type text NOT NULL DEFAULT 'covoiturage'
      CHECK (service_type IN ('covoiturage','privatisation'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='trips' AND column_name='origin_booking_id') THEN
    ALTER TABLE trips ADD COLUMN origin_booking_id uuid REFERENCES bookings(id) ON DELETE SET NULL;
  END IF;
END $$;

-- Replace global uniqueness on (trip_date, direction) with a partial index that
-- only constrains 'covoiturage' trips. Multiple 'privatisation' trips can share
-- the same date/direction because each is tied to a specific booking.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_indexes WHERE indexname='trips_trip_date_direction_key') THEN
    ALTER TABLE trips DROP CONSTRAINT IF EXISTS trips_trip_date_direction_key;
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS trips_cov_date_dir_uniq
  ON trips(trip_date, direction)
  WHERE service_type = 'covoiturage';

CREATE INDEX IF NOT EXISTS idx_trips_origin_booking ON trips(origin_booking_id);
CREATE INDEX IF NOT EXISTS idx_trips_service_type ON trips(service_type);

-- Trigger: route bookings to the right trip based on formula.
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

  SELECT EXISTS(SELECT 1 FROM trip_day_disabled WHERE day = NEW.trip_date) INTO v_day_disabled;
  v_departure := CASE WHEN NEW.direction = 'cotonou_to_lome' THEN time '07:00' ELSE time '16:00' END;

  IF NEW.formula = 'privatisation' THEN
    -- Already linked to a privatisation trip for this booking? reuse.
    IF NEW.trip_id IS NOT NULL THEN
      SELECT id INTO v_trip_id FROM trips
        WHERE id = NEW.trip_id AND service_type = 'privatisation' AND origin_booking_id = NEW.id;
    END IF;
    -- Look for an existing privatisation trip tied to this booking.
    IF v_trip_id IS NULL THEN
      SELECT id INTO v_trip_id FROM trips
        WHERE service_type = 'privatisation' AND origin_booking_id = NEW.id;
    END IF;
    -- Create a new privatisation trip if we still don't have one and day is enabled.
    IF v_trip_id IS NULL AND NOT v_day_disabled THEN
      INSERT INTO trips(trip_date, direction, departure_time, capacity, status, service_type, origin_booking_id)
      VALUES (NEW.trip_date, NEW.direction, v_departure, GREATEST(COALESCE(NEW.passenger_count,1), 1), 'open', 'privatisation', NEW.id)
      RETURNING id INTO v_trip_id;
    END IF;
  ELSE
    -- covoiturage: shared daily trip.
    SELECT id INTO v_trip_id FROM trips
      WHERE trip_date = NEW.trip_date AND direction = NEW.direction AND service_type = 'covoiturage';

    IF v_trip_id IS NULL AND NOT v_day_disabled THEN
      INSERT INTO trips(trip_date, direction, departure_time, capacity, status, service_type)
      VALUES (NEW.trip_date, NEW.direction, v_departure, 3, 'open', 'covoiturage')
      ON CONFLICT DO NOTHING
      RETURNING id INTO v_trip_id;

      IF v_trip_id IS NULL THEN
        SELECT id INTO v_trip_id FROM trips
          WHERE trip_date = NEW.trip_date AND direction = NEW.direction AND service_type = 'covoiturage';
      END IF;
    END IF;
  END IF;

  NEW.trip_id := v_trip_id;
  RETURN NEW;
END;
$$;

-- ensure_daily_trips: only creates covoiturage trips
CREATE OR REPLACE FUNCTION ensure_daily_trips(p_from date, p_to date)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_inserted int := 0;
  v_d date;
  v_rows int;
BEGIN
  IF p_from IS NULL OR p_to IS NULL OR p_to < p_from THEN
    RETURN 0;
  END IF;
  v_d := p_from;
  WHILE v_d <= p_to LOOP
    IF NOT EXISTS (SELECT 1 FROM trip_day_disabled WHERE day = v_d) THEN
      INSERT INTO trips(trip_date, direction, departure_time, capacity, status, service_type)
      VALUES (v_d, 'cotonou_to_lome', '07:00', 3, 'open', 'covoiturage')
      ON CONFLICT DO NOTHING;
      GET DIAGNOSTICS v_rows = ROW_COUNT;
      v_inserted := v_inserted + v_rows;

      INSERT INTO trips(trip_date, direction, departure_time, capacity, status, service_type)
      VALUES (v_d, 'lome_to_cotonou', '16:00', 3, 'open', 'covoiturage')
      ON CONFLICT DO NOTHING;
      GET DIAGNOSTICS v_rows = ROW_COUNT;
      v_inserted := v_inserted + v_rows;
    END IF;
    v_d := v_d + 1;
  END LOOP;
  RETURN v_inserted;
END;
$$;

REVOKE ALL ON FUNCTION ensure_daily_trips(date, date) FROM public;
GRANT EXECUTE ON FUNCTION ensure_daily_trips(date, date) TO authenticated;

-- Dispatch list includes service_type + preferred vehicle info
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
  service_type text,
  origin_booking_id uuid,
  preferred_vehicle_id uuid,
  preferred_vehicle_label text,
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
    COALESCE(t.service_type,'covoiturage')::text,
    t.origin_booking_id,
    vpref.id,
    CASE WHEN vpref.id IS NULL THEN ''
         ELSE (COALESCE(vpref.make,'') || ' ' || COALESCE(vpref.model,'') || ' (' || COALESCE(vpref.plate,'') || ')')
    END::text,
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
  LEFT JOIN bookings ob ON ob.id = t.origin_booking_id
  LEFT JOIN vehicles vpref ON vpref.id = ob.vehicle_preference_id
  WHERE (p_from_date IS NULL OR t.trip_date >= p_from_date)
    AND (p_to_date IS NULL OR t.trip_date <= p_to_date)
  ORDER BY t.trip_date ASC, t.departure_time ASC, t.service_type ASC;
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_list_trips_for_dispatch(date,date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_list_trips_for_dispatch(date,date) TO authenticated;

-- Driver trips list includes service_type + preferred vehicle
DROP FUNCTION IF EXISTS get_driver_trips(text);
CREATE OR REPLACE FUNCTION get_driver_trips(p_token text)
RETURNS TABLE (
  trip_id uuid,
  trip_date date,
  direction text,
  departure_time time,
  status text,
  capacity int,
  service_type text,
  passenger_count bigint,
  confirmed_count bigint,
  vehicle_plate text,
  vehicle_planned_id uuid,
  vehicle_planned_label text,
  vehicle_actual_id uuid,
  vehicle_actual_label text,
  preferred_vehicle_id uuid,
  preferred_vehicle_label text,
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
    COALESCE(t.service_type,'covoiturage')::text,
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
    vpref.id,
    CASE WHEN vpref.id IS NULL THEN ''
         ELSE (COALESCE(vpref.make,'') || ' ' || COALESCE(vpref.model,'') || ' (' || COALESCE(vpref.plate,'') || ')')
    END::text,
    EXISTS(SELECT 1 FROM trip_day_disabled dd WHERE dd.day = t.trip_date),
    COALESCE((SELECT dd.reason FROM trip_day_disabled dd WHERE dd.day = t.trip_date), '')::text
  FROM trips t
  LEFT JOIN vehicles v  ON v.id = COALESCE(t.vehicle_actual_id, t.vehicle_planned_id)
  LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
  LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
  LEFT JOIN bookings ob ON ob.id = t.origin_booking_id
  LEFT JOIN vehicles vpref ON vpref.id = ob.vehicle_preference_id
  WHERE t.driver_id = v_driver_id
    AND t.trip_date >= current_date - interval '1 day'
  ORDER BY t.trip_date ASC, t.departure_time ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_trips(text) TO anon, authenticated;

-- List vehicles available for a trip with is_preferred flag based on origin privatisation booking.
CREATE OR REPLACE FUNCTION admin_list_vehicles_for_trip(p_trip_id uuid)
RETURNS TABLE (id uuid, label text, status text, is_preferred boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text;
  v_pref_id uuid;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role NOT IN ('super_admin','admin','agent') THEN RETURN; END IF;

  SELECT ob.vehicle_preference_id INTO v_pref_id
    FROM trips t
    LEFT JOIN bookings ob ON ob.id = t.origin_booking_id
   WHERE t.id = p_trip_id;

  RETURN QUERY
  SELECT v.id,
         (COALESCE(v.make,'') || ' ' || COALESCE(v.model,'') || ' (' || COALESCE(v.plate,'') || ')')::text,
         v.status::text,
         (v_pref_id IS NOT NULL AND v.id = v_pref_id)
    FROM vehicles v
   WHERE v.status IN ('active','maintenance')
   ORDER BY (v_pref_id IS NOT NULL AND v.id = v_pref_id) DESC, v.make, v.model;
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_list_vehicles_for_trip(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_list_vehicles_for_trip(uuid) TO authenticated;

-- Admin assign with preference awareness.
CREATE OR REPLACE FUNCTION admin_assign_trip_v2(
  p_trip_id uuid,
  p_driver_id uuid,
  p_vehicle_planned_id uuid,
  p_reason text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text;
  v_trip trips%ROWTYPE;
  v_driver_status text;
  v_vehicle_status text;
  v_pref_id uuid;
  v_warning text := NULL;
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
  END IF;

  IF p_vehicle_planned_id IS NOT NULL THEN
    SELECT status INTO v_vehicle_status FROM vehicles WHERE id = p_vehicle_planned_id;
    IF v_vehicle_status IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_found');
    END IF;
    IF v_vehicle_status NOT IN ('active','maintenance') THEN
      RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_usable');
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

  INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
  VALUES (auth.uid(), 'trip.assign_v2', 'trips', p_trip_id::text,
          jsonb_build_object(
            'driver_id', p_driver_id,
            'vehicle_planned_id', p_vehicle_planned_id,
            'service_type', v_trip.service_type,
            'preferred_vehicle_id', v_pref_id,
            'warning', v_warning,
            'reason', p_reason
          ), true);

  IF p_driver_id IS NOT NULL THEN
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
$$;

REVOKE EXECUTE ON FUNCTION admin_assign_trip_v2(uuid,uuid,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_assign_trip_v2(uuid,uuid,uuid,text) TO authenticated;
