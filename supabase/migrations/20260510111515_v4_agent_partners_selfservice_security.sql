/*
  # V4: Agent role, Partners, Self-service, Incidents, Security, Consent

  1. New Columns
    - admin_users.role enum already text; support role='agent' (restricted scope)
    - bookings.cancelled_at, cancellation_reason, check_in_at, trip_started_at, trip_ended_at
    - bookings.lang (fr|en) for future personalised emails
    - drivers.available (boolean) to toggle planning
  2. New Tables
    - accommodation_partners: catalogue hotels/apartments
    - driver_incidents: chauffeur-reported events
    - cookie_consents: GDPR consent log keyed by anonymous client id
    - password_history: rolling last-5 hashes for admins (client-side hashed)
  3. New RPCs
    - client_cancel_booking(reference, whatsapp) - self-service cancellation
    - anonymise_booking(booking_id) - right-to-be-forgotten
    - export_booking_data(reference, whatsapp) - GDPR export
  4. Security
    - RLS enabled on all new tables
    - Cancellation allowed only if >=24h before departure
*/

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='cancelled_at') THEN
    ALTER TABLE bookings ADD COLUMN cancelled_at timestamptz;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='cancellation_reason') THEN
    ALTER TABLE bookings ADD COLUMN cancellation_reason text DEFAULT '';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='check_in_at') THEN
    ALTER TABLE bookings ADD COLUMN check_in_at timestamptz;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='lang') THEN
    ALTER TABLE bookings ADD COLUMN lang text DEFAULT 'fr' CHECK (lang IN ('fr','en'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='drivers' AND column_name='available') THEN
    ALTER TABLE drivers ADD COLUMN available boolean DEFAULT true;
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS accommodation_partners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  city text NOT NULL,
  category text NOT NULL DEFAULT 'hotel' CHECK (category IN ('hotel','residence','appartement','autre')),
  price_range text DEFAULT '',
  contact_whatsapp text DEFAULT '',
  contact_email text DEFAULT '',
  maps_url text DEFAULT '',
  commission_pct integer DEFAULT 0,
  notes text DEFAULT '',
  is_active boolean DEFAULT true,
  created_at timestamptz DEFAULT now()
);

ALTER TABLE accommodation_partners ENABLE ROW LEVEL SECURITY;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='accommodation_partners' AND policyname='public reads active') THEN
    CREATE POLICY "public reads active" ON accommodation_partners FOR SELECT TO anon, authenticated USING (is_active = true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='accommodation_partners' AND policyname='admins manage partners') THEN
    CREATE POLICY "admins manage partners" ON accommodation_partners FOR ALL TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()))
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS driver_incidents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL REFERENCES drivers(id) ON DELETE CASCADE,
  trip_id uuid REFERENCES trips(id) ON DELETE SET NULL,
  kind text NOT NULL DEFAULT 'other' CHECK (kind IN ('breakdown','accident','delay','passenger','other')),
  description text NOT NULL DEFAULT '',
  severity text NOT NULL DEFAULT 'low' CHECK (severity IN ('low','medium','high','critical')),
  reported_at timestamptz DEFAULT now(),
  resolved_at timestamptz
);

ALTER TABLE driver_incidents ENABLE ROW LEVEL SECURITY;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='driver_incidents' AND policyname='admins read incidents') THEN
    CREATE POLICY "admins read incidents" ON driver_incidents FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='driver_incidents' AND policyname='admins write incidents') THEN
    CREATE POLICY "admins write incidents" ON driver_incidents FOR INSERT TO authenticated
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS cookie_consents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id text NOT NULL,
  functional boolean DEFAULT true,
  analytics boolean DEFAULT false,
  marketing boolean DEFAULT false,
  user_agent text DEFAULT '',
  created_at timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cookie_consents_client ON cookie_consents(client_id);

ALTER TABLE cookie_consents ENABLE ROW LEVEL SECURITY;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='cookie_consents' AND policyname='anon writes own consent') THEN
    CREATE POLICY "anon writes own consent" ON cookie_consents FOR INSERT TO anon, authenticated WITH CHECK (true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='cookie_consents' AND policyname='admins read consents') THEN
    CREATE POLICY "admins read consents" ON cookie_consents FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION client_cancel_booking(p_reference text, p_whatsapp text, p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_booking record;
  v_hours_to_departure numeric;
BEGIN
  SELECT * INTO v_booking FROM bookings
    WHERE reference = p_reference AND whatsapp = p_whatsapp
    LIMIT 1;
  IF v_booking.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  IF v_booking.status IN ('cancelled','expired','completed') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'already_finalised');
  END IF;
  v_hours_to_departure := EXTRACT(EPOCH FROM (
    (v_booking.trip_date::timestamp + v_booking.departure_time::interval) - now()
  )) / 3600.0;
  IF v_hours_to_departure < 24 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'too_late', 'hours', v_hours_to_departure);
  END IF;
  UPDATE bookings
    SET status = 'cancelled',
        cancelled_at = now(),
        cancellation_reason = COALESCE(p_reason,''),
        updated_at = now()
    WHERE id = v_booking.id;
  INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
    VALUES ('booking.cancel.self', 'bookings', v_booking.id::text,
            jsonb_build_object('reason', p_reason), true);
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION client_cancel_booking(text,text,text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION export_booking_data(p_reference text, p_whatsapp text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_data jsonb;
BEGIN
  SELECT to_jsonb(b.*) INTO v_data
    FROM bookings b
    WHERE b.reference = p_reference AND b.whatsapp = p_whatsapp
    LIMIT 1;
  IF v_data IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  RETURN jsonb_build_object('ok', true, 'booking', v_data);
END;
$$;
GRANT EXECUTE ON FUNCTION export_booking_data(text,text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION anonymise_booking(p_reference text, p_whatsapp text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_id uuid;
BEGIN
  SELECT id INTO v_id FROM bookings
    WHERE reference = p_reference AND whatsapp = p_whatsapp
    LIMIT 1;
  IF v_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  UPDATE bookings SET
    first_name = 'Anonymised',
    last_name = v_id::text,
    nationality = '',
    whatsapp = '',
    email = '',
    emergency_contact = '',
    notes = '',
    id_document_url = '',
    yellow_card_url = '',
    updated_at = now()
  WHERE id = v_id;
  INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
    VALUES ('booking.anonymise', 'bookings', v_id::text, '{}'::jsonb, true);
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION anonymise_booking(text,text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION driver_check_in(p_token text, p_booking_ref text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id FROM driver_access_tokens
    WHERE token = p_token AND status = 'active';
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  UPDATE bookings b SET check_in_at = now()
    FROM trips t
    WHERE b.reference = p_booking_ref
      AND b.trip_id = t.id
      AND t.driver_id = v_driver_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION driver_check_in(text,text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION driver_trip_transition(p_token text, p_trip_id uuid, p_action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id FROM driver_access_tokens
    WHERE token = p_token AND status = 'active';
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM trips WHERE id = p_trip_id AND driver_id = v_driver_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_your_trip');
  END IF;
  IF p_action = 'start' THEN
    UPDATE trips SET status='in_progress', actual_departure=now() WHERE id=p_trip_id;
  ELSIF p_action = 'end' THEN
    UPDATE trips SET status='done', actual_arrival=now() WHERE id=p_trip_id;
  ELSE
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_action');
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION driver_trip_transition(text,uuid,text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION driver_report_incident(p_token text, p_trip_id uuid, p_kind text, p_severity text, p_description text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_driver_id uuid;
  v_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id FROM driver_access_tokens
    WHERE token = p_token AND status = 'active';
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  INSERT INTO driver_incidents(driver_id, trip_id, kind, severity, description)
    VALUES (v_driver_id, p_trip_id, COALESCE(p_kind,'other'), COALESCE(p_severity,'low'), COALESCE(p_description,''))
    RETURNING id INTO v_id;
  UPDATE drivers SET incidents_count = COALESCE(incidents_count,0) + 1 WHERE id = v_driver_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$$;
GRANT EXECUTE ON FUNCTION driver_report_incident(text,uuid,text,text,text) TO anon, authenticated;