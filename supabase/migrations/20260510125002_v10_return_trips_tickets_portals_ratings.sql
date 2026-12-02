/*
  # V10: Return trips, ticket validity, driver features, admin features, ratings moderation, agent/partner portals

  Adds support for aller-retour bookings, QR ticket scanning with validity timestamps,
  driver GPS/earnings/signatures, public reviews moderation, and agent+partner portals.
*/

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='linked_booking_id') THEN
    ALTER TABLE bookings ADD COLUMN linked_booking_id uuid REFERENCES bookings(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='luggage_weight_kg') THEN
    ALTER TABLE bookings ADD COLUMN luggage_weight_kg numeric DEFAULT 0;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='departure_time_override') THEN
    ALTER TABLE bookings ADD COLUMN departure_time_override time;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='ticket_valid_from') THEN
    ALTER TABLE bookings ADD COLUMN ticket_valid_from timestamptz;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='ticket_valid_until') THEN
    ALTER TABLE bookings ADD COLUMN ticket_valid_until timestamptz;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='ticket_used_at') THEN
    ALTER TABLE bookings ADD COLUMN ticket_used_at timestamptz;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='ticket_scanned_by') THEN
    ALTER TABLE bookings ADD COLUMN ticket_scanned_by uuid REFERENCES drivers(id);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='group_size') THEN
    ALTER TABLE bookings ADD COLUMN group_size int DEFAULT 1;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='partner_id') THEN
    ALTER TABLE bookings ADD COLUMN partner_id uuid REFERENCES accommodation_partners(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='agent_code') THEN
    ALTER TABLE bookings ADD COLUMN agent_code text DEFAULT '';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='commission_amount') THEN
    ALTER TABLE bookings ADD COLUMN commission_amount int DEFAULT 0;
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='ratings' AND column_name='moderation_status') THEN
    ALTER TABLE ratings ADD COLUMN moderation_status text DEFAULT 'pending' CHECK (moderation_status IN ('pending','approved','rejected','flagged'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='ratings' AND column_name='is_public') THEN
    ALTER TABLE ratings ADD COLUMN is_public boolean DEFAULT false;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='ratings' AND column_name='moderated_at') THEN
    ALTER TABLE ratings ADD COLUMN moderated_at timestamptz;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='ratings' AND column_name='moderated_by') THEN
    ALTER TABLE ratings ADD COLUMN moderated_by uuid REFERENCES auth.users(id);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='ratings' AND column_name='flag_count') THEN
    ALTER TABLE ratings ADD COLUMN flag_count int DEFAULT 0;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='ratings' AND column_name='sentiment') THEN
    ALTER TABLE ratings ADD COLUMN sentiment text DEFAULT '' CHECK (sentiment IN ('','positive','neutral','negative'));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS booking_passengers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id uuid NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  first_name text NOT NULL DEFAULT '',
  last_name text NOT NULL DEFAULT '',
  nationality text DEFAULT '',
  id_number text DEFAULT '',
  seat_label text DEFAULT '',
  created_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_booking_passengers_booking ON booking_passengers(booking_id);
ALTER TABLE booking_passengers ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='booking_passengers' AND policyname='anon insert passengers') THEN
    CREATE POLICY "anon insert passengers" ON booking_passengers FOR INSERT TO anon, authenticated WITH CHECK (true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='booking_passengers' AND policyname='anon reads passengers') THEN
    CREATE POLICY "anon reads passengers" ON booking_passengers FOR SELECT TO anon, authenticated USING (true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='booking_passengers' AND policyname='admins update passengers') THEN
    CREATE POLICY "admins update passengers" ON booking_passengers FOR UPDATE TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()))
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS driver_locations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL REFERENCES drivers(id) ON DELETE CASCADE,
  trip_id uuid REFERENCES trips(id) ON DELETE SET NULL,
  lat numeric NOT NULL,
  lng numeric NOT NULL,
  accuracy numeric DEFAULT 0,
  speed numeric DEFAULT 0,
  heading numeric DEFAULT 0,
  recorded_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_driver_locations_driver_time ON driver_locations(driver_id, recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_driver_locations_trip ON driver_locations(trip_id);
ALTER TABLE driver_locations ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='driver_locations' AND policyname='admins read locations') THEN
    CREATE POLICY "admins read locations" ON driver_locations FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS driver_earnings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL REFERENCES drivers(id) ON DELETE CASCADE,
  trip_id uuid REFERENCES trips(id) ON DELETE SET NULL,
  amount int NOT NULL DEFAULT 0,
  currency text DEFAULT 'XOF',
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','paid','cancelled')),
  paid_at timestamptz,
  note text DEFAULT '',
  created_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_driver_earnings_driver ON driver_earnings(driver_id, created_at DESC);
ALTER TABLE driver_earnings ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='driver_earnings' AND policyname='admins select earnings') THEN
    CREATE POLICY "admins select earnings" ON driver_earnings FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='driver_earnings' AND policyname='admins insert earnings') THEN
    CREATE POLICY "admins insert earnings" ON driver_earnings FOR INSERT TO authenticated
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='driver_earnings' AND policyname='admins update earnings') THEN
    CREATE POLICY "admins update earnings" ON driver_earnings FOR UPDATE TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()))
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS trip_signatures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
  driver_id uuid REFERENCES drivers(id),
  signature_data text NOT NULL DEFAULT '',
  signed_at timestamptz DEFAULT now()
);
ALTER TABLE trip_signatures ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='trip_signatures' AND policyname='admins read signatures') THEN
    CREATE POLICY "admins read signatures" ON trip_signatures FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS review_photos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  rating_id uuid NOT NULL REFERENCES ratings(id) ON DELETE CASCADE,
  url text NOT NULL,
  created_at timestamptz DEFAULT now()
);
ALTER TABLE review_photos ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='review_photos' AND policyname='anon inserts review photos') THEN
    CREATE POLICY "anon inserts review photos" ON review_photos FOR INSERT TO anon, authenticated WITH CHECK (true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='review_photos' AND policyname='anyone reads review photos') THEN
    CREATE POLICY "anyone reads review photos" ON review_photos FOR SELECT TO anon, authenticated USING (true);
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS review_responses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  rating_id uuid NOT NULL REFERENCES ratings(id) ON DELETE CASCADE,
  author_type text NOT NULL DEFAULT 'admin' CHECK (author_type IN ('admin','driver')),
  author_id uuid,
  body text NOT NULL DEFAULT '',
  created_at timestamptz DEFAULT now()
);
ALTER TABLE review_responses ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='review_responses' AND policyname='anyone reads responses') THEN
    CREATE POLICY "anyone reads responses" ON review_responses FOR SELECT TO anon, authenticated USING (true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='review_responses' AND policyname='admins write responses') THEN
    CREATE POLICY "admins write responses" ON review_responses FOR INSERT TO authenticated
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS review_flags (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  rating_id uuid NOT NULL REFERENCES ratings(id) ON DELETE CASCADE,
  reason text NOT NULL DEFAULT '',
  reporter text DEFAULT '',
  created_at timestamptz DEFAULT now()
);
ALTER TABLE review_flags ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='review_flags' AND policyname='anon flags review') THEN
    CREATE POLICY "anon flags review" ON review_flags FOR INSERT TO anon, authenticated WITH CHECK (true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='review_flags' AND policyname='admins read flags') THEN
    CREATE POLICY "admins read flags" ON review_flags FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS agent_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text UNIQUE NOT NULL,
  name text NOT NULL,
  whatsapp text DEFAULT '',
  email text DEFAULT '',
  commission_pct numeric DEFAULT 5,
  access_token text NOT NULL UNIQUE DEFAULT replace(gen_random_uuid()::text, '-', ''),
  is_active boolean DEFAULT true,
  created_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_agent_token ON agent_profiles(access_token);
ALTER TABLE agent_profiles ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='agent_profiles' AND policyname='admins select agents') THEN
    CREATE POLICY "admins select agents" ON agent_profiles FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='agent_profiles' AND policyname='admins insert agents') THEN
    CREATE POLICY "admins insert agents" ON agent_profiles FOR INSERT TO authenticated
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='agent_profiles' AND policyname='admins update agents') THEN
    CREATE POLICY "admins update agents" ON agent_profiles FOR UPDATE TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()))
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS partner_users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id uuid NOT NULL REFERENCES accommodation_partners(id) ON DELETE CASCADE,
  name text NOT NULL DEFAULT '',
  email text DEFAULT '',
  access_token text NOT NULL UNIQUE DEFAULT replace(gen_random_uuid()::text, '-', ''),
  is_active boolean DEFAULT true,
  created_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_partner_user_token ON partner_users(access_token);
ALTER TABLE partner_users ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='partner_users' AND policyname='admins select partner users') THEN
    CREATE POLICY "admins select partner users" ON partner_users FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='partner_users' AND policyname='admins insert partner users') THEN
    CREATE POLICY "admins insert partner users" ON partner_users FOR INSERT TO authenticated
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='partner_users' AND policyname='admins update partner users') THEN
    CREATE POLICY "admins update partner users" ON partner_users FOR UPDATE TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()))
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS partner_payouts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id uuid NOT NULL REFERENCES accommodation_partners(id) ON DELETE CASCADE,
  period_start date NOT NULL,
  period_end date NOT NULL,
  bookings_count int DEFAULT 0,
  gross_amount int DEFAULT 0,
  commission_amount int DEFAULT 0,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','paid','cancelled')),
  paid_at timestamptz,
  note text DEFAULT '',
  created_at timestamptz DEFAULT now()
);
ALTER TABLE partner_payouts ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='partner_payouts' AND policyname='admins select payouts') THEN
    CREATE POLICY "admins select payouts" ON partner_payouts FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='partner_payouts' AND policyname='admins insert payouts') THEN
    CREATE POLICY "admins insert payouts" ON partner_payouts FOR INSERT TO authenticated
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='partner_payouts' AND policyname='admins update payouts') THEN
    CREATE POLICY "admins update payouts" ON partner_payouts FOR UPDATE TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()))
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS partner_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id uuid NOT NULL REFERENCES accommodation_partners(id) ON DELETE CASCADE,
  kind text NOT NULL DEFAULT 'other',
  label text DEFAULT '',
  url text NOT NULL,
  expires_at date,
  created_at timestamptz DEFAULT now()
);
ALTER TABLE partner_documents ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='partner_documents' AND policyname='admins select partner docs') THEN
    CREATE POLICY "admins select partner docs" ON partner_documents FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='partner_documents' AND policyname='admins insert partner docs') THEN
    CREATE POLICY "admins insert partner docs" ON partner_documents FOR INSERT TO authenticated
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS compliance_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  period_start date NOT NULL,
  period_end date NOT NULL,
  kind text NOT NULL DEFAULT 'monthly',
  data jsonb NOT NULL DEFAULT '{}'::jsonb,
  generated_by uuid REFERENCES auth.users(id),
  created_at timestamptz DEFAULT now()
);
ALTER TABLE compliance_reports ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='compliance_reports' AND policyname='admins select compliance') THEN
    CREATE POLICY "admins select compliance" ON compliance_reports FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='compliance_reports' AND policyname='admins insert compliance') THEN
    CREATE POLICY "admins insert compliance" ON compliance_reports FOR INSERT TO authenticated
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION driver_scan_ticket(p_token text, p_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_driver_id uuid; v_booking record;
BEGIN
  SELECT driver_id INTO v_driver_id FROM driver_access_tokens
    WHERE token = p_token AND status = 'active';
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  SELECT b.* INTO v_booking FROM bookings b WHERE b.reference = p_reference LIMIT 1;
  IF v_booking.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  IF v_booking.status NOT IN ('confirmed','completed') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_confirmed', 'status', v_booking.status);
  END IF;
  IF v_booking.ticket_valid_until IS NOT NULL AND v_booking.ticket_valid_until < now() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'expired');
  END IF;
  IF v_booking.ticket_used_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'already_used', 'used_at', v_booking.ticket_used_at);
  END IF;
  UPDATE bookings SET
    ticket_used_at = now(),
    ticket_scanned_by = v_driver_id,
    check_in_at = COALESCE(check_in_at, now()),
    updated_at = now()
  WHERE id = v_booking.id;
  RETURN jsonb_build_object('ok', true,
    'booking', jsonb_build_object(
      'reference', v_booking.reference,
      'first_name', v_booking.first_name,
      'last_name', v_booking.last_name,
      'passenger_count', v_booking.passenger_count,
      'formula', v_booking.formula
    ));
END;
$$;
GRANT EXECUTE ON FUNCTION driver_scan_ticket(text,text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION driver_push_location(p_token text, p_trip_id uuid, p_lat numeric, p_lng numeric, p_accuracy numeric, p_speed numeric, p_heading numeric)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_driver_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id FROM driver_access_tokens
    WHERE token = p_token AND status = 'active';
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  INSERT INTO driver_locations(driver_id, trip_id, lat, lng, accuracy, speed, heading)
    VALUES (v_driver_id, p_trip_id, p_lat, p_lng, COALESCE(p_accuracy,0), COALESCE(p_speed,0), COALESCE(p_heading,0));
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION driver_push_location(text,uuid,numeric,numeric,numeric,numeric,numeric) TO anon, authenticated;

CREATE OR REPLACE FUNCTION driver_sign_manifest(p_token text, p_trip_id uuid, p_signature text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_driver_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id FROM driver_access_tokens
    WHERE token = p_token AND status = 'active';
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  INSERT INTO trip_signatures(trip_id, driver_id, signature_data)
    VALUES (p_trip_id, v_driver_id, COALESCE(p_signature,''));
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION driver_sign_manifest(text,uuid,text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION driver_earnings_summary(p_token text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_driver_id uuid; v_data jsonb;
BEGIN
  SELECT driver_id INTO v_driver_id FROM driver_access_tokens
    WHERE token = p_token AND status = 'active';
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  SELECT jsonb_build_object(
    'ok', true,
    'total_pending', COALESCE(SUM(CASE WHEN status='pending' THEN amount ELSE 0 END),0),
    'total_paid', COALESCE(SUM(CASE WHEN status='paid' THEN amount ELSE 0 END),0),
    'this_month', COALESCE(SUM(CASE WHEN created_at >= date_trunc('month', now()) THEN amount ELSE 0 END),0),
    'items', COALESCE(jsonb_agg(jsonb_build_object(
      'id', id, 'amount', amount, 'status', status, 'created_at', created_at, 'paid_at', paid_at, 'note', note
    ) ORDER BY created_at DESC) FILTER (WHERE id IS NOT NULL), '[]'::jsonb)
  ) INTO v_data
  FROM driver_earnings
  WHERE driver_id = v_driver_id;
  RETURN v_data;
END;
$$;
GRANT EXECUTE ON FUNCTION driver_earnings_summary(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION moderate_review(p_rating_id uuid, p_status text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF p_status NOT IN ('approved','rejected','flagged','pending') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_status');
  END IF;
  UPDATE ratings SET
    moderation_status = p_status,
    is_public = (p_status = 'approved'),
    moderated_at = now(),
    moderated_by = auth.uid()
  WHERE id = p_rating_id;
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION moderate_review(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION flag_review(p_rating_id uuid, p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO review_flags(rating_id, reason) VALUES (p_rating_id, COALESCE(p_reason,''));
  UPDATE ratings SET flag_count = COALESCE(flag_count,0) + 1 WHERE id = p_rating_id;
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION flag_review(uuid,text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public_reviews(p_limit int DEFAULT 20)
RETURNS TABLE (
  id uuid, driver_rating int, service_rating int, punctuality int, comfort int,
  comment text, created_at timestamptz, driver_first_name text, driver_last_name text, response text
)
LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT r.id, r.driver_rating, r.service_rating, r.punctuality, r.comfort,
         r.comment, r.created_at, COALESCE(d.first_name,''), COALESCE(d.last_name,''),
         COALESCE((SELECT body FROM review_responses rr WHERE rr.rating_id = r.id ORDER BY rr.created_at DESC LIMIT 1), '')
  FROM ratings r
  LEFT JOIN drivers d ON d.id = r.driver_id
  WHERE r.is_public = true AND r.moderation_status = 'approved'
  ORDER BY r.created_at DESC
  LIMIT COALESCE(p_limit, 20);
$$;
GRANT EXECUTE ON FUNCTION public_reviews(int) TO anon, authenticated;

CREATE OR REPLACE FUNCTION agent_stats(p_token text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_agent record; v_data jsonb;
BEGIN
  SELECT * INTO v_agent FROM agent_profiles WHERE access_token = p_token AND is_active = true;
  IF v_agent.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  SELECT jsonb_build_object(
    'ok', true,
    'agent', jsonb_build_object('name', v_agent.name, 'code', v_agent.code, 'commission_pct', v_agent.commission_pct),
    'count', COUNT(*),
    'confirmed', COUNT(*) FILTER (WHERE status='confirmed'),
    'completed', COUNT(*) FILTER (WHERE status='completed'),
    'gross', COALESCE(SUM(amount) FILTER (WHERE status IN ('confirmed','completed')), 0),
    'commission', COALESCE(SUM(commission_amount) FILTER (WHERE status IN ('confirmed','completed')), 0),
    'items', COALESCE(jsonb_agg(jsonb_build_object(
      'reference', reference, 'status', status, 'amount', amount, 'trip_date', trip_date,
      'direction', direction, 'created_at', created_at, 'commission_amount', commission_amount
    ) ORDER BY created_at DESC) FILTER (WHERE id IS NOT NULL), '[]'::jsonb)
  ) INTO v_data
  FROM bookings WHERE agent_code = v_agent.code;
  RETURN v_data;
END;
$$;
GRANT EXECUTE ON FUNCTION agent_stats(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION partner_stats(p_token text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_partner_id uuid; v_data jsonb;
BEGIN
  SELECT partner_id INTO v_partner_id FROM partner_users WHERE access_token = p_token AND is_active = true;
  IF v_partner_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  SELECT jsonb_build_object(
    'ok', true,
    'partner', (SELECT jsonb_build_object('name', name, 'city', city, 'commission_pct', commission_pct) FROM accommodation_partners WHERE id = v_partner_id),
    'count', COUNT(b.*),
    'gross', COALESCE(SUM(b.amount),0),
    'commission', COALESCE(SUM(b.commission_amount),0),
    'payouts', COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'period_start', period_start, 'period_end', period_end, 'commission_amount', commission_amount, 'status', status, 'paid_at', paid_at
    ) ORDER BY period_end DESC) FROM partner_payouts WHERE partner_id = v_partner_id), '[]'::jsonb),
    'documents', COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'kind', kind, 'label', label, 'url', url, 'expires_at', expires_at
    )) FROM partner_documents WHERE partner_id = v_partner_id), '[]'::jsonb)
  ) INTO v_data
  FROM bookings b WHERE b.partner_id = v_partner_id;
  RETURN v_data;
END;
$$;
GRANT EXECUTE ON FUNCTION partner_stats(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION admin_bulk_update_bookings(p_ids uuid[], p_status text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_count int;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF p_status NOT IN ('confirmed','cancelled','completed','no_show','expired') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_status');
  END IF;
  UPDATE bookings SET status = p_status, updated_at = now() WHERE id = ANY(p_ids);
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN jsonb_build_object('ok', true, 'count', v_count);
END;
$$;
GRANT EXECUTE ON FUNCTION admin_bulk_update_bookings(uuid[],text) TO authenticated;

CREATE OR REPLACE FUNCTION admin_revenue_breakdown(p_from date, p_to date)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object(
    'by_formula', (SELECT jsonb_object_agg(formula, total) FROM (
      SELECT formula, SUM(amount) AS total FROM bookings
      WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to
      GROUP BY formula
    ) x),
    'by_direction', (SELECT jsonb_object_agg(direction, total) FROM (
      SELECT direction, SUM(amount) AS total FROM bookings
      WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to
      GROUP BY direction
    ) x),
    'by_day', (SELECT jsonb_agg(jsonb_build_object('day', d, 'total', total) ORDER BY d) FROM (
      SELECT trip_date AS d, SUM(amount) AS total FROM bookings
      WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to
      GROUP BY trip_date
    ) x)
  )
$$;
GRANT EXECUTE ON FUNCTION admin_revenue_breakdown(date,date) TO authenticated;

CREATE OR REPLACE FUNCTION admin_compute_partner_commissions(p_from date, p_to date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_count int;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  INSERT INTO partner_payouts(partner_id, period_start, period_end, bookings_count, gross_amount, commission_amount, status)
  SELECT
    b.partner_id, p_from, p_to,
    COUNT(*), SUM(b.amount),
    (SUM(b.amount * COALESCE(p.commission_pct,0) / 100))::int,
    'pending'
  FROM bookings b
  JOIN accommodation_partners p ON p.id = b.partner_id
  WHERE b.partner_id IS NOT NULL
    AND b.status IN ('confirmed','completed')
    AND b.trip_date BETWEEN p_from AND p_to
  GROUP BY b.partner_id;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN jsonb_build_object('ok', true, 'payouts_created', v_count);
END;
$$;
GRANT EXECUTE ON FUNCTION admin_compute_partner_commissions(date,date) TO authenticated;

CREATE OR REPLACE FUNCTION admin_compliance_report(p_from date, p_to date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_data jsonb;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  SELECT jsonb_build_object(
    'period_start', p_from, 'period_end', p_to,
    'bookings_total', (SELECT COUNT(*) FROM bookings WHERE trip_date BETWEEN p_from AND p_to),
    'bookings_confirmed', (SELECT COUNT(*) FROM bookings WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to),
    'incidents', (SELECT COUNT(*) FROM driver_incidents WHERE reported_at BETWEEN p_from AND p_to + 1),
    'audit_events', (SELECT COUNT(*) FROM audit_logs WHERE created_at BETWEEN p_from AND p_to + 1),
    'revenue', (SELECT COALESCE(SUM(amount),0) FROM bookings WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to),
    'ratings_pending_moderation', (SELECT COUNT(*) FROM ratings WHERE moderation_status = 'pending'),
    'yellow_card_missing', (SELECT COUNT(*) FROM bookings WHERE has_yellow_card = false AND status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to)
  ) INTO v_data;
  INSERT INTO compliance_reports(period_start, period_end, kind, data, generated_by)
    VALUES (p_from, p_to, 'custom', v_data, auth.uid());
  RETURN v_data;
END;
$$;
GRANT EXECUTE ON FUNCTION admin_compliance_report(date,date) TO authenticated;

CREATE OR REPLACE FUNCTION get_trip_live_stats(p_trip_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object(
    'total', COUNT(*),
    'confirmed', COUNT(*) FILTER (WHERE status='confirmed'),
    'checked_in', COUNT(*) FILTER (WHERE ticket_used_at IS NOT NULL),
    'scanned', COUNT(*) FILTER (WHERE ticket_scanned_by IS NOT NULL)
  ) FROM bookings WHERE trip_id = p_trip_id;
$$;
GRANT EXECUTE ON FUNCTION get_trip_live_stats(uuid) TO anon, authenticated;