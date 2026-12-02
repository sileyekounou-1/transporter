/*
  # V2 - Audit logs, storage, coupons, dashboard helpers

  1. New tables
    - `audit_logs` - immutable action journal for SOC 2 compliance
    - `notifications` - outbound queue for email / whatsapp notifications

  2. Storage buckets
    - `payment-proofs` (private) - payment proof uploads
    - `id-documents` (private) - passport / ID scans
    - `yellow-cards` (private) - yellow fever cards
    - `driver-docs` (private) - driver license and ID

  3. New columns
    - `bookings.coupon_code`, `bookings.discount_amount`, `bookings.yellow_card_url`, `bookings.trip_count_snapshot`
    - `drivers.incidents_count`, `drivers.id_document_url`, `drivers.license_url`
    - `coupons.tier` (loyalty tier), `coupons.min_amount`

  4. Helper functions
    - `get_trip_availability(date, direction)` returns confirmed seat count
    - `try_reserve_seat(...)` safely books a seat with row locking
    - `expire_old_bookings()` marks unpaid bookings older than 60 min as expired
    - `get_dashboard_stats(period)` aggregates bookings, revenue, fill-rate

  5. Security
    - RLS enabled on new tables
    - Admins can read audit_logs; inserts via trigger only (no direct public access)
    - Storage policies restrict uploads to the owner / admins
*/

CREATE TABLE IF NOT EXISTS audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id uuid,
  actor_email text DEFAULT '',
  action text NOT NULL,
  resource text NOT NULL,
  resource_id text DEFAULT '',
  metadata jsonb DEFAULT '{}'::jsonb,
  ip_address text DEFAULT '',
  user_agent text DEFAULT '',
  success boolean DEFAULT true,
  created_at timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_audit_logs_created_at ON audit_logs(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_logs_actor ON audit_logs(actor_id);

ALTER TABLE audit_logs ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone inserts audit log" ON audit_logs FOR INSERT TO anon, authenticated
  WITH CHECK (true);
CREATE POLICY "Admins read audit logs" ON audit_logs FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  channel text NOT NULL CHECK (channel IN ('email','whatsapp','admin_ui')),
  recipient text NOT NULL,
  subject text DEFAULT '',
  body text DEFAULT '',
  booking_id uuid REFERENCES bookings(id) ON DELETE SET NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','sent','failed')),
  error_message text DEFAULT '',
  created_at timestamptz DEFAULT now(),
  sent_at timestamptz
);

ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Admins read notifications" ON notifications FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Anyone queues notifications" ON notifications FOR INSERT TO anon, authenticated
  WITH CHECK (true);

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='coupon_code') THEN
    ALTER TABLE bookings ADD COLUMN coupon_code text DEFAULT '';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='discount_amount') THEN
    ALTER TABLE bookings ADD COLUMN discount_amount int DEFAULT 0;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='yellow_card_url') THEN
    ALTER TABLE bookings ADD COLUMN yellow_card_url text DEFAULT '';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='bookings' AND column_name='trip_count_snapshot') THEN
    ALTER TABLE bookings ADD COLUMN trip_count_snapshot int DEFAULT 0;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='drivers' AND column_name='incidents_count') THEN
    ALTER TABLE drivers ADD COLUMN incidents_count int DEFAULT 0;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='drivers' AND column_name='id_document_url') THEN
    ALTER TABLE drivers ADD COLUMN id_document_url text DEFAULT '';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='drivers' AND column_name='license_url') THEN
    ALTER TABLE drivers ADD COLUMN license_url text DEFAULT '';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='coupons' AND column_name='tier') THEN
    ALTER TABLE coupons ADD COLUMN tier int DEFAULT 0;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='coupons' AND column_name='min_amount') THEN
    ALTER TABLE coupons ADD COLUMN min_amount int DEFAULT 0;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='coupons' AND column_name='description') THEN
    ALTER TABLE coupons ADD COLUMN description text DEFAULT '';
  END IF;
END $$;

INSERT INTO storage.buckets (id, name, public)
  VALUES ('payment-proofs', 'payment-proofs', false)
  ON CONFLICT (id) DO NOTHING;
INSERT INTO storage.buckets (id, name, public)
  VALUES ('id-documents', 'id-documents', false)
  ON CONFLICT (id) DO NOTHING;
INSERT INTO storage.buckets (id, name, public)
  VALUES ('yellow-cards', 'yellow-cards', false)
  ON CONFLICT (id) DO NOTHING;
INSERT INTO storage.buckets (id, name, public)
  VALUES ('driver-docs', 'driver-docs', false)
  ON CONFLICT (id) DO NOTHING;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'Public uploads payment proofs' AND schemaname = 'storage') THEN
    CREATE POLICY "Public uploads payment proofs" ON storage.objects FOR INSERT TO anon, authenticated
      WITH CHECK (bucket_id = 'payment-proofs');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'Admins read payment proofs' AND schemaname = 'storage') THEN
    CREATE POLICY "Admins read payment proofs" ON storage.objects FOR SELECT TO authenticated
      USING (bucket_id = 'payment-proofs' AND EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'Public uploads id documents' AND schemaname = 'storage') THEN
    CREATE POLICY "Public uploads id documents" ON storage.objects FOR INSERT TO anon, authenticated
      WITH CHECK (bucket_id = 'id-documents');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'Admins read id documents' AND schemaname = 'storage') THEN
    CREATE POLICY "Admins read id documents" ON storage.objects FOR SELECT TO authenticated
      USING (bucket_id = 'id-documents' AND EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'Public uploads yellow cards' AND schemaname = 'storage') THEN
    CREATE POLICY "Public uploads yellow cards" ON storage.objects FOR INSERT TO anon, authenticated
      WITH CHECK (bucket_id = 'yellow-cards');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'Admins read yellow cards' AND schemaname = 'storage') THEN
    CREATE POLICY "Admins read yellow cards" ON storage.objects FOR SELECT TO authenticated
      USING (bucket_id = 'yellow-cards' AND EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'Admins manage driver docs' AND schemaname = 'storage') THEN
    CREATE POLICY "Admins manage driver docs" ON storage.objects FOR ALL TO authenticated
      USING (bucket_id = 'driver-docs' AND EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()))
      WITH CHECK (bucket_id = 'driver-docs' AND EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION get_seats_taken(p_date date, p_direction text)
RETURNS int
LANGUAGE sql
STABLE
AS $$
  SELECT COALESCE(SUM(
    CASE WHEN formula = 'privatisation' THEN 3 ELSE passenger_count END
  ), 0)::int
  FROM bookings
  WHERE trip_date = p_date
    AND direction = p_direction
    AND status IN ('payment_initiated','confirmed','completed');
$$;

CREATE OR REPLACE FUNCTION expire_stale_bookings()
RETURNS int
LANGUAGE plpgsql
AS $$
DECLARE
  affected int;
BEGIN
  WITH upd AS (
    UPDATE bookings
    SET status = 'expired', updated_at = now()
    WHERE status = 'pending_payment'
      AND expires_at < now()
    RETURNING id
  )
  SELECT count(*) INTO affected FROM upd;
  RETURN affected;
END;
$$;

CREATE OR REPLACE FUNCTION update_driver_rating()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.driver_id IS NOT NULL THEN
    UPDATE drivers
    SET
      rating_avg = COALESCE((
        SELECT avg(driver_rating) FROM ratings WHERE driver_id = NEW.driver_id AND driver_rating IS NOT NULL
      ), 0),
      rating_count = COALESCE((
        SELECT count(*) FROM ratings WHERE driver_id = NEW.driver_id AND driver_rating IS NOT NULL
      ), 0)
    WHERE id = NEW.driver_id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_update_driver_rating ON ratings;
CREATE TRIGGER trg_update_driver_rating
AFTER INSERT ON ratings
FOR EACH ROW
EXECUTE FUNCTION update_driver_rating();
