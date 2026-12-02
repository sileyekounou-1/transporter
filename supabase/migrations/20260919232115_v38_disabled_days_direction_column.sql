/*
# Add direction column to trip_day_disabled

1. Modified Tables
   - `trip_day_disabled`: add nullable `direction` column (text)
     - NULL = both directions closed
     - 'cotonou_to_lome' = only that direction closed
     - 'lome_to_cotonou' = only that direction closed

2. Security
   - No policy changes (existing admin-only RLS remains)

3. Notes
   - Existing rows (direction=NULL) mean "both directions closed" (backward compatible)
*/

-- Add direction column (nullable = both directions)
ALTER TABLE trip_day_disabled ADD COLUMN IF NOT EXISTS direction text;

-- Add check constraint for valid values
DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_disabled_day_direction'
  ) THEN
    ALTER TABLE trip_day_disabled
      ADD CONSTRAINT chk_disabled_day_direction
      CHECK (direction IS NULL OR direction IN ('cotonou_to_lome', 'lome_to_cotonou'));
  END IF;
END $$;

-- Drop and recreate the public RPC to list disabled days (return type changed)
DROP FUNCTION IF EXISTS list_disabled_days_public(date, date);

CREATE OR REPLACE FUNCTION list_disabled_days_public(
  p_from date DEFAULT CURRENT_DATE,
  p_to date DEFAULT (CURRENT_DATE + INTERVAL '90 days')::date
)
RETURNS TABLE(day date, reason text, direction text)
LANGUAGE sql STABLE SECURITY INVOKER
AS $$
  SELECT d.day, d.reason, d.direction
  FROM trip_day_disabled d
  WHERE d.day BETWEEN p_from AND p_to
  ORDER BY d.day;
$$;

GRANT EXECUTE ON FUNCTION list_disabled_days_public TO anon, authenticated;
