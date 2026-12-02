/*
# Add day-closed guard to check_trip_availability

1. Changes
  - check_trip_availability now queries trip_day_disabled at the start
  - If a matching closure row exists (direction is null or matches, formula is null or matches), 
    returns {ok: false, reason: 'day_closed'} immediately
  - This is the critical server-side guard that prevents bookings on admin-closed days

2. Security
  - Prevents bypass of client-side disabled-days checks
  - Matches direction (null = both) and formula (null = both)
*/

CREATE OR REPLACE FUNCTION check_trip_availability(
  p_direction text,
  p_trip_date date,
  p_passenger_count int DEFAULT 1,
  p_formula text DEFAULT 'covoiturage',
  p_departure_time text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_tz text;
  v_today date;
  v_now_min int;
  v_hour int;
  v_min int;
  v_slot_min int;
  v_seats_used int;
  v_conflict int;
  v_capacity int;
  v_zone_active boolean;
  v_seats_per_vehicle int;
  v_day_closed boolean;
BEGIN
  -- Day-closed guard: check trip_day_disabled
  SELECT EXISTS (
    SELECT 1 FROM trip_day_disabled d
    WHERE d.day = p_trip_date
      AND (d.direction IS NULL OR d.direction = p_direction)
      AND (d.formula IS NULL OR d.formula = p_formula)
  ) INTO v_day_closed;

  IF v_day_closed THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'day_closed');
  END IF;

  -- Look up zone
  SELECT is_active, seats_per_vehicle INTO v_zone_active, v_seats_per_vehicle
  FROM travel_zones
  WHERE (origin_city || '_to_' || destination_city) = p_direction
  LIMIT 1;

  IF FOUND AND NOT v_zone_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'zone_inactive');
  END IF;

  v_capacity := COALESCE(v_seats_per_vehicle, 6);

  -- Timezone
  v_tz := CASE
    WHEN p_direction LIKE 'cotonou%' THEN 'Africa/Porto-Novo'
    ELSE 'Africa/Lome'
  END;
  v_today := (now() AT TIME ZONE v_tz)::date;

  IF p_trip_date < v_today THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'past_date');
  END IF;

  IF p_trip_date = v_today THEN
    v_now_min := EXTRACT(HOUR FROM (now() AT TIME ZONE v_tz))::int * 60
      + EXTRACT(MINUTE FROM (now() AT TIME ZONE v_tz))::int;
    IF p_departure_time IS NOT NULL AND p_departure_time <> '' THEN
      v_hour := split_part(p_departure_time, ':', 1)::int;
      v_min := COALESCE(NULLIF(split_part(p_departure_time, ':', 2), ''), '0')::int;
      v_slot_min := v_hour * 60 + v_min;
      IF v_slot_min <= v_now_min THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'past_time');
      END IF;
    END IF;
  END IF;

  IF p_formula = 'privatisation' THEN
    IF p_departure_time IS NULL OR p_departure_time = '' THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'time_required');
    END IF;
    v_hour := split_part(p_departure_time, ':', 1)::int;
    SELECT count(*) INTO v_conflict
    FROM bookings b
    WHERE b.direction = p_direction
      AND b.trip_date = p_trip_date
      AND b.formula = 'privatisation'
      AND b.status IN ('confirmed','payment_initiated','pending_payment')
      AND EXTRACT(HOUR FROM (b.departure_time)::time) = v_hour;
    IF v_conflict > 0 THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'slot_taken', 'remaining', 0, 'capacity', 1);
    END IF;
    RETURN jsonb_build_object('ok', true, 'remaining', 1, 'capacity', 1);
  ELSE
    SELECT COALESCE(SUM(passenger_count), 0) INTO v_seats_used
    FROM bookings b
    WHERE b.direction = p_direction
      AND b.trip_date = p_trip_date
      AND b.formula = 'covoiturage'
      AND b.status IN ('confirmed','payment_initiated','pending_payment')
      AND (p_departure_time IS NULL
        OR p_departure_time = ''
        OR b.departure_time::text LIKE p_departure_time || '%');

    IF v_seats_used + COALESCE(p_passenger_count, 1) > v_capacity THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'full',
        'remaining', GREATEST(0, v_capacity - v_seats_used), 'capacity', v_capacity);
    END IF;
    RETURN jsonb_build_object('ok', true,
      'remaining', v_capacity - v_seats_used - COALESCE(p_passenger_count, 1),
      'capacity', v_capacity);
  END IF;
END;
$$;
