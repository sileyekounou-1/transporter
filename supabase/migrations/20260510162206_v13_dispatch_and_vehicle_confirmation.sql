/*
  # V13 - Dispatch V1: affectation chauffeur/véhicule et confirmation véhicule réel

  1. Nouvelle table `trip_assignment_history`
    - Historique immuable de toutes les modifications d'affectation d'un trajet
    - Conserve avant/après pour driver_id, vehicle_planned_id, vehicle_actual_id
    - Journalise l'auteur (admin uid ou driver token hash) et la raison
  2. Nouvelles RPCs SECURITY DEFINER
    - `admin_assign_trip(p_trip_id, p_driver_id, p_vehicle_planned_id, p_reason)` : assigne chauffeur + véhicule prévu
      - Refuse chauffeur suspendu/inactif
      - Refuse véhicule non actif
      - Journalise dans trip_assignment_history et audit_logs
      - Crée notification pour le chauffeur
    - `admin_confirm_vehicle_actual(p_trip_id, p_vehicle_actual_id, p_reason)` : confirme véhicule réel côté admin
    - `driver_confirm_vehicle_actual(p_token, p_trip_id, p_vehicle_actual_id)` : confirme véhicule réel côté chauffeur
    - `admin_list_trips_for_dispatch(p_from_date, p_to_date)` : liste trajets + drivers + vehicles pour panel dispatch
    - `admin_list_active_drivers()` / `admin_list_active_vehicles()` pour sélecteurs
  3. Sécurité
    - RLS activée sur trip_assignment_history
    - Policies : select pour admins/super_admins authentifiés uniquement
    - RPCs verrouillées : REVOKE PUBLIC, GRANT authenticated (admin) ou anon+authenticated (driver token)
  4. Notes importantes
    - Aucun DROP. Aucun ALTER destructif.
    - Les notifications chauffeur utilisent la table existante `notifications`.
    - `check_trip_availability` / `driver_trip_transition` etc. ne sont pas modifiées.
*/

CREATE TABLE IF NOT EXISTS trip_assignment_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
  actor_user_id uuid,
  actor_kind text NOT NULL DEFAULT 'admin' CHECK (actor_kind IN ('admin','driver','system')),
  action text NOT NULL CHECK (action IN ('assign_driver','assign_vehicle','confirm_vehicle_actual','unassign')),
  before_driver_id uuid,
  after_driver_id uuid,
  before_vehicle_planned_id uuid,
  after_vehicle_planned_id uuid,
  before_vehicle_actual_id uuid,
  after_vehicle_actual_id uuid,
  reason text DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_trip_assignment_history_trip ON trip_assignment_history(trip_id);
CREATE INDEX IF NOT EXISTS idx_trip_assignment_history_created ON trip_assignment_history(created_at DESC);

ALTER TABLE trip_assignment_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins read assignment history" ON trip_assignment_history;
CREATE POLICY "Admins read assignment history"
  ON trip_assignment_history
  FOR SELECT
  TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid() AND a.role IN ('super_admin','admin','agent')));

-- Admin: affecter chauffeur + véhicule prévu
CREATE OR REPLACE FUNCTION admin_assign_trip(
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
    IF v_vehicle_status <> 'active' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'vehicle_not_active');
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
    COALESCE(p_reason,'')
  );

  INSERT INTO audit_logs(actor_user_id, action, entity_type, entity_id, metadata)
  VALUES (auth.uid(), 'trip.assign', 'trips', p_trip_id,
          jsonb_build_object('driver_id', p_driver_id, 'vehicle_planned_id', p_vehicle_planned_id, 'reason', p_reason));

  IF p_driver_id IS NOT NULL THEN
    INSERT INTO notifications(driver_id, kind, title, body, metadata)
    VALUES (
      p_driver_id,
      'trip_assigned',
      'Nouveau trajet assigné',
      'Un trajet du ' || v_trip.trip_date::text || ' vous a été assigné.',
      jsonb_build_object('trip_id', p_trip_id, 'trip_date', v_trip.trip_date, 'direction', v_trip.direction)
    );
  END IF;

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_assign_trip(uuid,uuid,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_assign_trip(uuid,uuid,uuid,text) TO authenticated;

-- Admin: confirmer véhicule réellement utilisé
CREATE OR REPLACE FUNCTION admin_confirm_vehicle_actual(
  p_trip_id uuid,
  p_vehicle_actual_id uuid,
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

  INSERT INTO audit_logs(actor_user_id, action, entity_type, entity_id, metadata)
  VALUES (auth.uid(), 'trip.confirm_vehicle_actual', 'trips', p_trip_id,
          jsonb_build_object('vehicle_actual_id', p_vehicle_actual_id, 'reason', p_reason));

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_confirm_vehicle_actual(uuid,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_confirm_vehicle_actual(uuid,uuid,text) TO authenticated;

-- Driver: confirmer le véhicule réellement utilisé (via token)
CREATE OR REPLACE FUNCTION driver_confirm_vehicle_actual(
  p_token text,
  p_trip_id uuid,
  p_vehicle_actual_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_driver_id uuid;
  v_trip trips%ROWTYPE;
  v_vehicle_status text;
BEGIN
  SELECT driver_id INTO v_driver_id
    FROM driver_access_tokens
   WHERE token = p_token AND revoked_at IS NULL;
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;

  SELECT * INTO v_trip FROM trips WHERE id = p_trip_id AND driver_id = v_driver_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'trip_not_assigned');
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
    p_trip_id, NULL, 'driver', 'confirm_vehicle_actual',
    v_trip.driver_id, v_trip.driver_id,
    v_trip.vehicle_planned_id, v_trip.vehicle_planned_id,
    v_trip.vehicle_actual_id, p_vehicle_actual_id,
    'driver self-confirm'
  );

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION driver_confirm_vehicle_actual(text,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION driver_confirm_vehicle_actual(text,uuid,uuid) TO anon, authenticated;

-- Admin: liste des trajets pour le panel Dispatch, avec chauffeur et véhicule prévu/réel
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
  passenger_count bigint,
  driver_id uuid,
  driver_name text,
  driver_status text,
  driver_rating numeric,
  vehicle_planned_id uuid,
  vehicle_planned_label text,
  vehicle_actual_id uuid,
  vehicle_actual_label text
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
    COALESCE((SELECT COUNT(*) FROM bookings b WHERE b.trip_id = t.id AND b.status = 'confirmed'), 0)::bigint,
    t.driver_id,
    (COALESCE(d.first_name,'') || ' ' || COALESCE(d.last_name,''))::text,
    d.status::text,
    COALESCE(d.rating_avg, 0)::numeric,
    t.vehicle_planned_id,
    (COALESCE(vp.make,'') || ' ' || COALESCE(vp.model,'') || ' (' || COALESCE(vp.plate,'') || ')')::text,
    t.vehicle_actual_id,
    (COALESCE(va.make,'') || ' ' || COALESCE(va.model,'') || ' (' || COALESCE(va.plate,'') || ')')::text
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

-- Admin: chauffeurs actifs uniquement, pour sélecteur
CREATE OR REPLACE FUNCTION admin_list_active_drivers()
RETURNS TABLE (id uuid, full_name text, rating_avg numeric, rating_count int)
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
  SELECT d.id,
         (COALESCE(d.first_name,'') || ' ' || COALESCE(d.last_name,''))::text,
         COALESCE(d.rating_avg, 0)::numeric,
         COALESCE(d.rating_count, 0)::int
    FROM drivers d
   WHERE d.status = 'active'
   ORDER BY d.first_name, d.last_name;
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_list_active_drivers() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_list_active_drivers() TO authenticated;

CREATE OR REPLACE FUNCTION admin_list_active_vehicles()
RETURNS TABLE (id uuid, label text, status text)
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
  SELECT v.id,
         (COALESCE(v.make,'') || ' ' || COALESCE(v.model,'') || ' (' || COALESCE(v.plate,'') || ')')::text,
         v.status::text
    FROM vehicles v
   WHERE v.status IN ('active','maintenance')
   ORDER BY v.make, v.model;
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_list_active_vehicles() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION admin_list_active_vehicles() TO authenticated;

-- Extension RPC: exposer id véhicules réel/prévu au portail chauffeur pour confirmation
CREATE OR REPLACE FUNCTION get_driver_trip_vehicles(p_token text, p_trip_id uuid)
RETURNS TABLE (
  vehicle_planned_id uuid,
  vehicle_planned_label text,
  vehicle_actual_id uuid,
  vehicle_actual_label text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id
    FROM driver_access_tokens
   WHERE token = p_token AND revoked_at IS NULL;
  IF v_driver_id IS NULL THEN RETURN; END IF;

  RETURN QUERY
  SELECT t.vehicle_planned_id,
         (COALESCE(vp.make,'') || ' ' || COALESCE(vp.model,'') || ' (' || COALESCE(vp.plate,'') || ')')::text,
         t.vehicle_actual_id,
         (COALESCE(va.make,'') || ' ' || COALESCE(va.model,'') || ' (' || COALESCE(va.plate,'') || ')')::text
    FROM trips t
    LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
    LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
   WHERE t.id = p_trip_id AND t.driver_id = v_driver_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION get_driver_trip_vehicles(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION get_driver_trip_vehicles(text,uuid) TO anon, authenticated;
