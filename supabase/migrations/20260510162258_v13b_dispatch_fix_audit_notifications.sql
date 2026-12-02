/*
  # V13b - Correctifs V13

  1. Nouvelle table `driver_notifications` dédiée aux notifications chauffeurs
    - La table existante `notifications` est orientée email/booking (channel/recipient/subject)
    - `driver_notifications` cible un driver_id avec un kind, title, body, metadata et un statut read/unread
  2. Corrige `admin_assign_trip` et `admin_confirm_vehicle_actual`
    - Utilise les vraies colonnes d'audit_logs: actor_id, action, resource, resource_id, metadata, success
    - Écrit dans `driver_notifications` au lieu de `notifications`
  3. Sécurité
    - RLS sur driver_notifications
    - Pas de GRANT public, lecture via RPC dédiée `driver_list_notifications(p_token)` et `driver_mark_notification_read(p_token, p_notification_id)`
*/

CREATE TABLE IF NOT EXISTS driver_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL REFERENCES drivers(id) ON DELETE CASCADE,
  kind text NOT NULL,
  title text NOT NULL DEFAULT '',
  body text NOT NULL DEFAULT '',
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  read_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_driver_notifications_driver ON driver_notifications(driver_id, created_at DESC);

ALTER TABLE driver_notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins read driver_notifications" ON driver_notifications;
CREATE POLICY "Admins read driver_notifications"
  ON driver_notifications
  FOR SELECT
  TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid() AND a.role IN ('super_admin','admin','agent')));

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

  INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
  VALUES (auth.uid(), 'trip.assign', 'trips', p_trip_id::text,
          jsonb_build_object('driver_id', p_driver_id, 'vehicle_planned_id', p_vehicle_planned_id, 'reason', p_reason),
          true);

  IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM v_trip.driver_id THEN
    INSERT INTO driver_notifications(driver_id, kind, title, body, metadata)
    VALUES (
      p_driver_id,
      'trip_assigned',
      'Nouveau trajet assigne',
      'Un trajet du ' || v_trip.trip_date::text || ' vous a ete assigne.',
      jsonb_build_object('trip_id', p_trip_id, 'trip_date', v_trip.trip_date, 'direction', v_trip.direction)
    );
  END IF;

  RETURN jsonb_build_object('ok', true);
END;
$$;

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

  INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
  VALUES (auth.uid(), 'trip.confirm_vehicle_actual', 'trips', p_trip_id::text,
          jsonb_build_object('vehicle_actual_id', p_vehicle_actual_id, 'reason', p_reason),
          true);

  RETURN jsonb_build_object('ok', true);
END;
$$;

-- RPCs chauffeur: lister / marquer comme lue ses notifications
CREATE OR REPLACE FUNCTION driver_list_notifications(p_token text, p_limit int DEFAULT 20)
RETURNS TABLE (id uuid, kind text, title text, body text, metadata jsonb, read_at timestamptz, created_at timestamptz)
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
  SELECT n.id, n.kind, n.title, n.body, n.metadata, n.read_at, n.created_at
    FROM driver_notifications n
   WHERE n.driver_id = v_driver_id
   ORDER BY n.created_at DESC
   LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 20), 100));
END;
$$;

REVOKE EXECUTE ON FUNCTION driver_list_notifications(text,int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION driver_list_notifications(text,int) TO anon, authenticated;

CREATE OR REPLACE FUNCTION driver_mark_notification_read(p_token text, p_notification_id uuid)
RETURNS jsonb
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
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;

  UPDATE driver_notifications
     SET read_at = now()
   WHERE id = p_notification_id AND driver_id = v_driver_id AND read_at IS NULL;

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION driver_mark_notification_read(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION driver_mark_notification_read(text,uuid) TO anon, authenticated;
