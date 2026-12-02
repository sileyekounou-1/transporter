/*
  # Freeze privatisation bookings

  1. Changes
    - Adds a guard to `check_trip_availability` that returns an error
      when `p_formula = 'privatisation'`, preventing any new privatisation bookings.
    - This is a temporary measure until the privatisation flow is redesigned.

  2. Security
    - No RLS changes
    - Function remains SECURITY DEFINER with existing grant restrictions
*/

CREATE OR REPLACE FUNCTION public.check_trip_availability(
  p_direction text,
  p_trip_date date,
  p_passenger_count int DEFAULT 1,
  p_formula text DEFAULT 'covoiturage',
  p_departure_time text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_tz text;
  v_today date;
  v_now_min int;
  v_hour int;
  v_min int;
  v_slot_min int;
  v_seats_used int;
  v_capacity constant int := 3;
BEGIN
  -- Reject privatisation bookings (frozen)
  IF p_formula = 'privatisation' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'privatisation_suspended');
  END IF;

  IF p_direction NOT IN ('cotonou_to_lome','lome_to_cotonou') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_direction');
  END IF;

  v_tz := CASE WHEN p_direction = 'cotonou_to_lome' THEN 'Africa/Porto-Novo' ELSE 'Africa/Lome' END;
  v_today := (now() AT TIME ZONE v_tz)::date;

  IF p_trip_date < v_today THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'past_date');
  END IF;

  -- Same-day time check: use provided departure time
  IF p_trip_date = v_today AND p_departure_time IS NOT NULL AND p_departure_time <> '' THEN
    v_now_min := EXTRACT(HOUR FROM (now() AT TIME ZONE v_tz))::int * 60
               + EXTRACT(MINUTE FROM (now() AT TIME ZONE v_tz))::int;
    v_hour := split_part(p_departure_time, ':', 1)::int;
    v_min := COALESCE(NULLIF(split_part(p_departure_time, ':', 2), ''), '0')::int;
    v_slot_min := v_hour * 60 + v_min;
    IF v_slot_min <= v_now_min THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'past_time');
    END IF;
  END IF;

  -- Covoiturage capacity check
  SELECT COALESCE(SUM(passenger_count), 0) INTO v_seats_used
  FROM bookings b
  WHERE b.direction = p_direction
    AND b.trip_date = p_trip_date
    AND b.formula = 'covoiturage'
    AND b.status IN ('confirmed','payment_initiated','pending_payment');

  IF v_seats_used + COALESCE(p_passenger_count, 1) > v_capacity THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'full', 'remaining', GREATEST(0, v_capacity - v_seats_used));
  END IF;

  RETURN jsonb_build_object('ok', true, 'remaining', v_capacity - v_seats_used - COALESCE(p_passenger_count, 1));
END;
$$;
