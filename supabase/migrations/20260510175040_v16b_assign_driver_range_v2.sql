/*
  # V16b - admin_assign_driver_range_v2 avec filtre service_type

  Nouvelle RPC qui reprend admin_assign_driver_range en ajoutant un parametre
  p_service_types text[] pour filtrer les trips par service_type ('covoiturage', 'privatisation').
  Si null, tous les service_types sont concernes (retro-compatible).
*/

CREATE OR REPLACE FUNCTION admin_assign_driver_range_v2(
  p_driver_id uuid,
  p_vehicle_planned_id uuid,
  p_from date,
  p_to date,
  p_directions text[] DEFAULT ARRAY['cotonou_to_lome','lome_to_cotonou'],
  p_weekdays int[] DEFAULT NULL,
  p_service_types text[] DEFAULT NULL,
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
  v_skipped_service int := 0;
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
    SELECT id, trip_date, direction, driver_id, vehicle_planned_id, vehicle_actual_id, status, service_type
      FROM trips
     WHERE trip_date BETWEEN p_from AND p_to
       AND direction = ANY(p_directions)
       AND status NOT IN ('cancelled','done')
     ORDER BY trip_date, departure_time
  LOOP
    IF p_service_types IS NOT NULL AND array_length(p_service_types, 1) > 0 THEN
      IF NOT (COALESCE(v_trip.service_type,'covoiturage') = ANY(p_service_types)) THEN
        v_skipped_service := v_skipped_service + 1;
        CONTINUE;
      END IF;
    END IF;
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
      '[range_v2 ' || p_from::text || '..' || p_to::text || '] ' || COALESCE(p_reason,'')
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
        'directions', p_directions, 'service_types', p_service_types, 'reason', p_reason
      )
    );
  END IF;

  INSERT INTO audit_logs(actor_id, action, resource, resource_id, metadata, success)
  VALUES (auth.uid(), 'trip.assign_range_v2', 'trips', p_driver_id::text,
          jsonb_build_object(
            'driver_id', p_driver_id, 'vehicle_planned_id', p_vehicle_planned_id,
            'from', p_from, 'to', p_to, 'directions', p_directions,
            'service_types', p_service_types,
            'force', p_force, 'impacted', v_impacted,
            'skipped_assigned', v_skipped_assigned, 'skipped_disabled', v_skipped_disabled,
            'skipped_weekday', v_skipped_weekday, 'skipped_service', v_skipped_service,
            'reason', p_reason
          ),
          true);

  RETURN jsonb_build_object(
    'ok', true,
    'impacted', v_impacted,
    'skipped_assigned', v_skipped_assigned,
    'skipped_disabled', v_skipped_disabled,
    'skipped_weekday', v_skipped_weekday,
    'skipped_service', v_skipped_service
  );
END;
$$;

REVOKE ALL ON FUNCTION admin_assign_driver_range_v2(uuid, uuid, date, date, text[], int[], text[], boolean, text) FROM public;
GRANT EXECUTE ON FUNCTION admin_assign_driver_range_v2(uuid, uuid, date, date, text[], int[], text[], boolean, text) TO authenticated;
