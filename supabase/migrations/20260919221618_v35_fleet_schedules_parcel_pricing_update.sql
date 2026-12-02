/*
# V35: Fleet, Schedules, Luggage & Parcel Pricing Update

## Changes
1. **vehicles table** -- add `chassis_number` TEXT; lower check constraint from 40000 to 35000
2. **departure_times table** -- add `day_type` TEXT ('weekday'/'sunday') for multi-slot schedules
3. **app_settings table** -- new admin-configurable settings (luggage, parcel pricing)
4. **Fleet data** -- update Honda Civic + Camry; insert Toyota Yaris + Kia Morning
5. **Departure times** -- multi-slot: 07:00/15:00 weekday, 10:00/14:00 sunday per direction
6. **Travel zones** -- update privatisation_min_price from 40000 to 35000
7. **RPCs** -- update privatisation_availability + admin_set_vehicle_price to use 35000 floor
8. **Security** -- RLS on app_settings (anon read, admin write)
*/

-- 0. Lower vehicle price constraint
ALTER TABLE vehicles DROP CONSTRAINT IF EXISTS vehicles_privatisation_price_min;
ALTER TABLE vehicles ADD CONSTRAINT vehicles_privatisation_price_min CHECK (privatisation_price >= 35000);

-- Update RPCs that reference 40000 floor
CREATE OR REPLACE FUNCTION admin_set_vehicle_price(p_vehicle_id uuid, p_price int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
  IF p_price < 35000 THEN
    RAISE EXCEPTION 'Prix minimum : 35 000 FCFA';
  END IF;
  UPDATE vehicles SET privatisation_price = p_price WHERE id = p_vehicle_id;
END;
$$;

-- 1. Add chassis_number to vehicles
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='vehicles' AND column_name='chassis_number') THEN
    ALTER TABLE vehicles ADD COLUMN chassis_number text;
  END IF;
END $$;

-- 2. Add day_type to departure_times
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='departure_times' AND column_name='day_type') THEN
    ALTER TABLE departure_times ADD COLUMN day_type text NOT NULL DEFAULT 'weekday';
  END IF;
END $$;

-- 3. Create app_settings table
CREATE TABLE IF NOT EXISTS app_settings (
  key text PRIMARY KEY,
  value jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE app_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "anon_read_settings" ON app_settings;
CREATE POLICY "anon_read_settings" ON app_settings FOR SELECT
  TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "admin_update_settings" ON app_settings;
CREATE POLICY "admin_update_settings" ON app_settings FOR UPDATE
  TO authenticated
  USING (EXISTS (SELECT 1 FROM admin_users WHERE admin_users.user_id = auth.uid()));

DROP POLICY IF EXISTS "admin_insert_settings" ON app_settings;
CREATE POLICY "admin_insert_settings" ON app_settings FOR INSERT
  TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE admin_users.user_id = auth.uid()));

GRANT SELECT ON app_settings TO anon, authenticated;
GRANT INSERT, UPDATE ON app_settings TO authenticated;

-- Seed default settings
INSERT INTO app_settings (key, value) VALUES
  ('luggage', '{"included_kg": 20, "excess_fee_per_kg": 300}'::jsonb),
  ('parcel_pricing', '{"enabled": true, "price_per_kg": 500, "min_price": 2000}'::jsonb)
ON CONFLICT (key) DO NOTHING;

-- 4. Update existing vehicles
UPDATE vehicles SET
  plate = 'AU4196RB',
  chassis_number = 'JHMFD1527AS403203',
  privatisation_price = 40000,
  insurance_expiry = '2027-08-13',
  inspection_expiry = '2027-08-19',
  tvm_expiry = '2027-04-30'
WHERE make = 'Honda' AND model = 'Civic';

UPDATE vehicles SET
  plate = 'BP9416RB',
  chassis_number = '4T1BE46K49U828516',
  privatisation_price = 50000,
  insurance_expiry = '2027-03-29',
  inspection_expiry = '2026-09-08',
  tvm_expiry = '2027-04-30'
WHERE make = 'Toyota' AND model = 'Camry';

-- Insert new vehicles
INSERT INTO vehicles (make, model, year, plate, chassis_number, privatisation_price, status, insurance_expiry, inspection_expiry, tvm_expiry)
SELECT 'Toyota', 'Yaris', 2007, 'CL0423RB', 'JTDKT923375087420', 35000, 'active', '2027-04-16', NULL, '2027-04-30'
WHERE NOT EXISTS (SELECT 1 FROM vehicles WHERE make = 'Toyota' AND model = 'Yaris');

INSERT INTO vehicles (make, model, year, plate, chassis_number, privatisation_price, status, insurance_expiry, inspection_expiry, tvm_expiry)
SELECT 'Kia', 'Morning', 2011, 'TG 2664 BP', NULL, 35000, 'active', '2026-12-29', '2026-12-29', '2027-04-30'
WHERE NOT EXISTS (SELECT 1 FROM vehicles WHERE make = 'Kia' AND model = 'Morning');

-- 5. Update departure times
UPDATE departure_times SET day_type = 'weekday' WHERE day_type = 'weekday';

DO $$ 
DECLARE
  v_coto_zone_id uuid;
  v_lome_zone_id uuid;
BEGIN
  SELECT id INTO v_coto_zone_id FROM travel_zones WHERE origin_city = 'cotonou' LIMIT 1;
  SELECT id INTO v_lome_zone_id FROM travel_zones WHERE origin_city = 'lome' LIMIT 1;

  UPDATE departure_times SET departure_time = '07:00', label = 'Départ matin (Lun-Sam)'
    WHERE zone_id = v_coto_zone_id AND day_type = 'weekday';
  UPDATE departure_times SET departure_time = '07:00', label = 'Départ matin (Lun-Sam)'
    WHERE zone_id = v_lome_zone_id AND day_type = 'weekday';

  INSERT INTO departure_times (zone_id, departure_time, label, is_active, day_type)
  SELECT v_coto_zone_id, '15:00', 'Départ après-midi (Lun-Sam)', true, 'weekday'
  WHERE NOT EXISTS (SELECT 1 FROM departure_times WHERE zone_id = v_coto_zone_id AND departure_time = '15:00' AND day_type = 'weekday');

  INSERT INTO departure_times (zone_id, departure_time, label, is_active, day_type)
  SELECT v_lome_zone_id, '15:00', 'Départ après-midi (Lun-Sam)', true, 'weekday'
  WHERE NOT EXISTS (SELECT 1 FROM departure_times WHERE zone_id = v_lome_zone_id AND departure_time = '15:00' AND day_type = 'weekday');

  INSERT INTO departure_times (zone_id, departure_time, label, is_active, day_type)
  SELECT v_coto_zone_id, '10:00', 'Départ matin (Dim)', true, 'sunday'
  WHERE NOT EXISTS (SELECT 1 FROM departure_times WHERE zone_id = v_coto_zone_id AND departure_time = '10:00' AND day_type = 'sunday');

  INSERT INTO departure_times (zone_id, departure_time, label, is_active, day_type)
  SELECT v_coto_zone_id, '14:00', 'Départ après-midi (Dim)', true, 'sunday'
  WHERE NOT EXISTS (SELECT 1 FROM departure_times WHERE zone_id = v_coto_zone_id AND departure_time = '14:00' AND day_type = 'sunday');

  INSERT INTO departure_times (zone_id, departure_time, label, is_active, day_type)
  SELECT v_lome_zone_id, '10:00', 'Départ matin (Dim)', true, 'sunday'
  WHERE NOT EXISTS (SELECT 1 FROM departure_times WHERE zone_id = v_lome_zone_id AND departure_time = '10:00' AND day_type = 'sunday');

  INSERT INTO departure_times (zone_id, departure_time, label, is_active, day_type)
  SELECT v_lome_zone_id, '14:00', 'Départ après-midi (Dim)', true, 'sunday'
  WHERE NOT EXISTS (SELECT 1 FROM departure_times WHERE zone_id = v_lome_zone_id AND departure_time = '14:00' AND day_type = 'sunday');
END $$;

-- 6. Lower privatisation min price on travel zones
UPDATE travel_zones SET privatisation_min_price = 35000;
