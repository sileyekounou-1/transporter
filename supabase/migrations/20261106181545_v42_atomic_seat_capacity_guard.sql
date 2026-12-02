/*
# v42 - Atomic seat capacity guard (no double booking)

## Plain-English summary
Two customers booking the last seat at the same moment could both get a ticket, because
availability was checked in one request and the booking saved in another. The database
itself now serialises bookings per (direction, date) and refuses any booking, confirmation
or proof submission that would exceed capacity.

## New functions
1. `booking_holds_seat(status, expires_at)` - single rule for "this booking occupies a seat":
   confirmed, or pending_payment / payment_initiated whose hold has not expired.
2. `covoiturage_capacity(direction)` and `covoiturage_seats_held(...)` - one seat count used
   by both the availability check and the guard.
3. `bookings_capacity_guard()` trigger (BEFORE INSERT / UPDATE of seat-relevant columns):
   takes a transaction advisory lock per direction+date, recounts, raises `trip_full`,
   `vehicle_taken` or `too_many_pending`. Also forces the 1h hold on public inserts.
4. `client_submit_payment_proof(reference, tx_ref, note, proof_url)` - server-side proof
   submission: records the proof and extends the hold to 24h only if the seat is still held.
5. `confirm_booking_payment(booking_id, amount, reference)` - used by the payment webhook:
   idempotent per transaction reference, never confirms an expired/cancelled booking or a
   booking whose seat is gone; such payments are marked `disputed` and the admin is alerted.

## Modified
- `check_trip_availability` covoiturage branch uses the shared seat count (ignores lapsed holds).
- `expire_stale_bookings` also expires lapsed `payment_initiated` holds.
- `enforce_covoiturage_amount` consumes the coupon atomically in the same transaction
  (row lock), so a single-use coupon cannot be used twice concurrently.
- Existing payment_initiated bookings get a 24h hold from now so none expire abruptly.

## Security
- Public insert policy on bookings now only allows status `pending_payment`.
- Helper functions are SECURITY DEFINER (they must see all bookings) with EXECUTE revoked
  from PUBLIC; only the proof RPC is callable by anon/authenticated, and
  `confirm_booking_payment` only by service_role.
- Unique index on confirmed kkiapay payment references (webhook idempotency).
*/

UPDATE bookings SET expires_at = now() + interval '24 hours'
WHERE status = 'payment_initiated' AND (expires_at IS NULL OR expires_at < now() + interval '24 hours');

CREATE OR REPLACE FUNCTION public.booking_holds_seat(p_status text, p_expires_at timestamptz)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT p_status = 'confirmed'
    OR (p_status IN ('pending_payment','payment_initiated')
        AND (p_expires_at IS NULL OR p_expires_at > now()));
$$;

CREATE OR REPLACE FUNCTION public.covoiturage_capacity(p_direction text)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT COALESCE((SELECT seats_per_vehicle FROM travel_zones
                   WHERE (origin_city || '_to_' || destination_city) = p_direction LIMIT 1), 6);
$$;

CREATE OR REPLACE FUNCTION public.covoiturage_seats_held(p_direction text, p_date date, p_time time, p_exclude uuid)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT COALESCE(SUM(GREATEST(COALESCE(b.passenger_count, 1), 1)), 0)::int
  FROM bookings b
  WHERE b.direction = p_direction AND b.trip_date = p_date AND b.formula = 'covoiturage'
    AND booking_holds_seat(b.status, b.expires_at)
    AND (p_time IS NULL OR to_char(b.departure_time, 'HH24:MI') = to_char(p_time, 'HH24:MI'))
    AND b.id IS DISTINCT FROM p_exclude;
$$;

REVOKE EXECUTE ON FUNCTION public.covoiturage_capacity(text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.covoiturage_seats_held(text, date, time, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.bookings_capacity_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  v_cap int; v_used int; v_vehicles int; v_priv int; v_cov int; v_pending int;
BEGIN
  IF TG_OP = 'INSERT' AND NEW.status = 'pending_payment' THEN
    NEW.expires_at := now() + interval '1 hour';
  END IF;

  IF NOT booking_holds_seat(NEW.status, NEW.expires_at) THEN
    RETURN NEW;
  END IF;

  -- Seat already counted and nothing that affects capacity changed.
  IF TG_OP = 'UPDATE' AND booking_holds_seat(OLD.status, OLD.expires_at)
     AND NEW.trip_date = OLD.trip_date AND NEW.direction = OLD.direction
     AND NEW.formula = OLD.formula
     AND NEW.departure_time IS NOT DISTINCT FROM OLD.departure_time
     AND COALESCE(NEW.passenger_count, 1) <= COALESCE(OLD.passenger_count, 1)
     AND NEW.vehicle_preference_id IS NOT DISTINCT FROM OLD.vehicle_preference_id THEN
    RETURN NEW;
  END IF;

  -- Serialises concurrent bookings for the same direction+date; released at commit.
  PERFORM pg_advisory_xact_lock(hashtext('booking_capacity:' || NEW.direction || ':' || NEW.trip_date::text));

  IF TG_OP = 'INSERT' THEN
    SELECT count(*) INTO v_pending FROM bookings
    WHERE whatsapp = NEW.whatsapp AND status = 'pending_payment' AND expires_at > now();
    IF v_pending >= 6 THEN
      RAISE EXCEPTION 'too_many_pending';
    END IF;
  END IF;

  IF NEW.formula = 'covoiturage' THEN
    v_cap := covoiturage_capacity(NEW.direction);
    v_used := covoiturage_seats_held(NEW.direction, NEW.trip_date, NEW.departure_time, NEW.id);
    IF v_used + GREATEST(COALESCE(NEW.passenger_count, 1), 1) > v_cap THEN
      RAISE EXCEPTION 'trip_full';
    END IF;
  ELSE
    IF NEW.vehicle_preference_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM bookings b
      WHERE b.direction = NEW.direction AND b.trip_date = NEW.trip_date
        AND b.formula = 'privatisation' AND b.vehicle_preference_id = NEW.vehicle_preference_id
        AND booking_holds_seat(b.status, b.expires_at) AND b.id <> NEW.id
    ) THEN
      RAISE EXCEPTION 'vehicle_taken';
    END IF;
    SELECT count(*) INTO v_vehicles FROM vehicles WHERE status = 'active';
    SELECT count(*) INTO v_priv FROM bookings b
    WHERE b.direction = NEW.direction AND b.trip_date = NEW.trip_date
      AND b.formula = 'privatisation' AND booking_holds_seat(b.status, b.expires_at) AND b.id <> NEW.id;
    v_cov := covoiturage_seats_held(NEW.direction, NEW.trip_date, NULL, NULL);
    IF v_vehicles - v_priv - CEIL(v_cov::numeric / 3)::int <= 0 THEN
      RAISE EXCEPTION 'trip_full';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.bookings_capacity_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_zz_capacity_guard ON bookings;
CREATE TRIGGER trg_zz_capacity_guard
BEFORE INSERT OR UPDATE OF status, trip_date, direction, departure_time, passenger_count,
  vehicle_preference_id, formula, expires_at
ON bookings FOR EACH ROW EXECUTE FUNCTION bookings_capacity_guard();

DROP POLICY IF EXISTS "Public creates pending booking" ON bookings;
CREATE POLICY "Public creates pending booking" ON bookings FOR INSERT TO anon, authenticated
WITH CHECK (
  status = 'pending_payment'
  AND COALESCE(amount, 0) >= 0
  AND length(COALESCE(first_name, '')) > 0
  AND length(COALESCE(last_name, '')) > 0
  AND length(COALESCE(whatsapp, '')) > 0
  AND ((formula = 'covoiturage' AND COALESCE(passenger_count, 0) BETWEEN 1 AND 3)
    OR (formula = 'privatisation' AND COALESCE(passenger_count, 0) BETWEEN 1 AND 6))
);

CREATE OR REPLACE FUNCTION public.expire_stale_bookings()
RETURNS integer LANGUAGE plpgsql SET search_path TO 'public' AS $$
DECLARE affected int;
BEGIN
  WITH upd AS (
    UPDATE bookings SET status = 'expired', updated_at = now()
    WHERE status IN ('pending_payment','payment_initiated') AND expires_at < now()
    RETURNING id
  ) SELECT count(*) INTO affected FROM upd;
  RETURN affected;
END;
$$;

CREATE OR REPLACE FUNCTION public.check_trip_availability(p_direction text, p_trip_date date, p_passenger_count integer DEFAULT 1, p_formula text DEFAULT 'covoiturage'::text, p_departure_time text DEFAULT NULL::text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE
v_tz text; v_today date; v_now_min int; v_hour int; v_min int; v_slot_min int;
v_seats_used int; v_conflict int; v_capacity int; v_zone_active boolean; v_day_closed boolean;
BEGIN
SELECT EXISTS (
  SELECT 1 FROM trip_day_disabled d
  WHERE d.day = p_trip_date
    AND (d.direction IS NULL OR d.direction = p_direction)
    AND (d.formula IS NULL OR d.formula = p_formula)
) INTO v_day_closed;
IF v_day_closed THEN
  RETURN jsonb_build_object('ok', false, 'reason', 'day_closed');
END IF;

SELECT is_active INTO v_zone_active FROM travel_zones
WHERE (origin_city || '_to_' || destination_city) = p_direction LIMIT 1;
IF FOUND AND NOT v_zone_active THEN
  RETURN jsonb_build_object('ok', false, 'reason', 'zone_inactive');
END IF;

v_capacity := covoiturage_capacity(p_direction);
v_tz := CASE WHEN p_direction LIKE 'cotonou%' THEN 'Africa/Porto-Novo' ELSE 'Africa/Lome' END;
v_today := (now() AT TIME ZONE v_tz)::date;

IF p_trip_date < v_today THEN
  RETURN jsonb_build_object('ok', false, 'reason', 'past_date');
END IF;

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

IF p_formula = 'privatisation' THEN
  IF p_departure_time IS NULL OR p_departure_time = '' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'time_required');
  END IF;
  v_hour := split_part(p_departure_time, ':', 1)::int;
  SELECT count(*) INTO v_conflict FROM bookings b
  WHERE b.direction = p_direction AND b.trip_date = p_trip_date AND b.formula = 'privatisation'
    AND booking_holds_seat(b.status, b.expires_at)
    AND EXTRACT(HOUR FROM b.departure_time) = v_hour;
  IF v_conflict > 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'slot_taken', 'remaining', 0, 'capacity', 1);
  END IF;
  RETURN jsonb_build_object('ok', true, 'remaining', 1, 'capacity', 1);
END IF;

v_seats_used := covoiturage_seats_held(p_direction, p_trip_date,
  CASE WHEN p_departure_time IS NULL OR p_departure_time = '' THEN NULL ELSE p_departure_time::time END, NULL);

IF v_seats_used + COALESCE(p_passenger_count, 1) > v_capacity THEN
  RETURN jsonb_build_object('ok', false, 'reason', 'full',
    'remaining', GREATEST(0, v_capacity - v_seats_used), 'capacity', v_capacity);
END IF;
RETURN jsonb_build_object('ok', true,
  'remaining', v_capacity - v_seats_used - COALESCE(p_passenger_count, 1), 'capacity', v_capacity);
END;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_covoiturage_amount()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE
v_cfg jsonb; v_base integer; v_urgent integer; v_count integer; v_gross integer;
v_discount integer := 0; v_allowed integer := 0; v_c record;
BEGIN
IF NEW.formula IS DISTINCT FROM 'covoiturage' THEN
  RETURN NEW;
END IF;

SELECT value INTO v_cfg FROM public.app_settings WHERE key = 'covoiturage_pricing';
v_base := COALESCE((v_cfg->>'base_price')::integer, 10000);
v_urgent := COALESCE((v_cfg->>'urgent_surcharge')::integer, 5000);
v_count := GREATEST(COALESCE(NEW.passenger_count, 1), 1);
v_gross := v_base * v_count;
IF COALESCE(NEW.urgent, false) THEN
  v_gross := v_gross + (v_urgent * v_count);
END IF;

IF COALESCE(btrim(NEW.coupon_code), '') <> '' THEN
  -- Row lock makes the uses < max_uses check and the increment atomic.
  SELECT * INTO v_c FROM public.coupons
  WHERE code = upper(btrim(NEW.coupon_code))
    AND status = 'active'
    AND (expires_at IS NULL OR expires_at > now())
    AND COALESCE(uses, 0) < COALESCE(max_uses, 1)
    AND COALESCE(min_amount, 0) <= v_gross
  LIMIT 1
  FOR UPDATE;

  IF v_c.id IS NOT NULL
     AND (v_c.client_whatsapp IS NULL OR v_c.client_whatsapp = ''
          OR v_c.client_whatsapp = btrim(COALESCE(NEW.whatsapp, ''))) THEN
    IF v_c.type = 'percentage' THEN
      v_allowed := round(v_gross * COALESCE(v_c.value, 0)::numeric / 100)::integer;
    ELSIF v_c.type = 'fixed' THEN
      v_allowed := COALESCE(v_c.value, 0);
    ELSIF v_c.type = 'free_trip' THEN
      v_allowed := v_gross;
    END IF;
  END IF;
END IF;

v_discount := LEAST(GREATEST(COALESCE(NEW.discount_amount, 0), 0), GREATEST(v_allowed, 0));
v_discount := LEAST(v_discount, v_gross);

IF v_discount > 0 AND v_c.id IS NOT NULL THEN
  UPDATE coupons
  SET uses = COALESCE(uses, 0) + 1,
      status = CASE WHEN COALESCE(uses, 0) + 1 >= COALESCE(max_uses, 1) THEN 'used' ELSE status END
  WHERE id = v_c.id;
END IF;

NEW.discount_amount := v_discount;
NEW.amount := GREATEST(v_gross - v_discount, 0);
RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.client_submit_payment_proof(p_reference text, p_tx_ref text, p_note text, p_proof_url text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_b record; v_count int;
BEGIN
  SELECT id, status, expires_at, amount INTO v_b FROM bookings
  WHERE reference = btrim(COALESCE(p_reference, '')) FOR UPDATE;
  IF v_b.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_found');
  END IF;
  IF NOT (v_b.status IN ('pending_payment','payment_initiated') AND booking_holds_seat(v_b.status, v_b.expires_at)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'expired');
  END IF;
  SELECT count(*) INTO v_count FROM payments WHERE booking_id = v_b.id AND status = 'proof_received';
  IF v_count >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'too_many');
  END IF;

  INSERT INTO payments (booking_id, method, amount, reference, proof_note, proof_url, status)
  VALUES (v_b.id, 'kkiapay', GREATEST(COALESCE(v_b.amount, 0), 1),
          left(COALESCE(p_tx_ref, ''), 120), left(COALESCE(p_note, ''), 1000),
          left(COALESCE(p_proof_url, ''), 500), 'proof_received');

  UPDATE bookings SET status = 'payment_initiated', expires_at = now() + interval '24 hours', updated_at = now()
  WHERE id = v_b.id;

  RETURN jsonb_build_object('ok', true);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.client_submit_payment_proof(text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.client_submit_payment_proof(text, text, text, text) TO anon, authenticated;

CREATE UNIQUE INDEX IF NOT EXISTS payments_kkiapay_confirmed_ref_uniq
ON payments (reference) WHERE method = 'kkiapay' AND status = 'confirmed' AND reference <> '';

CREATE OR REPLACE FUNCTION public.confirm_booking_payment(p_booking_id uuid, p_amount integer, p_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_b record; v_ref text := COALESCE(p_reference, ''); v_reason text;
BEGIN
  IF v_ref <> '' AND EXISTS (SELECT 1 FROM payments WHERE method = 'kkiapay' AND status = 'confirmed' AND reference = v_ref) THEN
    RETURN jsonb_build_object('ok', true, 'result', 'duplicate');
  END IF;

  SELECT id, reference, status FROM bookings WHERE id = p_booking_id FOR UPDATE INTO v_b;
  IF v_b.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'result', 'not_found');
  END IF;

  IF v_b.status = 'confirmed' THEN
    INSERT INTO payments (booking_id, method, amount, reference, status)
    VALUES (v_b.id, 'kkiapay', p_amount, v_ref, 'confirmed');
    RETURN jsonb_build_object('ok', true, 'result', 'already_confirmed');
  END IF;

  IF v_b.status IN ('pending_payment','payment_initiated') THEN
    BEGIN
      UPDATE bookings SET status = 'confirmed', updated_at = now() WHERE id = v_b.id;
      INSERT INTO payments (booking_id, method, amount, reference, status)
      VALUES (v_b.id, 'kkiapay', p_amount, v_ref, 'confirmed');
      RETURN jsonb_build_object('ok', true, 'result', 'confirmed');
    EXCEPTION WHEN raise_exception THEN
      v_reason := SQLERRM;
    END;
  ELSE
    v_reason := 'booking_' || v_b.status;
  END IF;

  INSERT INTO payments (booking_id, method, amount, reference, status, validation_note)
  VALUES (v_b.id, 'kkiapay', p_amount, v_ref, 'disputed', v_reason);
  INSERT INTO notifications (channel, recipient, subject, body, booking_id, status)
  VALUES ('admin_ui', 'admin', 'Paiement reçu sans place disponible',
          'Réservation ' || v_b.reference || ' : paiement de ' || p_amount || ' XOF reçu mais billet non émis (' || v_reason || '). Rembourser ou replacer le client.',
          v_b.id, 'pending');
  RETURN jsonb_build_object('ok', true, 'result', 'disputed', 'reason', v_reason);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.confirm_booking_payment(uuid, integer, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_booking_payment(uuid, integer, text) TO service_role;
