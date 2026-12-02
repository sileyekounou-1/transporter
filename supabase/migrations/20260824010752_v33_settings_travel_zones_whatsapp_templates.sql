/*
# Settings: Travel Zones, Departure Times, WhatsApp Templates

1. New Tables
   - `travel_zones`
     - `id` (uuid, primary key)
     - `name` (text, unique) - e.g. "Lomé → Cotonou"
     - `origin_city` (text) - e.g. "lome"
     - `destination_city` (text) - e.g. "cotonou"
     - `is_active` (boolean, default true)
     - `sort_order` (integer, default 0)
     - `created_at`, `updated_at` (timestamptz)
   - `departure_times`
     - `id` (uuid, primary key)
     - `zone_id` (uuid, FK to travel_zones)
     - `departure_time` (time) - e.g. "06:00"
     - `label` (text) - optional display label
     - `is_active` (boolean, default true)
     - `created_at` (timestamptz)
   - `whatsapp_templates`
     - `id` (uuid, primary key)
     - `step_key` (text, unique) - e.g. "booking_confirmed", "reminder_24h"
     - `label` (text) - human-readable step name
     - `template_body` (text) - message template with placeholders
     - `is_active` (boolean, default true)
     - `created_at`, `updated_at` (timestamptz)

2. Security
   - RLS enabled on all tables.
   - Read: authenticated (admin panel is auth-gated).
   - Write: authenticated (only admins reach these).

3. Seed Data
   - Two default travel zones (Lomé→Cotonou, Cotonou→Lomé).
   - Common WhatsApp template steps seeded.
*/

-- Travel Zones
CREATE TABLE IF NOT EXISTS travel_zones (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  origin_city text NOT NULL,
  destination_city text NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE travel_zones ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "auth_select_travel_zones" ON travel_zones;
CREATE POLICY "auth_select_travel_zones" ON travel_zones FOR SELECT
  TO authenticated USING (true);

DROP POLICY IF EXISTS "auth_insert_travel_zones" ON travel_zones;
CREATE POLICY "auth_insert_travel_zones" ON travel_zones FOR INSERT
  TO authenticated WITH CHECK (true);

DROP POLICY IF EXISTS "auth_update_travel_zones" ON travel_zones;
CREATE POLICY "auth_update_travel_zones" ON travel_zones FOR UPDATE
  TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "auth_delete_travel_zones" ON travel_zones;
CREATE POLICY "auth_delete_travel_zones" ON travel_zones FOR DELETE
  TO authenticated USING (true);

-- Departure Times
CREATE TABLE IF NOT EXISTS departure_times (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  zone_id uuid NOT NULL REFERENCES travel_zones(id) ON DELETE CASCADE,
  departure_time time NOT NULL,
  label text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE departure_times ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "auth_select_departure_times" ON departure_times;
CREATE POLICY "auth_select_departure_times" ON departure_times FOR SELECT
  TO authenticated USING (true);

DROP POLICY IF EXISTS "auth_insert_departure_times" ON departure_times;
CREATE POLICY "auth_insert_departure_times" ON departure_times FOR INSERT
  TO authenticated WITH CHECK (true);

DROP POLICY IF EXISTS "auth_update_departure_times" ON departure_times;
CREATE POLICY "auth_update_departure_times" ON departure_times FOR UPDATE
  TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "auth_delete_departure_times" ON departure_times;
CREATE POLICY "auth_delete_departure_times" ON departure_times FOR DELETE
  TO authenticated USING (true);

CREATE INDEX IF NOT EXISTS idx_departure_times_zone_id ON departure_times(zone_id);

-- WhatsApp Templates
CREATE TABLE IF NOT EXISTS whatsapp_templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  step_key text NOT NULL UNIQUE,
  label text NOT NULL,
  template_body text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE whatsapp_templates ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "auth_select_whatsapp_templates" ON whatsapp_templates;
CREATE POLICY "auth_select_whatsapp_templates" ON whatsapp_templates FOR SELECT
  TO authenticated USING (true);

DROP POLICY IF EXISTS "auth_insert_whatsapp_templates" ON whatsapp_templates;
CREATE POLICY "auth_insert_whatsapp_templates" ON whatsapp_templates FOR INSERT
  TO authenticated WITH CHECK (true);

DROP POLICY IF EXISTS "auth_update_whatsapp_templates" ON whatsapp_templates;
CREATE POLICY "auth_update_whatsapp_templates" ON whatsapp_templates FOR UPDATE
  TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "auth_delete_whatsapp_templates" ON whatsapp_templates;
CREATE POLICY "auth_delete_whatsapp_templates" ON whatsapp_templates FOR DELETE
  TO authenticated USING (true);

-- Seed default travel zones
INSERT INTO travel_zones (name, origin_city, destination_city, sort_order)
VALUES
  ('Lomé → Cotonou', 'lome', 'cotonou', 1),
  ('Cotonou → Lomé', 'cotonou', 'lome', 2)
ON CONFLICT (name) DO NOTHING;

-- Seed default WhatsApp templates
INSERT INTO whatsapp_templates (step_key, label, template_body) VALUES
  ('booking_received', 'Réservation reçue', 'Bonjour {{prenom}}, votre réservation {{reference}} a bien été reçue. Nous reviendrons vers vous sous peu.'),
  ('booking_confirmed', 'Réservation confirmée', 'Bonjour {{prenom}}, votre réservation {{reference}} est confirmée pour le {{date}}. Départ prévu à {{heure}}.'),
  ('booking_rejected', 'Réservation rejetée', 'Bonjour {{prenom}}, nous sommes désolés, votre réservation {{reference}} n''a pas pu être confirmée. Contactez-nous pour plus d''infos.'),
  ('payment_received', 'Paiement reçu', 'Bonjour {{prenom}}, votre paiement de {{montant}} FCFA pour la réservation {{reference}} a été reçu. Merci !'),
  ('reminder_24h', 'Rappel J-1', 'Bonjour {{prenom}}, rappel : votre voyage {{reference}} est demain {{date}} à {{heure}}. Préparez vos bagages !'),
  ('reminder_2h', 'Rappel 2h avant', 'Bonjour {{prenom}}, votre départ est dans 2 heures. Rendez-vous au point de prise en charge convenu.'),
  ('trip_departed', 'Départ effectué', 'Bonjour {{prenom}}, votre véhicule vient de partir. Bon voyage avec Le Transporteur VIP !'),
  ('trip_arrived', 'Arrivée', 'Bonjour {{prenom}}, vous êtes arrivé(e) à destination. Merci d''avoir voyagé avec Le Transporteur VIP !')
ON CONFLICT (step_key) DO NOTHING;
