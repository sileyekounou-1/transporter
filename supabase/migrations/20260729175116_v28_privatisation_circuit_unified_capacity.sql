/*
# v28 — Circuit Privatisation dédié, tarif par véhicule & capacité unifiée stricte

## Résumé (langage clair)
Cette migration met en place trois choses attendues par le métier :

1. **Tarif de privatisation par véhicule** — chaque véhicule reçoit un prix de
   privatisation, avec un minimum garanti de 40 000 FCFA. Le prix se définit dans
   le back-office.
2. **Lieu de prise en charge personnalisé** — les réservations peuvent désormais
   stocker un lieu de départ choisi par le client (position GPS ou saisie manuelle),
   la ville déclarée (Cotonou ou Lomé), une adresse et un lien de carte. Le
   back-office pourra corriger ce lieu après discussion avec le client.
3. **Logique de capacité unifiée et stricte** — le nombre de places dépend du
   nombre de véhicules actifs. Chaque privatisation mobilise un véhicule entier ;
   le covoiturage occupe les véhicules restants par « vagues » de 3 places.

## Nouvelles colonnes
### vehicles
- `privatisation_price` (int, NOT NULL, défaut 40000, contrainte >= 40000) — prix
  d'une privatisation aller simple pour ce véhicule.

### bookings
- `pickup_city` (text, nullable, dans {'cotonou','lome'}) — ville déclarée du départ.
- `pickup_mode` (text, nullable, dans {'gps','manual'}) — méthode de saisie du lieu.
- `pickup_address` (text, nullable) — adresse/description du lieu de départ.
- `pickup_lat` (double precision, nullable) — latitude du point GPS.
- `pickup_lng` (double precision, nullable) — longitude du point GPS.
- `pickup_maps_url` (text, nullable) — lien Google Maps du point.

## Sécurité (RLS / policies)
- La policy d'insertion publique des réservations est mise à jour pour autoriser
  les privatisations (jusqu'à 6 voyageurs par véhicule) tout en conservant la
  limite 1..3 pour le covoiturage.

## Fonctions
1. `check_trip_availability` — réécrite : la capacité covoiturage vaut
   (véhicules_actifs - privatisations_du_jour) * 3, moins les places déjà prises.
   Les privatisations ne sont plus refusées.
2. `privatisation_availability(direction, date)` — liste les véhicules disponibles
   à la privatisation avec leur prix, en tenant compte des vagues de covoiturage.
3. `check_privatisation_slot(direction, date, vehicle_id)` — vérifie au moment de
   la réservation qu'un créneau privatisation reste libre pour ce véhicule.
4. `admin_set_vehicle_price(vehicle_id, price)` — réservé aux admins, fixe le prix
   d'un véhicule (minimum 40 000).
5. `admin_update_booking_pickup(...)` — réservé aux admins, corrige le lieu de
   prise en charge d'une réservation.

## Notes importantes
1. Aucune donnée existante n'est supprimée ; toutes les colonnes sont ajoutées de
   manière idempotente et les véhicules existants reçoivent 40 000 par défaut.
2. Les fonctions client (availability) sont exécutables par anon + authenticated ;
   les fonctions admin uniquement par authenticated avec contrôle du rôle.
*/

-- 1. Prix de privatisation par véhicule -------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='vehicles' AND column_name='privatisation_price'
  ) THEN
    ALTER TABLE vehicles ADD COLUMN privatisation_price integer NOT NULL DEFAULT 40000;
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'vehicles_privatisation_price_min'
  ) THEN
    ALTER TABLE vehicles
      ADD CONSTRAINT vehicles_privatisation_price_min CHECK (privatisation_price >= 40000);
  END IF;
END $$;

-- 2. Lieu de prise en charge sur les réservations ---------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='bookings' AND column_name='pickup_city') THEN
    ALTER TABLE bookings ADD COLUMN pickup_city text;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='bookings' AND column_name='pickup_mode') THEN
    ALTER TABLE bookings ADD COLUMN pickup_mode text;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='bookings' AND column_name='pickup_address') THEN
    ALTER TABLE bookings ADD COLUMN pickup_address text;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='bookings' AND column_name='pickup_lat') THEN
    ALTER TABLE bookings ADD COLUMN pickup_lat double precision;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='bookings' AND column_name='pickup_lng') THEN
    ALTER TABLE bookings ADD COLUMN pickup_lng double precision;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='bookings' AND column_name='pickup_maps_url') THEN
    ALTER TABLE bookings ADD COLUMN pickup_maps_url text;
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='bookings_pickup_city_valid') THEN
    ALTER TABLE bookings ADD CONSTRAINT bookings_pickup_city_valid
      CHECK (pickup_city IS NULL OR pickup_city IN ('cotonou','lome'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='bookings_pickup_mode_valid') THEN
    ALTER TABLE bookings ADD CONSTRAINT bookings_pickup_mode_valid
      CHECK (pickup_mode IS NULL OR pickup_mode IN ('gps','manual'));
  END IF;
END $$;

-- 3. Policy d'insertion publique : autoriser la privatisation ---------------
DROP POLICY IF EXISTS "Public creates pending booking" ON bookings;
CREATE POLICY "Public creates pending booking" ON bookings FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    (status = ANY (ARRAY['pending_payment'::text, 'payment_initiated'::text]))
    AND (COALESCE(amount, 0) >= 0)
    AND length(COALESCE(first_name, '')) > 0
    AND length(COALESCE(last_name, '')) > 0
    AND length(COALESCE(whatsapp, '')) > 0
    AND (
      (formula = 'covoiturage' AND COALESCE(passenger_count,0) BETWEEN 1 AND 3)
      OR (formula = 'privatisation' AND COALESCE(passenger_count,0) BETWEEN 1 AND 6)
    )
  );

-- 4. check_trip_availability : capacité fonction du nombre de véhicules ------
CREATE OR REPLACE FUNCTION public.check_trip_availability(
  p_direction text,
  p_trip_date date,
  p_passenger_count integer DEFAULT 1,
  p_formula text DEFAULT 'covoiturage'::text,
  p_departure_time text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_tz text;
  v_today date;
  v_now_min int;
  v_hour int;
  v_min int;
  v_slot_min int;
  v_vehicles int;
  v_priv int;
  v_seats_used int;
  v_capacity int;
  v_remaining int;
BEGIN
  IF p_direction NOT IN ('cotonou_to_lome','lome_to_cotonou') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_direction');
  END IF;

  v_tz := CASE WHEN p_direction = 'cotonou_to_lome' THEN 'Africa/Porto-Novo' ELSE 'Africa/Lome' END;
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

  SELECT count(*) INTO v_vehicles FROM vehicles WHERE status = 'active';

  SELECT count(*) INTO v_priv
  FROM bookings b
  WHERE b.direction = p_direction
    AND b.trip_date = p_trip_date
    AND b.formula = 'privatisation'
    AND b.status IN ('confirmed','payment_initiated','pending_payment');

  -- Places covoiturage = (véhicules restants après privatisations) * 3 sièges
  v_capacity := GREATEST(v_vehicles - v_priv, 0) * 3;

  SELECT COALESCE(SUM(passenger_count), 0) INTO v_seats_used
  FROM bookings b
  WHERE b.direction = p_direction
    AND b.trip_date = p_trip_date
    AND b.formula = 'covoiturage'
    AND b.status IN ('confirmed','payment_initiated','pending_payment');

  v_remaining := v_capacity - v_seats_used;

  IF p_formula = 'privatisation' THEN
    -- Disponibilité globale d'un véhicule pour privatisation
    IF v_vehicles - v_priv - CEIL(v_seats_used::numeric / 3)::int <= 0 THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'full', 'remaining', 0);
    END IF;
    RETURN jsonb_build_object('ok', true, 'remaining', GREATEST(v_remaining,0), 'capacity', v_capacity);
  END IF;

  -- Covoiturage
  IF v_remaining < COALESCE(p_passenger_count, 1) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'full', 'remaining', GREATEST(0, v_remaining), 'capacity', v_capacity);
  END IF;

  RETURN jsonb_build_object('ok', true, 'remaining', v_remaining, 'capacity', v_capacity);
END;
$function$;

-- 5. privatisation_availability : véhicules réservables + prix ---------------
CREATE OR REPLACE FUNCTION public.privatisation_availability(
  p_direction text,
  p_trip_date date
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_tz text;
  v_today date;
  v_vehicles int;
  v_priv int;
  v_seats_used int;
  v_waves int;
  v_free int;
  v_list jsonb;
  v_min_price int;
BEGIN
  IF p_direction NOT IN ('cotonou_to_lome','lome_to_cotonou') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_direction');
  END IF;

  v_tz := CASE WHEN p_direction = 'cotonou_to_lome' THEN 'Africa/Porto-Novo' ELSE 'Africa/Lome' END;
  v_today := (now() AT TIME ZONE v_tz)::date;
  IF p_trip_date < v_today THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'past_date');
  END IF;

  SELECT count(*) INTO v_vehicles FROM vehicles WHERE status = 'active';

  SELECT count(*) INTO v_priv
  FROM bookings b
  WHERE b.direction = p_direction AND b.trip_date = p_trip_date
    AND b.formula = 'privatisation'
    AND b.status IN ('confirmed','payment_initiated','pending_payment');

  SELECT COALESCE(SUM(passenger_count),0) INTO v_seats_used
  FROM bookings b
  WHERE b.direction = p_direction AND b.trip_date = p_trip_date
    AND b.formula = 'covoiturage'
    AND b.status IN ('confirmed','payment_initiated','pending_payment');

  v_waves := CEIL(v_seats_used::numeric / 3)::int;
  v_free := v_vehicles - v_priv - v_waves;

  -- Véhicules actifs non déjà réservés en privatisation ce jour/direction
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', v.id,
           'label', trim(v.make || ' ' || v.model),
           'price', v.privatisation_price
         ) ORDER BY v.privatisation_price), '[]'::jsonb),
         MIN(v.privatisation_price)
    INTO v_list, v_min_price
  FROM vehicles v
  WHERE v.status = 'active'
    AND NOT EXISTS (
      SELECT 1 FROM bookings b
      WHERE b.direction = p_direction AND b.trip_date = p_trip_date
        AND b.formula = 'privatisation'
        AND b.status IN ('confirmed','payment_initiated','pending_payment')
        AND b.vehicle_preference_id = v.id
    );

  RETURN jsonb_build_object(
    'ok', true,
    'vehicles_free', GREATEST(v_free, 0),
    'min_price', COALESCE(v_min_price, 40000),
    'vehicles', CASE WHEN v_free > 0 THEN v_list ELSE '[]'::jsonb END
  );
END;
$function$;

-- 6. check_privatisation_slot : garde-fou au moment de réserver --------------
CREATE OR REPLACE FUNCTION public.check_privatisation_slot(
  p_direction text,
  p_trip_date date,
  p_vehicle_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_tz text;
  v_today date;
  v_vehicles int;
  v_priv int;
  v_seats_used int;
BEGIN
  IF p_direction NOT IN ('cotonou_to_lome','lome_to_cotonou') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_direction');
  END IF;

  v_tz := CASE WHEN p_direction = 'cotonou_to_lome' THEN 'Africa/Porto-Novo' ELSE 'Africa/Lome' END;
  v_today := (now() AT TIME ZONE v_tz)::date;
  IF p_trip_date < v_today THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'past_date');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM vehicles WHERE id = p_vehicle_id AND status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'vehicle_unavailable');
  END IF;

  IF EXISTS (
    SELECT 1 FROM bookings b
    WHERE b.direction = p_direction AND b.trip_date = p_trip_date
      AND b.formula = 'privatisation'
      AND b.status IN ('confirmed','payment_initiated','pending_payment')
      AND b.vehicle_preference_id = p_vehicle_id
  ) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'vehicle_taken');
  END IF;

  SELECT count(*) INTO v_vehicles FROM vehicles WHERE status = 'active';
  SELECT count(*) INTO v_priv
  FROM bookings b
  WHERE b.direction = p_direction AND b.trip_date = p_trip_date
    AND b.formula = 'privatisation'
    AND b.status IN ('confirmed','payment_initiated','pending_payment');
  SELECT COALESCE(SUM(passenger_count),0) INTO v_seats_used
  FROM bookings b
  WHERE b.direction = p_direction AND b.trip_date = p_trip_date
    AND b.formula = 'covoiturage'
    AND b.status IN ('confirmed','payment_initiated','pending_payment');

  IF v_vehicles - v_priv - CEIL(v_seats_used::numeric / 3)::int <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'full');
  END IF;

  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- 7. admin_set_vehicle_price -------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_set_vehicle_price(
  p_vehicle_id uuid,
  p_price integer
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
    RAISE EXCEPTION 'Forbidden: caller is not an admin';
  END IF;
  IF p_price < 40000 THEN
    RAISE EXCEPTION 'price_below_minimum: minimum privatisation price is 40000';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM vehicles WHERE id = p_vehicle_id) THEN
    RAISE EXCEPTION 'Vehicle not found';
  END IF;

  UPDATE vehicles SET privatisation_price = p_price WHERE id = p_vehicle_id;

  INSERT INTO audit_logs (action, actor_id, target_type, target_id, detail)
  VALUES ('vehicle.price_set', auth.uid(), 'vehicle', p_vehicle_id,
          jsonb_build_object('price', p_price));
END;
$function$;

-- 8. admin_update_booking_pickup --------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_update_booking_pickup(
  p_booking_id uuid,
  p_city text,
  p_mode text,
  p_address text,
  p_lat double precision,
  p_lng double precision,
  p_maps_url text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
    RAISE EXCEPTION 'Forbidden: caller is not an admin';
  END IF;
  IF p_city IS NOT NULL AND p_city NOT IN ('cotonou','lome') THEN
    RAISE EXCEPTION 'invalid_city';
  END IF;
  IF p_mode IS NOT NULL AND p_mode NOT IN ('gps','manual') THEN
    RAISE EXCEPTION 'invalid_mode';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM bookings WHERE id = p_booking_id) THEN
    RAISE EXCEPTION 'Booking not found';
  END IF;

  UPDATE bookings SET
    pickup_city = p_city,
    pickup_mode = p_mode,
    pickup_address = p_address,
    pickup_lat = p_lat,
    pickup_lng = p_lng,
    pickup_maps_url = p_maps_url
  WHERE id = p_booking_id;

  INSERT INTO audit_logs (action, actor_id, target_type, target_id, detail)
  VALUES ('booking.pickup_updated', auth.uid(), 'booking', p_booking_id,
          jsonb_build_object('city', p_city, 'mode', p_mode, 'address', p_address));
END;
$function$;

-- 9. Droits d'exécution ------------------------------------------------------
REVOKE ALL ON FUNCTION public.check_trip_availability(text, date, integer, text, text) FROM public;
REVOKE ALL ON FUNCTION public.privatisation_availability(text, date) FROM public;
REVOKE ALL ON FUNCTION public.check_privatisation_slot(text, date, uuid) FROM public;
REVOKE ALL ON FUNCTION public.admin_set_vehicle_price(uuid, integer) FROM public;
REVOKE ALL ON FUNCTION public.admin_update_booking_pickup(uuid, text, text, text, double precision, double precision, text) FROM public;

GRANT EXECUTE ON FUNCTION public.check_trip_availability(text, date, integer, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.privatisation_availability(text, date) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_privatisation_slot(text, date, uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_vehicle_price(uuid, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_booking_pickup(uuid, text, text, text, double precision, double precision, text) TO authenticated;
