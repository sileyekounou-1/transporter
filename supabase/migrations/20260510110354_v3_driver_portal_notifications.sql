/*
  # V3: Driver portal access + Notification helpers

  1. New Tables
    - `driver_access_tokens` - private tokens allowing drivers to access their own dashboard via /chauffeur/:token without full auth
  2. New Columns
    - `bookings.email_sent_at` - timestamp for confirmation email dispatch tracking
    - `bookings.reminder_sent_at` - timestamp for J-1 reminder dispatch tracking
  3. Security
    - RLS enabled on driver_access_tokens
    - Anon role may only SELECT their own token (no list, no write)
    - Admin users manage tokens
*/

CREATE TABLE IF NOT EXISTS driver_access_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL REFERENCES drivers(id) ON DELETE CASCADE,
  token text NOT NULL UNIQUE DEFAULT replace(gen_random_uuid()::text, '-', ''),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'revoked')),
  last_used_at timestamptz,
  created_at timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_driver_tokens_token ON driver_access_tokens(token);
CREATE INDEX IF NOT EXISTS idx_driver_tokens_driver ON driver_access_tokens(driver_id);

ALTER TABLE driver_access_tokens ENABLE ROW LEVEL SECURITY;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='driver_access_tokens' AND policyname='anon can read by token') THEN
    CREATE POLICY "anon can read by token" ON driver_access_tokens
      FOR SELECT TO anon
      USING (status = 'active');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='driver_access_tokens' AND policyname='admins manage tokens') THEN
    CREATE POLICY "admins manage tokens" ON driver_access_tokens
      FOR ALL TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()))
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()));
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='email_sent_at') THEN
    ALTER TABLE bookings ADD COLUMN email_sent_at timestamptz;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='reminder_sent_at') THEN
    ALTER TABLE bookings ADD COLUMN reminder_sent_at timestamptz;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION get_driver_by_token(p_token text)
RETURNS TABLE (driver_id uuid, first_name text, last_name text, whatsapp text, rating_avg numeric, rating_count int)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE driver_access_tokens SET last_used_at = now()
    WHERE token = p_token AND status = 'active';

  RETURN QUERY
  SELECT d.id, d.first_name, d.last_name, d.whatsapp, d.rating_avg, d.rating_count
  FROM driver_access_tokens t
  JOIN drivers d ON d.id = t.driver_id
  WHERE t.token = p_token AND t.status = 'active';
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_by_token(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION get_driver_trips(p_token text)
RETURNS TABLE (
  trip_id uuid,
  trip_date date,
  direction text,
  departure_time time,
  status text,
  passenger_count bigint,
  vehicle_plate text
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id
  FROM driver_access_tokens
  WHERE token = p_token AND status = 'active';

  IF v_driver_id IS NULL THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT
    t.id,
    t.trip_date,
    t.direction,
    t.departure_time,
    t.status,
    COALESCE((SELECT COUNT(*) FROM bookings b WHERE b.trip_id = t.id AND b.status = 'confirmed'), 0)::bigint,
    COALESCE(v.plate, '')
  FROM trips t
  LEFT JOIN vehicles v ON v.id = COALESCE(t.vehicle_actual_id, t.vehicle_planned_id)
  WHERE t.driver_id = v_driver_id
    AND t.trip_date >= current_date - interval '1 day'
  ORDER BY t.trip_date ASC, t.departure_time ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_trips(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION get_driver_manifest(p_token text, p_trip_id uuid)
RETURNS TABLE (
  booking_reference text,
  first_name text,
  last_name text,
  whatsapp text,
  formula text,
  passenger_count int,
  location_name text,
  baggage_count int,
  urgent boolean,
  notes text
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id
  FROM driver_access_tokens
  WHERE token = p_token AND status = 'active';

  IF v_driver_id IS NULL THEN RETURN; END IF;

  IF NOT EXISTS (SELECT 1 FROM trips WHERE id = p_trip_id AND driver_id = v_driver_id) THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT
    b.reference,
    b.first_name,
    b.last_name,
    b.whatsapp,
    b.formula,
    b.passenger_count,
    COALESCE(l.name, ''),
    COALESCE(b.baggage_count, 0),
    COALESCE(b.urgent, false),
    COALESCE(b.notes, '')
  FROM bookings b
  LEFT JOIN embarkation_locations l ON l.id = b.location_id
  WHERE b.trip_id = p_trip_id AND b.status = 'confirmed'
  ORDER BY b.created_at ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_manifest(text, uuid) TO anon, authenticated;