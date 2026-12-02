/*
# v45 - 15-minute payment hold, hard 3-seat vehicle cap, scheduled expiry

## Plain-English summary
1. A new booking now holds its seats for 15 minutes (was 1 hour). Without a payment proof
   in that window the seats are released. Once a proof is sent in time, the seat stays held
   (no expiry) until the admin validates or rejects it (unchanged from v43).
2. Vehicles carry at most 3 passengers, always: zone setting is capped at 3 by a constraint
   and by the capacity helper; privatisation bookings are limited to 1-3 passengers.
3. Expired bookings are switched to `expired` automatically every 5 minutes (pg_cron).
   Seat counting already ignores lapsed holds, so this only cleans up statuses.
4. The public booking lookup now returns `expires_at` so the confirmation page can show a countdown.

## Security
- No new tables. Guard function keeps EXECUTE revoked from PUBLIC/anon/authenticated.
- Public insert policy tightened (privatisation passenger_count 1..3).
*/

CREATE EXTENSION IF NOT EXISTS pg_cron;

UPDATE travel_zones SET seats_per_vehicle = 3 WHERE seats_per_vehicle IS NULL OR seats_per_vehicle > 3 OR seats_per_vehicle < 1;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'travel_zones_seats_per_vehicle_max3') THEN
    ALTER TABLE travel_zones ADD CONSTRAINT travel_zones_seats_per_vehicle_max3 CHECK (seats_per_vehicle BETWEEN 1 AND 3);
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.zone_seats_per_vehicle(p_direction text)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
SELECT LEAST(GREATEST(COALESCE((SELECT seats_per_vehicle FROM travel_zones
WHERE (origin_city || '_to_' || destination_city) = p_direction LIMIT 1), 3), 1), 3);
$$;

CREATE OR REPLACE FUNCTION public.bookings_capacity_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE v_fleet int; v_used int; v_pending int;
BEGIN
IF TG_OP = 'INSERT' AND NEW.status = 'pending_payment' THEN
  NEW.expires_at := now() + interval '15 minutes';
END IF;

IF NOT booking_holds_seat(NEW.status, NEW.expires_at) THEN
  RETURN NEW;
END IF;

IF TG_OP = 'UPDATE' AND booking_holds_seat(OLD.status, OLD.expires_at)
AND NEW.trip_date = OLD.trip_date AND NEW.direction = OLD.direction
AND NEW.formula = OLD.formula
AND NEW.departure_time IS NOT DISTINCT FROM OLD.departure_time
AND COALESCE(NEW.passenger_count, 1) <= COALESCE(OLD.passenger_count, 1)
AND NEW.vehicle_preference_id IS NOT DISTINCT FROM OLD.vehicle_preference_id THEN
  RETURN NEW;
END IF;

PERFORM pg_advisory_xact_lock(hashtext('booking_capacity:' || NEW.direction || ':' || NEW.trip_date::text));

IF TG_OP = 'INSERT' THEN
  SELECT count(*) INTO v_pending FROM bookings
  WHERE whatsapp = NEW.whatsapp AND status = 'pending_payment' AND expires_at > now();
  IF v_pending >= 6 THEN
    RAISE EXCEPTION 'too_many_pending';
  END IF;
END IF;

SELECT count(*) INTO v_fleet FROM vehicles WHERE status = 'active';

IF NEW.formula = 'covoiturage' THEN
  v_used := fleet_vehicles_used(NEW.direction, NEW.trip_date, NEW.id, NEW.departure_time,
    GREATEST(COALESCE(NEW.passenger_count, 1), 1));
ELSE
  IF NEW.vehicle_preference_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM bookings b
    WHERE b.direction = NEW.direction AND b.trip_date = NEW.trip_date
    AND b.formula = 'privatisation' AND b.vehicle_preference_id = NEW.vehicle_preference_id
    AND booking_holds_seat(b.status, b.expires_at) AND b.id <> NEW.id
  ) THEN
    RAISE EXCEPTION 'vehicle_taken';
  END IF;
  v_used := fleet_vehicles_used(NEW.direction, NEW.trip_date, NEW.id, NULL, 0) + 1;
END IF;

IF v_used > v_fleet THEN
  RAISE EXCEPTION 'trip_full';
END IF;

RETURN NEW;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.bookings_capacity_guard() FROM PUBLIC, anon, authenticated;

DROP POLICY IF EXISTS "Public creates pending booking" ON bookings;
CREATE POLICY "Public creates pending booking" ON bookings FOR INSERT TO anon, authenticated
WITH CHECK (
  status = 'pending_payment'
  AND COALESCE(amount, 0) >= 0
  AND length(COALESCE(first_name, '')) > 0
  AND length(COALESCE(last_name, '')) > 0
  AND length(COALESCE(whatsapp, '')) > 0
  AND formula IN ('covoiturage','privatisation')
  AND COALESCE(passenger_count, 0) BETWEEN 1 AND 3
);

CREATE OR REPLACE FUNCTION public.get_booking_by_reference(p_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE
v_b public.bookings%ROWTYPE;
v_l public.bookings%ROWTYPE;
v_driver uuid;
v_found boolean := false;
BEGIN
IF p_reference IS NULL OR length(btrim(p_reference)) < 8 THEN
  RETURN NULL;
END IF;
SELECT * INTO v_b FROM public.bookings WHERE reference = btrim(p_reference) LIMIT 1;
IF v_b.id IS NULL THEN
  RETURN NULL;
END IF;
SELECT * INTO v_l FROM public.bookings
WHERE (linked_booking_id = v_b.id OR id = v_b.linked_booking_id) AND id <> v_b.id LIMIT 1;
v_found := v_l.id IS NOT NULL;
IF v_b.trip_id IS NOT NULL THEN
  SELECT driver_id INTO v_driver FROM public.trips WHERE id = v_b.trip_id;
END IF;
RETURN jsonb_build_object(
'booking', jsonb_build_object(
  'id', v_b.id, 'reference', v_b.reference, 'formula', v_b.formula,
  'direction', v_b.direction, 'trip_date', v_b.trip_date, 'departure_time', v_b.departure_time,
  'first_name', v_b.first_name, 'last_name', v_b.last_name, 'whatsapp', v_b.whatsapp,
  'amount', v_b.amount, 'status', v_b.status, 'location_id', v_b.location_id,
  'trip_id', v_b.trip_id, 'ticket_valid_from', v_b.ticket_valid_from,
  'ticket_valid_until', v_b.ticket_valid_until, 'linked_booking_id', v_b.linked_booking_id,
  'expires_at', v_b.expires_at
),
'linked', CASE WHEN v_found THEN jsonb_build_object(
  'id', v_l.id, 'reference', v_l.reference, 'direction', v_l.direction,
  'trip_date', v_l.trip_date, 'departure_time', v_l.departure_time,
  'amount', v_l.amount, 'status', v_l.status
) ELSE NULL END,
'driver_id', v_driver
);
END;
$function$;

DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'expire-stale-bookings') THEN
    PERFORM cron.unschedule('expire-stale-bookings');
  END IF;
  PERFORM cron.schedule('expire-stale-bookings', '*/5 * * * *', 'SELECT public.expire_stale_bookings()');
END $$;
