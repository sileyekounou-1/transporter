/*
  # V17 - Purge bookings et isolation stricte Privatisation VIP vs Covoiturage VIP

  1. Nettoyage
    - Suppression de toutes les réservations existantes et données dependantes
      (payments, ratings, accommodation_requests, notifications, booking_passengers)
    - Suppression des trips de service_type='privatisation' (créés par trigger)
    - Les trips 'covoiturage' récurrents sont conservés
  2. Intégrité stricte
    - Nouveau trigger `bookings_enforce_service_type` qui refuse toute insertion ou
      mise à jour où booking.formula <> trips.service_type
    - Cela garantit qu'un booking Privatisation VIP ne puisse jamais être rattaché
      à un trip Covoiturage VIP et vice-versa
  3. RPCs durcies
    - `admin_list_trip_bookings` filtre désormais strictement sur formula = service_type
    - `get_driver_manifest` filtre strictement sur formula = service_type
    - `admin_list_trips_for_dispatch` : comptages passagers filtrés par service_type
    - `get_driver_trips` : comptages passagers filtrés par service_type
  4. Sécurité
    - Toutes les RPC restent SECURITY DEFINER avec contrôles de rôles existants
    - Aucune policy RLS modifiée
*/

-- Etape 1: nettoyage complet des réservations et données liées
DELETE FROM booking_passengers;
DELETE FROM payments WHERE booking_id IS NOT NULL;
DELETE FROM ratings WHERE booking_id IS NOT NULL;
DELETE FROM accommodation_requests WHERE booking_id IS NOT NULL;
DELETE FROM notifications WHERE booking_id IS NOT NULL;
UPDATE trips SET origin_booking_id = NULL WHERE origin_booking_id IS NOT NULL;
DELETE FROM bookings;

-- Supprimer les trips privatisation orphelins (recreés à la demande par trigger)
DELETE FROM trips WHERE service_type = 'privatisation';

-- Etape 2: trigger de cohérence booking.formula <-> trips.service_type
CREATE OR REPLACE FUNCTION bookings_enforce_service_type()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_service text;
BEGIN
  IF NEW.trip_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT service_type INTO v_service FROM trips WHERE id = NEW.trip_id;
  IF v_service IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.formula = 'privatisation' AND v_service <> 'privatisation' THEN
    RAISE EXCEPTION 'booking_service_type_mismatch: privatisation booking cannot attach to % trip', v_service
      USING ERRCODE = 'check_violation';
  END IF;
  IF NEW.formula = 'covoiturage' AND v_service <> 'covoiturage' THEN
    RAISE EXCEPTION 'booking_service_type_mismatch: covoiturage booking cannot attach to % trip', v_service
      USING ERRCODE = 'check_violation';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS bookings_enforce_service_type_trigger ON bookings;
CREATE TRIGGER bookings_enforce_service_type_trigger
  BEFORE INSERT OR UPDATE OF trip_id, formula
  ON bookings
  FOR EACH ROW
  EXECUTE FUNCTION bookings_enforce_service_type();

-- Etape 3: durcissement des RPCs de dispatch et manifeste

DROP FUNCTION IF EXISTS admin_list_trip_bookings(uuid);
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
  v_service text;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role NOT IN ('super_admin','admin','agent') THEN RETURN; END IF;

  SELECT service_type INTO v_service FROM trips WHERE id = p_trip_id;
  IF v_service IS NULL THEN RETURN; END IF;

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
    AND b.formula = v_service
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
  v_service text;
BEGIN
  SELECT dat.driver_id INTO v_driver_id
    FROM driver_access_tokens dat
   WHERE dat.token = p_token AND dat.status = 'active';
  IF v_driver_id IS NULL THEN RETURN; END IF;

  SELECT service_type INTO v_service FROM trips
   WHERE id = p_trip_id AND driver_id = v_driver_id;
  IF v_service IS NULL THEN RETURN; END IF;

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
    AND b.formula = v_service
    AND b.status IN ('confirmed','payment_initiated')
  ORDER BY (b.status = 'confirmed') DESC, b.created_at ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_manifest(text, uuid) TO anon, authenticated;

-- Durcir admin_list_trips_for_dispatch: comptages strictement filtrés par formula=service_type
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
  service_type text,
  origin_booking_id uuid,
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
  preferred_vehicle_id uuid,
  preferred_vehicle_label text,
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
    t.service_type,
    t.origin_booking_id,
    COALESCE(t.capacity, 3)::int,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id
         AND b.formula = t.service_type
         AND b.status IN ('confirmed','payment_initiated','pending_payment')
    ), 0)::bigint,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id
         AND b.formula = t.service_type
         AND b.status = 'confirmed'
    ), 0)::bigint,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id
         AND b.formula = t.service_type
         AND b.status IN ('payment_initiated','pending_payment')
    ), 0)::bigint,
    COALESCE((
      SELECT SUM(b.amount) FROM bookings b
       WHERE b.trip_id = t.id
         AND b.formula = t.service_type
         AND b.status = 'confirmed'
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
    ob.vehicle_preference_id,
    CASE WHEN vpref.id IS NULL THEN ''
         ELSE (COALESCE(vpref.make,'') || ' ' || COALESCE(vpref.model,'') || ' (' || COALESCE(vpref.plate,'') || ')')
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

-- Durcir get_driver_trips (comptages filtrés par service_type)
DROP FUNCTION IF EXISTS get_driver_trips(text);
CREATE OR REPLACE FUNCTION get_driver_trips(p_token text)
RETURNS TABLE (
  trip_id uuid,
  trip_date date,
  direction text,
  departure_time time,
  status text,
  service_type text,
  capacity int,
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
    t.service_type,
    COALESCE(t.capacity, 3)::int,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id
         AND b.formula = t.service_type
         AND b.status IN ('confirmed','payment_initiated','pending_payment')
    ), 0)::bigint,
    COALESCE((
      SELECT SUM(b.passenger_count) FROM bookings b
       WHERE b.trip_id = t.id
         AND b.formula = t.service_type
         AND b.status = 'confirmed'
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
    ob.vehicle_preference_id,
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
