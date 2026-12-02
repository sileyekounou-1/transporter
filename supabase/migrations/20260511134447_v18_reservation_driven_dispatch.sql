/*
  # V18 - Dispatch piloté par réservation + verrouillage Privatisation VIP

  1. Refactoring majeur
    - Suppression de toute la logique "planning pré-généré" :
      * table `trip_day_disabled` supprimée
      * fonctions `ensure_daily_trips`, `admin_assign_driver_range`, `admin_assign_driver_range_v2`,
        `admin_unassign_driver_range`, `admin_enable_trip_day`, `admin_disable_trip_day`,
        `admin_list_disabled_days` supprimées
      * Tous les trips existants sans réservation sont purgés
  2. Nouveau modèle
    - Ajout de `trips.is_locked` (booléen, vrai = privatisation payée bloquée)
    - Ajout de `trips.preferred_vehicle_id` (véhicule imposé par le client sur privatisation)
    - La réservation crée automatiquement son trip via le trigger réécrit
    - Auto-affectation d'un chauffeur actif (round-robin par charge du jour)
  3. Verrouillage Privatisation VIP
    - Quand une privatisation est confirmée (paiement reçu), un trigger `handle_privatisation_lock`:
      * met `is_locked = true`
      * si véhicule préféré est déjà utilisé par un covoiturage ce jour → switch auto covoiturage vers un autre véhicule
      * si chauffeur assigné est déjà utilisé par un covoiturage ce jour → switch auto covoiturage vers un autre chauffeur
    - `admin_assign_trip_v2` refuse d'attribuer un véhicule ou un chauffeur déjà pris par une
      privatisation verrouillée le même jour
  4. Filtrage dispatch
    - `admin_list_trips_for_dispatch` ne retourne plus que les trips qui ont au moins une réservation
      active (INNER JOIN bookings) ou un origin_booking_id (privatisations)
  5. Sécurité
    - Toutes les RPC restent SECURITY DEFINER avec contrôles de rôles
    - Le trigger `bookings_enforce_service_type` reste actif pour empêcher les mélanges
*/

-- Etape 1: supprimer les anciennes RPC de planning et la table trip_day_disabled
DROP FUNCTION IF EXISTS ensure_daily_trips(date, date) CASCADE;
DROP FUNCTION IF EXISTS admin_assign_driver_range(uuid,uuid,date,date,text[],int[],boolean,text) CASCADE;
DROP FUNCTION IF EXISTS admin_assign_driver_range_v2(uuid,uuid,date,date,text[],int[],text[],boolean,text) CASCADE;
DROP FUNCTION IF EXISTS admin_unassign_driver_range(uuid,date,date) CASCADE;
DROP FUNCTION IF EXISTS admin_enable_trip_day(date) CASCADE;
DROP FUNCTION IF EXISTS admin_disable_trip_day(date,text) CASCADE;
DROP FUNCTION IF EXISTS admin_list_disabled_days(date,date) CASCADE;
DROP TABLE IF EXISTS trip_day_disabled CASCADE;

-- Etape 2: purger tous les trips sans réservation rattachée
DELETE FROM trips t
 WHERE NOT EXISTS (SELECT 1 FROM bookings b WHERE b.trip_id = t.id)
   AND t.origin_booking_id IS NULL;

-- Etape 3: nouvelles colonnes sur trips
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_name='trips' AND column_name='is_locked'
  ) THEN
    ALTER TABLE trips ADD COLUMN is_locked boolean DEFAULT false;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_name='trips' AND column_name='preferred_vehicle_id'
  ) THEN
    ALTER TABLE trips ADD COLUMN preferred_vehicle_id uuid REFERENCES vehicles(id);
  END IF;
END $$;

-- Etape 4: helper pour choisir un chauffeur disponible le jour
CREATE OR REPLACE FUNCTION pick_available_driver(
  p_trip_date date,
  p_exclude_driver_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT d.id INTO v_driver_id
  FROM drivers d
  WHERE d.status = 'active'
    AND (p_exclude_driver_id IS NULL OR d.id <> p_exclude_driver_id)
    AND NOT EXISTS (
      SELECT 1 FROM trips tp
       WHERE tp.trip_date = p_trip_date
         AND tp.driver_id = d.id
         AND tp.is_locked = true
    )
  ORDER BY (
    SELECT COUNT(*) FROM trips tp
     WHERE tp.trip_date = p_trip_date AND tp.driver_id = d.id
  ) ASC, d.created_at ASC
  LIMIT 1;

  RETURN v_driver_id;
END;
$$;

-- Etape 5: helper pour choisir un véhicule disponible le jour
CREATE OR REPLACE FUNCTION pick_available_vehicle(
  p_trip_date date,
  p_exclude_vehicle_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_vehicle_id uuid;
BEGIN
  SELECT v.id INTO v_vehicle_id
  FROM vehicles v
  WHERE v.status = 'active'
    AND (p_exclude_vehicle_id IS NULL OR v.id <> p_exclude_vehicle_id)
    AND NOT EXISTS (
      SELECT 1 FROM trips tp
       WHERE tp.trip_date = p_trip_date
         AND tp.vehicle_planned_id = v.id
         AND tp.is_locked = true
    )
  ORDER BY (
    SELECT COUNT(*) FROM trips tp
     WHERE tp.trip_date = p_trip_date AND tp.vehicle_planned_id = v.id
  ) ASC, v.created_at ASC
  LIMIT 1;

  RETURN v_vehicle_id;
END;
$$;

-- Etape 6: réécriture du trigger bookings_set_trip_id (reservation-driven)
CREATE OR REPLACE FUNCTION bookings_set_trip_id()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_trip_id uuid;
  v_departure time;
  v_auto_driver_id uuid;
  v_auto_vehicle_id uuid;
BEGIN
  IF NEW.trip_date IS NULL OR NEW.direction IS NULL THEN
    RETURN NEW;
  END IF;

  v_departure := CASE WHEN NEW.direction = 'cotonou_to_lome' THEN time '07:00' ELSE time '16:00' END;

  IF NEW.formula = 'privatisation' THEN
    IF NEW.trip_id IS NOT NULL THEN
      SELECT id INTO v_trip_id FROM trips
       WHERE id = NEW.trip_id AND service_type = 'privatisation' AND origin_booking_id = NEW.id;
    END IF;
    IF v_trip_id IS NULL THEN
      SELECT id INTO v_trip_id FROM trips
       WHERE service_type = 'privatisation' AND origin_booking_id = NEW.id;
    END IF;
    IF v_trip_id IS NULL THEN
      v_auto_driver_id := pick_available_driver(NEW.trip_date);
      INSERT INTO trips(
        trip_date, direction, departure_time, capacity, status,
        service_type, origin_booking_id, preferred_vehicle_id, vehicle_planned_id, driver_id
      )
      VALUES (
        NEW.trip_date, NEW.direction, v_departure,
        GREATEST(COALESCE(NEW.passenger_count,1), 1),
        'open', 'privatisation', NEW.id,
        NEW.vehicle_preference_id, NEW.vehicle_preference_id, v_auto_driver_id
      )
      RETURNING id INTO v_trip_id;
    END IF;
  ELSE
    SELECT id INTO v_trip_id FROM trips
     WHERE trip_date = NEW.trip_date
       AND direction = NEW.direction
       AND service_type = 'covoiturage';

    IF v_trip_id IS NULL THEN
      v_auto_driver_id := pick_available_driver(NEW.trip_date);
      v_auto_vehicle_id := pick_available_vehicle(NEW.trip_date);
      INSERT INTO trips(
        trip_date, direction, departure_time, capacity, status,
        service_type, driver_id, vehicle_planned_id
      )
      VALUES (
        NEW.trip_date, NEW.direction, v_departure, 3, 'open',
        'covoiturage', v_auto_driver_id, v_auto_vehicle_id
      )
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

-- Etape 7: trigger de verrouillage à la confirmation d'une privatisation
CREATE OR REPLACE FUNCTION handle_privatisation_lock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_trip trips%ROWTYPE;
  v_conflict_trip_id uuid;
  v_new_vehicle uuid;
  v_new_driver uuid;
BEGIN
  IF NEW.formula <> 'privatisation' OR NEW.trip_id IS NULL THEN
    RETURN NEW;
  END IF;
  IF NEW.status <> 'confirmed' THEN
    RETURN NEW;
  END IF;
  IF (TG_OP = 'UPDATE' AND OLD.status = 'confirmed') THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_trip FROM trips WHERE id = NEW.trip_id;
  IF NOT FOUND THEN RETURN NEW; END IF;

  IF v_trip.vehicle_planned_id IS NOT NULL THEN
    SELECT id INTO v_conflict_trip_id FROM trips
     WHERE trip_date = v_trip.trip_date
       AND service_type = 'covoiturage'
       AND vehicle_planned_id = v_trip.vehicle_planned_id
       AND id <> v_trip.id;
    IF v_conflict_trip_id IS NOT NULL THEN
      v_new_vehicle := pick_available_vehicle(v_trip.trip_date, v_trip.vehicle_planned_id);
      UPDATE trips SET vehicle_planned_id = v_new_vehicle WHERE id = v_conflict_trip_id;
      INSERT INTO trip_assignment_history(
        trip_id, actor_kind, action,
        before_vehicle_planned_id, after_vehicle_planned_id, reason
      ) VALUES (
        v_conflict_trip_id, 'system', 'auto_switch_vehicle',
        v_trip.vehicle_planned_id, v_new_vehicle,
        'Véhicule réquisitionné par une privatisation VIP confirmée'
      );
    END IF;
  END IF;

  IF v_trip.driver_id IS NOT NULL THEN
    SELECT id INTO v_conflict_trip_id FROM trips
     WHERE trip_date = v_trip.trip_date
       AND service_type = 'covoiturage'
       AND driver_id = v_trip.driver_id
       AND id <> v_trip.id;
    IF v_conflict_trip_id IS NOT NULL THEN
      v_new_driver := pick_available_driver(v_trip.trip_date, v_trip.driver_id);
      UPDATE trips SET driver_id = v_new_driver WHERE id = v_conflict_trip_id;
      INSERT INTO trip_assignment_history(
        trip_id, actor_kind, action,
        before_driver_id, after_driver_id, reason
      ) VALUES (
        v_conflict_trip_id, 'system', 'auto_switch_driver',
        v_trip.driver_id, v_new_driver,
        'Chauffeur réquisitionné par une privatisation VIP confirmée'
      );
    END IF;
  END IF;

  UPDATE trips SET is_locked = true WHERE id = v_trip.id;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_booking_confirmed_privatisation ON bookings;
CREATE TRIGGER trg_booking_confirmed_privatisation
  AFTER INSERT OR UPDATE OF status ON bookings
  FOR EACH ROW
  EXECUTE FUNCTION handle_privatisation_lock();

-- Etape 8: durcissement admin_assign_trip_v2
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

  -- Protéger le véhicule imposé par le client sur une privatisation verrouillée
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
$$;

REVOKE EXECUTE ON FUNCTION admin_assign_trip_v2(uuid,uuid,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_assign_trip_v2(uuid,uuid,uuid,text) TO authenticated;

-- Etape 9: admin_list_trips_for_dispatch filtré (seuls les trips avec réservation)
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
  is_locked boolean,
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
  preferred_vehicle_label text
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
    COALESCE(t.is_locked, false),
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
    COALESCE(t.preferred_vehicle_id, ob.vehicle_preference_id),
    CASE WHEN vpref.id IS NULL THEN ''
         ELSE (COALESCE(vpref.make,'') || ' ' || COALESCE(vpref.model,'') || ' (' || COALESCE(vpref.plate,'') || ')')
    END::text
  FROM trips t
  LEFT JOIN drivers d ON d.id = t.driver_id
  LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
  LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
  LEFT JOIN bookings ob ON ob.id = t.origin_booking_id
  LEFT JOIN vehicles vpref ON vpref.id = COALESCE(t.preferred_vehicle_id, ob.vehicle_preference_id)
  WHERE (p_from_date IS NULL OR t.trip_date >= p_from_date)
    AND (p_to_date IS NULL OR t.trip_date <= p_to_date)
    AND (
      t.origin_booking_id IS NOT NULL
      OR EXISTS (
        SELECT 1 FROM bookings b
         WHERE b.trip_id = t.id
           AND b.formula = t.service_type
           AND b.status NOT IN ('expired','cancelled','rejected')
      )
    )
  ORDER BY t.trip_date ASC, t.departure_time ASC, t.service_type ASC;
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_list_trips_for_dispatch(date,date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_list_trips_for_dispatch(date,date) TO authenticated;

-- Etape 10: get_driver_trips expose aussi is_locked (pour afficher badge)
DROP FUNCTION IF EXISTS get_driver_trips(text);
CREATE OR REPLACE FUNCTION get_driver_trips(p_token text)
RETURNS TABLE (
  trip_id uuid,
  trip_date date,
  direction text,
  departure_time time,
  status text,
  service_type text,
  is_locked boolean,
  capacity int,
  passenger_count bigint,
  confirmed_count bigint,
  vehicle_plate text,
  vehicle_planned_id uuid,
  vehicle_planned_label text,
  vehicle_actual_id uuid,
  vehicle_actual_label text,
  preferred_vehicle_id uuid,
  preferred_vehicle_label text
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
    COALESCE(t.is_locked, false),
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
    COALESCE(t.preferred_vehicle_id, ob.vehicle_preference_id),
    CASE WHEN vpref.id IS NULL THEN ''
         ELSE (COALESCE(vpref.make,'') || ' ' || COALESCE(vpref.model,'') || ' (' || COALESCE(vpref.plate,'') || ')')
    END::text
  FROM trips t
  LEFT JOIN vehicles v  ON v.id = COALESCE(t.vehicle_actual_id, t.vehicle_planned_id)
  LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
  LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
  LEFT JOIN bookings ob ON ob.id = t.origin_booking_id
  LEFT JOIN vehicles vpref ON vpref.id = COALESCE(t.preferred_vehicle_id, ob.vehicle_preference_id)
  WHERE t.driver_id = v_driver_id
    AND t.trip_date >= current_date - interval '1 day'
  ORDER BY t.trip_date ASC, t.departure_time ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_trips(text) TO anon, authenticated;
