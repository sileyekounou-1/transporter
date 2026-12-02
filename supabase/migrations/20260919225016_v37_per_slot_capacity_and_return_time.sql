/*
# Fix capacity logic: per-slot seats + departure_time filtering

1. Modified Functions
   - `check_trip_availability`: Now filters covoiturage bookings by departure_time
     so each time slot has its own seat count. Uses `seats_per_vehicle` from
     `travel_zones` directly as the per-slot capacity (no longer multiplied by
     total fleet count). This means seats_per_vehicle IS the max seats per
     direction per departure_time per day.

2. Data Changes
   - `travel_zones.seats_per_vehicle` updated to 6 for all zones (max 6 passengers
     per departure slot, as configured by admin).

3. Important Notes
   - Previously, capacity = active_vehicles * seats_per_vehicle, pooled across ALL
     departure times. Now, capacity = seats_per_vehicle PER departure_time slot.
   - Round-trip return bookings store their own departure_time and count against
     the return slot's capacity.
*/

-- Update seats_per_vehicle to 6 (admin-intended max per departure slot)
UPDATE travel_zones SET seats_per_vehicle = 6;

-- Recreate check_trip_availability with per-slot capacity logic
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
BEGIN
  -- Look up zone
  SELECT is_active, seats_per_vehicle INTO v_zone_active, v_seats_per_vehicle
  FROM travel_zones
  WHERE (origin_city || '_to_' || destination_city) = p_direction
  LIMIT 1;

  IF FOUND AND NOT v_zone_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'zone_inactive');
  END IF;

  -- seats_per_vehicle is now the per-slot capacity directly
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
    -- Covoiturage: count seats used for THIS specific departure_time slot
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
