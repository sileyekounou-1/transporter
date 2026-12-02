/*
  # V14 - Dispatch par periode + jours desactives

  1. Nouvelle table `trip_day_disabled`
    - Un jour peut etre desactive par l'administrateur pour bloquer la disponibilite cote client et annuler les trajets concernes.
    - Stocke la date (cle primaire), le motif, l'auteur et l'horodatage.
    - Lisible publiquement (anon) afin de griser les dates dans le calendrier de reservation.

  2. Fonction `ensure_daily_trips(p_from, p_to)`
    - Garantit la presence des deux trajets quotidiens (07h Cotonou->Lome et 16h Lome->Cotonou) pour chaque date de la plage, de maniere idempotente.
    - Ne cree pas de trajet si un jour est dans `trip_day_disabled`.

  3. Nouvelles RPCs admin SECURITY DEFINER
    - admin_disable_trip_day / admin_enable_trip_day
    - admin_assign_driver_range / admin_unassign_driver_range
    - list_disabled_days_public / admin_list_disabled_days

  4. Securite
    - RLS activee sur trip_day_disabled. SELECT public, INSERT/DELETE admin.
    - RPCs verrouillees : REVOKE PUBLIC puis GRANT specifique.

  5. Notes importantes
    - Aucun DROP destructif. Aucun changement de schema existant.
    - Les `action` de trip_assignment_history restent compatibles (reuse de 'assign_driver' et 'unassign' avec reason prefixe).
*/

CREATE TABLE IF NOT EXISTS trip_day_disabled (
  day date PRIMARY KEY,
  reason text NOT NULL DEFAULT '',
  disabled_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE trip_day_disabled ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read disabled days" ON trip_day_disabled;
CREATE POLICY "Public read disabled days"
  ON trip_day_disabled
  FOR SELECT
  TO anon, authenticated
  USING (true);

DROP POLICY IF EXISTS "Admins insert disabled days" ON trip_day_disabled;
CREATE POLICY "Admins insert disabled days"
  ON trip_day_disabled
  FOR INSERT
  TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid() AND a.role IN ('super_admin','admin')));

DROP POLICY IF EXISTS "Admins delete disabled days" ON trip_day_disabled;
CREATE POLICY "Admins delete disabled days"
  ON trip_day_disabled
  FOR DELETE
  TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid() AND a.role IN ('super_admin','admin')));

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
      INSERT INTO trips(trip_date, direction, departure_time, capacity, status)
      VALUES (v_d, 'cotonou_to_lome', '07:00', 3, 'open')
      ON CONFLICT (trip_date, direction) DO NOTHING;
      GET DIAGNOSTICS v_rows = ROW_COUNT;
      v_inserted := v_inserted + v_rows;

      INSERT INTO trips(trip_date, direction, departure_time, capacity, status)
      VALUES (v_d, 'lome_to_cotonou', '16:00', 3, 'open')
      ON CONFLICT (trip_date, direction) DO NOTHING;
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

CREATE OR REPLACE FUNCTION admin_disable_trip_day(p_date date, p_reason text DEFAULT '')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text;
  v_active_count int;
  v_trip RECORD;
  v_booking RECORD;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role NOT IN ('super_admin','admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF p_date IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_date');
  END IF;

  SELECT COUNT(*) INTO v_active_count
  FROM bookings
  WHERE trip_date = p_date
    AND status IN ('confirmed','payment_initiated','pending_payment');

  IF v_active_count >= 2 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'day_has_two_bookings', 'active_bookings', v_active_count);
  END IF;

  INSERT INTO trip_day_disabled(day, reason, disabled_by)
  VALUES (p_date, COALESCE(p_reason,''), auth.uid())
  ON CONFLICT (day) DO UPDATE SET reason = EXCLUDED.reason, disabled_by = EXCLUDED.disabled_by, created_at = now();

  FOR v_trip IN SELECT id, direction, driver_id FROM trips WHERE trip_date = p_date AND status NOT IN ('cancelled','done') LOOP
    UPDATE trips SET status = 'cancelled' WHERE id = v_trip.id;
    IF v_trip.driver_id IS NOT NULL THEN
      INSERT INTO driver_notifications(driver_id, kind, title, body, metadata)
      VALUES (
        v_trip.driver_id,
        'trip_day_disabled',
        'Journee annulee par l administrateur',
        'Le trajet du ' || p_date::text || ' a ete annule. Motif: ' || COALESCE(p_reason,'(non precise)'),
        jsonb_build_object('trip_id', v_trip.id, 'trip_date', p_date, 'direction', v_trip.direction, 'reason', p_reason)
      );
    END IF;
  END LOOP;

  FOR v_booking IN SELECT id, reference, whatsapp, email FROM bookings
                   WHERE trip_date = p_date
                     AND status IN ('confirmed','payment_initiated','pending_payment') LOOP
    UPDATE bookings
       SET status = 'cancelled',
           notes = COALESCE(notes,'') || E'\n[day_disabled] ' || COALESCE(p_reason,'')
     WHERE id = v_booking.id;

    INSERT INTO notifications(booking_id, channel, recipient, subject, body, status)
    VALUES (
      v_booking.id,
      'email',
      COALESCE(NULLIF(v_booking.email,''), v_booking.whatsapp),
      'Trajet annule - remboursement en cours',
      'Votre reservation ' || v_booking.reference || ' pour le ' || p_date::text || ' est annulee (motif: ' || COALESCE(p_reason,'non precise') || '). Un remboursement integral sera traite par notre equipe.',
      'pending'
    );
  END LOOP;

  INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
  VALUES (auth.uid(), 'trip_day.disable', 'trip_day_disabled', p_date::text,
          jsonb_build_object('reason', p_reason, 'active_bookings', v_active_count),
          true);

  RETURN jsonb_build_object('ok', true, 'active_bookings', v_active_count);
END;
$$;

REVOKE ALL ON FUNCTION admin_disable_trip_day(date, text) FROM public;
GRANT EXECUTE ON FUNCTION admin_disable_trip_day(date, text) TO authenticated;

CREATE OR REPLACE FUNCTION admin_enable_trip_day(p_date date)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role NOT IN ('super_admin','admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  DELETE FROM trip_day_disabled WHERE day = p_date;

  UPDATE trips SET status = 'open' WHERE trip_date = p_date AND status = 'cancelled';

  INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
  VALUES (auth.uid(), 'trip_day.enable', 'trip_day_disabled', p_date::text, '{}'::jsonb, true);

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE ALL ON FUNCTION admin_enable_trip_day(date) FROM public;
GRANT EXECUTE ON FUNCTION admin_enable_trip_day(date) TO authenticated;

CREATE OR REPLACE FUNCTION admin_assign_driver_range(
  p_driver_id uuid,
  p_vehicle_planned_id uuid,
  p_from date,
  p_to date,
  p_directions text[] DEFAULT ARRAY['cotonou_to_lome','lome_to_cotonou'],
  p_weekdays int[] DEFAULT NULL,
  p_force boolean DEFAULT false,
  p_reason text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text;
  v_driver_status text;
  v_vehicle_status text;
  v_trip RECORD;
  v_impacted int := 0;
  v_skipped_assigned int := 0;
  v_skipped_disabled int := 0;
  v_skipped_weekday int := 0;
  v_prev_driver uuid;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role NOT IN ('super_admin','admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF p_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'driver_required');
  END IF;
  IF p_from IS NULL OR p_to IS NULL OR p_to < p_from THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_range');
  END IF;

  SELECT status INTO v_driver_status FROM drivers WHERE id = p_driver_id;
  IF v_driver_status IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'driver_not_found');
  END IF;
  IF v_driver_status <> 'active' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'driver_not_active');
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

  PERFORM ensure_daily_trips(p_from, p_to);

  FOR v_trip IN
    SELECT id, trip_date, direction, driver_id, vehicle_planned_id, vehicle_actual_id, status
      FROM trips
     WHERE trip_date BETWEEN p_from AND p_to
       AND direction = ANY(p_directions)
       AND status NOT IN ('cancelled','done')
     ORDER BY trip_date, departure_time
  LOOP
    IF EXISTS (SELECT 1 FROM trip_day_disabled WHERE day = v_trip.trip_date) THEN
      v_skipped_disabled := v_skipped_disabled + 1;
      CONTINUE;
    END IF;
    IF p_weekdays IS NOT NULL AND array_length(p_weekdays, 1) > 0 THEN
      IF NOT (EXTRACT(ISODOW FROM v_trip.trip_date)::int = ANY(p_weekdays)) THEN
        v_skipped_weekday := v_skipped_weekday + 1;
        CONTINUE;
      END IF;
    END IF;
    IF v_trip.driver_id IS NOT NULL AND v_trip.driver_id <> p_driver_id AND NOT p_force THEN
      v_skipped_assigned := v_skipped_assigned + 1;
      CONTINUE;
    END IF;
    IF v_trip.driver_id = p_driver_id AND (p_vehicle_planned_id IS NULL OR v_trip.vehicle_planned_id = p_vehicle_planned_id) THEN
      CONTINUE;
    END IF;

    v_prev_driver := v_trip.driver_id;

    UPDATE trips
       SET driver_id = p_driver_id,
           vehicle_planned_id = COALESCE(p_vehicle_planned_id, vehicle_planned_id)
     WHERE id = v_trip.id;

    INSERT INTO trip_assignment_history(
      trip_id, actor_user_id, actor_kind, action,
      before_driver_id, after_driver_id,
      before_vehicle_planned_id, after_vehicle_planned_id,
      before_vehicle_actual_id, after_vehicle_actual_id,
      reason
    ) VALUES (
      v_trip.id, auth.uid(), 'admin', 'assign_driver',
      v_trip.driver_id, p_driver_id,
      v_trip.vehicle_planned_id, COALESCE(p_vehicle_planned_id, v_trip.vehicle_planned_id),
      v_trip.vehicle_actual_id, v_trip.vehicle_actual_id,
      '[range ' || p_from::text || '..' || p_to::text || '] ' || COALESCE(p_reason,'')
    );

    IF p_force AND v_prev_driver IS NOT NULL AND v_prev_driver <> p_driver_id THEN
      INSERT INTO driver_notifications(driver_id, kind, title, body, metadata)
      VALUES (
        v_prev_driver,
        'trip_unassigned',
        'Trajet reaffecte',
        'Votre affectation sur le ' || v_trip.trip_date::text || ' (' || v_trip.direction || ') a ete remplacee par l administrateur.',
        jsonb_build_object('trip_id', v_trip.id, 'trip_date', v_trip.trip_date, 'direction', v_trip.direction)
      );
    END IF;

    v_impacted := v_impacted + 1;
  END LOOP;

  IF v_impacted > 0 THEN
    INSERT INTO driver_notifications(driver_id, kind, title, body, metadata)
    VALUES (
      p_driver_id,
      'trip_assigned_range',
      'Nouvelle tournee assignee',
      v_impacted::text || ' trajet(s) vous ont ete assignes du ' || p_from::text || ' au ' || p_to::text || '.',
      jsonb_build_object(
        'from', p_from, 'to', p_to, 'impacted', v_impacted,
        'directions', p_directions, 'reason', p_reason
      )
    );
  END IF;

  INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
  VALUES (auth.uid(), 'trip.assign_range', 'trips', p_driver_id::text,
          jsonb_build_object(
            'driver_id', p_driver_id, 'vehicle_planned_id', p_vehicle_planned_id,
            'from', p_from, 'to', p_to, 'directions', p_directions,
            'force', p_force, 'impacted', v_impacted,
            'skipped_assigned', v_skipped_assigned, 'skipped_disabled', v_skipped_disabled,
            'skipped_weekday', v_skipped_weekday, 'reason', p_reason
          ),
          true);

  RETURN jsonb_build_object(
    'ok', true,
    'impacted', v_impacted,
    'skipped_assigned', v_skipped_assigned,
    'skipped_disabled', v_skipped_disabled,
    'skipped_weekday', v_skipped_weekday
  );
END;
$$;

REVOKE ALL ON FUNCTION admin_assign_driver_range(uuid, uuid, date, date, text[], int[], boolean, text) FROM public;
GRANT EXECUTE ON FUNCTION admin_assign_driver_range(uuid, uuid, date, date, text[], int[], boolean, text) TO authenticated;

CREATE OR REPLACE FUNCTION admin_unassign_driver_range(
  p_driver_id uuid,
  p_from date,
  p_to date
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text;
  v_trip RECORD;
  v_count int := 0;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role NOT IN ('super_admin','admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF p_driver_id IS NULL OR p_from IS NULL OR p_to IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_params');
  END IF;

  FOR v_trip IN
    SELECT id, trip_date, direction, vehicle_planned_id, vehicle_actual_id
      FROM trips
     WHERE driver_id = p_driver_id
       AND trip_date BETWEEN p_from AND p_to
       AND status NOT IN ('cancelled','done')
  LOOP
    UPDATE trips SET driver_id = NULL WHERE id = v_trip.id;

    INSERT INTO trip_assignment_history(
      trip_id, actor_user_id, actor_kind, action,
      before_driver_id, after_driver_id,
      before_vehicle_planned_id, after_vehicle_planned_id,
      before_vehicle_actual_id, after_vehicle_actual_id,
      reason
    ) VALUES (
      v_trip.id, auth.uid(), 'admin', 'unassign',
      p_driver_id, NULL,
      v_trip.vehicle_planned_id, v_trip.vehicle_planned_id,
      v_trip.vehicle_actual_id, v_trip.vehicle_actual_id,
      '[range unassign ' || p_from::text || '..' || p_to::text || ']'
    );
    v_count := v_count + 1;
  END LOOP;

  IF v_count > 0 THEN
    INSERT INTO driver_notifications(driver_id, kind, title, body, metadata)
    VALUES (
      p_driver_id,
      'trip_unassigned_range',
      'Tournee liberee',
      v_count::text || ' trajet(s) vous ont ete retires du ' || p_from::text || ' au ' || p_to::text || '.',
      jsonb_build_object('from', p_from, 'to', p_to, 'count', v_count)
    );
  END IF;

  INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
  VALUES (auth.uid(), 'trip.unassign_range', 'trips', p_driver_id::text,
          jsonb_build_object('from', p_from, 'to', p_to, 'count', v_count), true);

  RETURN jsonb_build_object('ok', true, 'count', v_count);
END;
$$;

REVOKE ALL ON FUNCTION admin_unassign_driver_range(uuid, date, date) FROM public;
GRANT EXECUTE ON FUNCTION admin_unassign_driver_range(uuid, date, date) TO authenticated;

CREATE OR REPLACE FUNCTION list_disabled_days_public(p_from date, p_to date)
RETURNS TABLE (day date, reason text)
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT day, reason FROM trip_day_disabled
   WHERE day BETWEEN COALESCE(p_from, '1900-01-01'::date) AND COALESCE(p_to, '2999-12-31'::date)
   ORDER BY day;
$$;

REVOKE ALL ON FUNCTION list_disabled_days_public(date, date) FROM public;
GRANT EXECUTE ON FUNCTION list_disabled_days_public(date, date) TO anon, authenticated;

CREATE OR REPLACE FUNCTION admin_list_disabled_days(p_from date, p_to date)
RETURNS TABLE (day date, reason text, disabled_by uuid, created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role NOT IN ('super_admin','admin','agent') THEN
    RETURN;
  END IF;
  RETURN QUERY
    SELECT d.day, d.reason, d.disabled_by, d.created_at
      FROM trip_day_disabled d
     WHERE d.day BETWEEN COALESCE(p_from, '1900-01-01'::date) AND COALESCE(p_to, '2999-12-31'::date)
     ORDER BY d.day;
END;
$$;

REVOKE ALL ON FUNCTION admin_list_disabled_days(date, date) FROM public;
GRANT EXECUTE ON FUNCTION admin_list_disabled_days(date, date) TO authenticated;
