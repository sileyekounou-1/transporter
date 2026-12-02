/*
# Allow anonymous read access on travel_zones and departure_times

The reservation page is public (no login required). It needs to read
travel zones and their departure times to display direction choices
and time selectors. Currently only authenticated users can read these
tables, so anon requests get zero rows.

1. Security Changes
   - Add anon SELECT policy on travel_zones (active zones only)
   - Add anon SELECT policy on departure_times (active times only)
*/

DROP POLICY IF EXISTS "anon_select_travel_zones" ON travel_zones;
CREATE POLICY "anon_select_travel_zones" ON travel_zones FOR SELECT
  TO anon USING (is_active = true);

DROP POLICY IF EXISTS "anon_select_departure_times" ON departure_times;
CREATE POLICY "anon_select_departure_times" ON departure_times FOR SELECT
  TO anon USING (is_active = true);
