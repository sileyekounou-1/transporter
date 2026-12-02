/*
  # Initial schema - Le Transporteur VIP

  Creates the core operational tables for the VIP transport booking platform between Cotonou and Lome.

  1. New Tables
    - `embarkation_locations` - boarding points with Google Maps links
    - `vehicles` - fleet with insurance, inspection, TVM tracking
    - `drivers` - driver profiles with ratings
    - `trips` - daily trip instances (date + direction + capacity)
    - `bookings` - customer reservations with full journey details
    - `payments` - payment records tied to bookings
    - `ratings` - driver & service ratings
    - `coupons` - loyalty coupons
    - `accommodation_requests` - upsell lodging requests
    - `admin_users` - admin access list

  2. Security
    - RLS enabled on every table
    - Public can read active locations and vehicle availability
    - Public can INSERT bookings/payments (pre-auth flow)
    - Admin-only mutations for ops tables via auth.uid() membership in admin_users
*/

CREATE TABLE IF NOT EXISTS admin_users (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL DEFAULT 'admin',
  created_at timestamptz DEFAULT now()
);

ALTER TABLE admin_users ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Admins read admin_users" ON admin_users FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS embarkation_locations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  city text NOT NULL,
  country text NOT NULL DEFAULT '',
  direction text NOT NULL CHECK (direction IN ('cotonou_to_lome','lome_to_cotonou')),
  maps_url text NOT NULL DEFAULT '',
  instructions text DEFAULT '',
  display_order int DEFAULT 0,
  is_active boolean DEFAULT true,
  created_at timestamptz DEFAULT now()
);

ALTER TABLE embarkation_locations ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone reads active locations" ON embarkation_locations FOR SELECT TO anon, authenticated
  USING (is_active = true);
CREATE POLICY "Admins insert locations" ON embarkation_locations FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins update locations" ON embarkation_locations FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins delete locations" ON embarkation_locations FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS vehicles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  make text NOT NULL,
  model text NOT NULL,
  year int,
  plate text DEFAULT '',
  owner text DEFAULT '',
  insurance_expiry date,
  inspection_expiry date,
  tvm_expiry date,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','maintenance','inactive','expired')),
  created_at timestamptz DEFAULT now()
);

ALTER TABLE vehicles ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone reads active vehicles" ON vehicles FOR SELECT TO anon, authenticated
  USING (status = 'active');
CREATE POLICY "Admins insert vehicles" ON vehicles FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins update vehicles" ON vehicles FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins delete vehicles" ON vehicles FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS drivers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  first_name text NOT NULL,
  last_name text NOT NULL,
  whatsapp text DEFAULT '',
  license_number text DEFAULT '',
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','inactive')),
  rating_avg numeric DEFAULT 0,
  rating_count int DEFAULT 0,
  created_at timestamptz DEFAULT now()
);

ALTER TABLE drivers ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Admins read drivers" ON drivers FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins insert drivers" ON drivers FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins update drivers" ON drivers FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins delete drivers" ON drivers FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS trips (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_date date NOT NULL,
  direction text NOT NULL CHECK (direction IN ('cotonou_to_lome','lome_to_cotonou')),
  departure_time time NOT NULL,
  capacity int NOT NULL DEFAULT 3,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','almost_full','full','closed','cancelled','postponed','in_progress','done')),
  driver_id uuid REFERENCES drivers(id),
  vehicle_planned_id uuid REFERENCES vehicles(id),
  vehicle_actual_id uuid REFERENCES vehicles(id),
  actual_departure timestamptz,
  actual_arrival timestamptz,
  notes text DEFAULT '',
  created_at timestamptz DEFAULT now(),
  UNIQUE(trip_date, direction)
);

ALTER TABLE trips ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone reads trips" ON trips FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Admins insert trips" ON trips FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins update trips" ON trips FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins delete trips" ON trips FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS bookings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reference text UNIQUE NOT NULL DEFAULT ('TVIP-' || upper(substr(gen_random_uuid()::text, 1, 8))),
  formula text NOT NULL CHECK (formula IN ('covoiturage','privatisation')),
  direction text NOT NULL CHECK (direction IN ('cotonou_to_lome','lome_to_cotonou')),
  trip_date date NOT NULL,
  departure_time time NOT NULL,
  location_id uuid REFERENCES embarkation_locations(id),
  passenger_count int NOT NULL DEFAULT 1,

  first_name text NOT NULL,
  last_name text NOT NULL,
  nationality text DEFAULT '',
  whatsapp text NOT NULL,
  email text DEFAULT '',
  id_document_url text DEFAULT '',
  needs_visa boolean DEFAULT false,
  has_yellow_card boolean DEFAULT false,
  emergency_contact text DEFAULT '',
  notes text DEFAULT '',

  urgent boolean DEFAULT false,
  baggage_count int DEFAULT 0,
  baggage_details text DEFAULT '',
  parcel_only boolean DEFAULT false,

  crepe_type text DEFAULT '' CHECK (crepe_type IN ('','sucree','salee')),
  drink_type text DEFAULT '' CHECK (drink_type IN ('','cafe','the')),

  needs_accommodation boolean DEFAULT false,

  vehicle_preference_id uuid REFERENCES vehicles(id),

  acquisition_channel text DEFAULT '',
  terms_accepted boolean DEFAULT false,

  amount int NOT NULL DEFAULT 0,
  currency text DEFAULT 'XOF',

  status text NOT NULL DEFAULT 'pending_payment' CHECK (status IN ('pending_payment','payment_initiated','confirmed','expired','cancelled','rejected','completed','no_show')),
  trip_id uuid REFERENCES trips(id),

  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  expires_at timestamptz DEFAULT (now() + interval '1 hour')
);

CREATE INDEX IF NOT EXISTS idx_bookings_trip_date ON bookings(trip_date, direction);
CREATE INDEX IF NOT EXISTS idx_bookings_status ON bookings(status);
CREATE INDEX IF NOT EXISTS idx_bookings_whatsapp ON bookings(whatsapp);

ALTER TABLE bookings ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone inserts bookings" ON bookings FOR INSERT TO anon, authenticated WITH CHECK (true);
CREATE POLICY "Anyone reads bookings by reference" ON bookings FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Admins update bookings" ON bookings FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins delete bookings" ON bookings FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id uuid NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  method text NOT NULL DEFAULT 'kkiapay' CHECK (method IN ('kkiapay','visa','cash','transfer','other')),
  amount int NOT NULL,
  currency text DEFAULT 'XOF',
  reference text DEFAULT '',
  proof_url text DEFAULT '',
  proof_note text DEFAULT '',
  status text NOT NULL DEFAULT 'initiated' CHECK (status IN ('not_initiated','initiated','pending','confirmed','failed','expired','proof_received','proof_in_review','proof_validated','proof_rejected','refunded','disputed','validated_manually')),
  validated_by uuid REFERENCES auth.users(id),
  validated_at timestamptz,
  validation_note text DEFAULT '',
  created_at timestamptz DEFAULT now()
);

ALTER TABLE payments ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone inserts payment" ON payments FOR INSERT TO anon, authenticated WITH CHECK (true);
CREATE POLICY "Anyone reads payments" ON payments FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Admins update payments" ON payments FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS ratings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id uuid REFERENCES bookings(id) ON DELETE CASCADE,
  driver_id uuid REFERENCES drivers(id),
  driver_rating int CHECK (driver_rating BETWEEN 1 AND 5),
  service_rating int CHECK (service_rating BETWEEN 1 AND 5),
  punctuality int CHECK (punctuality BETWEEN 1 AND 5),
  comfort int CHECK (comfort BETWEEN 1 AND 5),
  comment text DEFAULT '',
  created_at timestamptz DEFAULT now()
);

ALTER TABLE ratings ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone inserts ratings" ON ratings FOR INSERT TO anon, authenticated WITH CHECK (true);
CREATE POLICY "Admins read ratings" ON ratings FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS coupons (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text UNIQUE NOT NULL,
  type text NOT NULL DEFAULT 'percentage' CHECK (type IN ('percentage','fixed','free_trip')),
  value int NOT NULL DEFAULT 0,
  client_whatsapp text DEFAULT '',
  max_uses int DEFAULT 1,
  uses int DEFAULT 0,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','used','expired','cancelled')),
  expires_at timestamptz,
  created_at timestamptz DEFAULT now()
);

ALTER TABLE coupons ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Admins read coupons" ON coupons FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins insert coupons" ON coupons FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins update coupons" ON coupons FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS accommodation_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id uuid REFERENCES bookings(id) ON DELETE CASCADE,
  city text DEFAULT '',
  area text DEFAULT '',
  budget text DEFAULT '',
  accommodation_type text DEFAULT '' CHECK (accommodation_type IN ('','chambre_salon','appartement_meuble','haut_standing')),
  nights int DEFAULT 0,
  guests int DEFAULT 1,
  arrival_date date,
  departure_date date,
  status text NOT NULL DEFAULT 'received' CHECK (status IN ('received','in_progress','proposal_sent','confirmed','cancelled')),
  created_at timestamptz DEFAULT now()
);

ALTER TABLE accommodation_requests ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone inserts accommodation" ON accommodation_requests FOR INSERT TO anon, authenticated WITH CHECK (true);
CREATE POLICY "Admins read accommodation" ON accommodation_requests FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins update accommodation" ON accommodation_requests FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users a WHERE a.user_id = auth.uid()));
