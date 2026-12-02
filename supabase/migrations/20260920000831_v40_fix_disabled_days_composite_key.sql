/*
# Fix trip_day_disabled: composite key + nullable reason

## Problem
1. PRIMARY KEY was only on (day), so only ONE closure per date was possible.
   Admin could not close e.g. "cotonou_to_lome covoiturage" AND "lome_to_cotonou privatisation" on the same day.
2. reason column was NOT NULL DEFAULT '', but the panel sent NULL when empty, causing silent insert failures.

## Changes
1. Drop the old single-column PK on (day).
2. Add a generated `id` column as the new PK.
3. Add a UNIQUE constraint on (day, direction, formula) using COALESCE to treat NULLs as '__all__'.
4. Make reason nullable (ALTER COLUMN reason DROP NOT NULL).
5. Recreate list_disabled_days_public to return the new id column.
6. check_trip_availability unchanged — its WHERE clause already handles NULLs correctly.

## Security
- No RLS changes needed (table already has RLS + policies).
- list_disabled_days_public remains SECURITY DEFINER for anon access.
*/

-- Step 1: Add an id column
ALTER TABLE trip_day_disabled ADD COLUMN IF NOT EXISTS id uuid DEFAULT gen_random_uuid();

-- Step 2: Drop the old PK on (day)
ALTER TABLE trip_day_disabled DROP CONSTRAINT IF EXISTS trip_day_disabled_pkey;

-- Step 3: Make id the new PK
ALTER TABLE trip_day_disabled ADD PRIMARY KEY (id);

-- Step 4: Add unique constraint on (day, direction, formula) using COALESCE for NULLs
CREATE UNIQUE INDEX IF NOT EXISTS uq_disabled_day_dir_formula
  ON trip_day_disabled (day, COALESCE(direction, '__all__'), COALESCE(formula, '__all__'));

-- Step 5: Make reason nullable
ALTER TABLE trip_day_disabled ALTER COLUMN reason DROP NOT NULL;
ALTER TABLE trip_day_disabled ALTER COLUMN reason DROP DEFAULT;

-- Step 6: Recreate list_disabled_days_public returning id
DROP FUNCTION IF EXISTS list_disabled_days_public;
CREATE OR REPLACE FUNCTION list_disabled_days_public(
  p_from date DEFAULT CURRENT_DATE,
  p_to date DEFAULT (CURRENT_DATE + '90 days'::interval)::date
)
RETURNS TABLE(id uuid, day date, reason text, direction text, formula text)
LANGUAGE sql
STABLE SECURITY DEFINER
AS $$
  SELECT d.id, d.day, d.reason, d.direction, d.formula
  FROM trip_day_disabled d
  WHERE d.day BETWEEN p_from AND p_to
  ORDER BY d.day;
$$;

-- Grant execute to anon + authenticated (public RPC)
GRANT EXECUTE ON FUNCTION list_disabled_days_public TO anon, authenticated;
