/*
  # Convert eligible functions to SECURITY INVOKER and add missing auth checks

  1. Changes
    - Create missing `trip_day_disabled` table (defined in v14 but absent
      from the database). This table stores days when service is suspended.
    - `list_disabled_days_public`: converted from SECURITY DEFINER to
      SECURITY INVOKER. Reads only from the publicly-readable
      `trip_day_disabled` config table.
    - `admin_revenue_breakdown`: added admin role check via auth.uid().
      Previously had no internal authorization -- any authenticated user
      could call it.
    - `get_trip_live_stats`: added admin role check via auth.uid().
      Previously had no internal authorization.

  2. New Tables
    - `trip_day_disabled`
      - `day` (date, primary key) -- the disabled date
      - `reason` (text) -- why the day is disabled
      - `disabled_by` (uuid, FK to auth.users) -- who disabled it
      - `created_at` (timestamptz)

  3. Security
    - RLS enabled on `trip_day_disabled`
    - SELECT policy: anon + authenticated (public calendar display)
    - INSERT policy: admin only (super_admin, admin)
    - DELETE policy: admin only (super_admin, admin)
    - `list_disabled_days_public` no longer runs as DB owner

  4. Security rationale for remaining SECURITY DEFINER functions
    All other functions that remain SECURITY DEFINER are intentional:
    - Admin functions: verify auth.uid() is in admin_users
    - Token-auth functions: validate p_token internally
    - Public functions: scoped by reference+whatsapp or entity ID
    - Security helpers: rate_limit_hit, record_login_attempt
    - Trigger functions: execute already revoked from all API roles
*/

-- ============================================================
-- 1. Create trip_day_disabled table (missing from database)
-- ============================================================

CREATE TABLE IF NOT EXISTS trip_day_disabled (
  day date PRIMARY KEY,
  reason text NOT NULL DEFAULT '',
  disabled_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE trip_day_disabled ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'trip_day_disabled'
      AND policyname = 'Public read disabled days'
  ) THEN
    CREATE POLICY "Public read disabled days"
      ON trip_day_disabled FOR SELECT
      TO anon, authenticated
      USING (true);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'trip_day_disabled'
      AND policyname = 'Admins insert disabled days'
  ) THEN
    CREATE POLICY "Admins insert disabled days"
      ON trip_day_disabled FOR INSERT
      TO authenticated
      WITH CHECK (
        EXISTS (
          SELECT 1 FROM admin_users a
          WHERE a.user_id = auth.uid()
            AND a.role IN ('super_admin','admin')
        )
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'trip_day_disabled'
      AND policyname = 'Admins delete disabled days'
  ) THEN
    CREATE POLICY "Admins delete disabled days"
      ON trip_day_disabled FOR DELETE
      TO authenticated
      USING (
        EXISTS (
          SELECT 1 FROM admin_users a
          WHERE a.user_id = auth.uid()
            AND a.role IN ('super_admin','admin')
        )
      );
  END IF;
END $$;

-- ============================================================
-- 2. Convert list_disabled_days_public to SECURITY INVOKER
-- ============================================================

CREATE OR REPLACE FUNCTION public.list_disabled_days_public(p_from date, p_to date)
  RETURNS TABLE(day date, reason text)
  LANGUAGE sql
  SECURITY INVOKER
  SET search_path TO 'public'
AS $function$
SELECT day, reason FROM trip_day_disabled
WHERE day BETWEEN COALESCE(p_from, '1900-01-01'::date) AND COALESCE(p_to, '2999-12-31'::date)
ORDER BY day;
$function$;

GRANT EXECUTE ON FUNCTION list_disabled_days_public(date, date) TO anon, authenticated;

-- ============================================================
-- 3. Add admin auth check to admin_revenue_breakdown
-- ============================================================

CREATE OR REPLACE FUNCTION public.admin_revenue_breakdown(p_from date, p_to date)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
AS $function$
DECLARE
  v_role text;
  v_result jsonb;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role IS NULL OR v_role NOT IN ('super_admin', 'admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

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
  ) INTO v_result;

  RETURN v_result;
END;
$function$;

REVOKE EXECUTE ON FUNCTION admin_revenue_breakdown(date, date) FROM anon, public;
GRANT EXECUTE ON FUNCTION admin_revenue_breakdown(date, date) TO authenticated;

-- ============================================================
-- 4. Add admin auth check to get_trip_live_stats
-- ============================================================

CREATE OR REPLACE FUNCTION public.get_trip_live_stats(p_trip_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
AS $function$
DECLARE
  v_role text;
  v_result jsonb;
BEGIN
  SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
  IF v_role IS NULL OR v_role NOT IN ('super_admin', 'admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  SELECT jsonb_build_object(
    'total', COUNT(*),
    'confirmed', COUNT(*) FILTER (WHERE status='confirmed'),
    'checked_in', COUNT(*) FILTER (WHERE ticket_used_at IS NOT NULL),
    'scanned', COUNT(*) FILTER (WHERE ticket_scanned_by IS NOT NULL)
  ) INTO v_result
  FROM bookings WHERE trip_id = p_trip_id;

  RETURN v_result;
END;
$function$;

REVOKE EXECUTE ON FUNCTION get_trip_live_stats(uuid) FROM anon, public;
GRANT EXECUTE ON FUNCTION get_trip_live_stats(uuid) TO authenticated;
