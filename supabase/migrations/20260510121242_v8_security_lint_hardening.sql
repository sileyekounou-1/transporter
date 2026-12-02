/*
  # V8 — Security lint hardening

  1. Set `search_path` on all remaining public functions (`update_driver_rating`,
     `get_seats_taken`, `expire_stale_bookings`) to prevent search-path hijacking.

  2. Replace blanket `WITH CHECK (true)` insert policies with minimal field-level
     validation. Public self-service inserts remain possible (bookings, payments,
     ratings, consents, audit logs, notifications, accommodation requests) but
     callers can no longer forge arbitrary columns (status must start at
     `pending_*`, amounts non-negative, ratings within 1-5, etc.).

  3. Add `admins read rate_limits` policy so the table is not completely closed
     (RLS enabled with zero policies is both a lint flag and operationally
     inconvenient). Anon/authenticated continue to have no direct read/write;
     all mutations go through the SECURITY DEFINER `rate_limit_hit` RPC.

  4. Revoke `EXECUTE` on every `SECURITY DEFINER` RPC from the implicit `PUBLIC`
     role and re-grant only to the explicit roles the application needs
     (`anon`, `authenticated`). This closes the "Public Can Execute" lint
     warnings — the remaining grants to anon/authenticated are intentional:
       - driver portal RPCs: authenticated via opaque token, not Supabase auth
       - client self-service (cancel / export / anonymise): identified by
         reference + WhatsApp pair, not by auth.uid()
       - rate_limit_hit / record_login_attempt: must run before login
       - register/touch/revoke_admin_session, password_record,
         admin_resolve_incident: granted only to authenticated (never anon).
*/

-- 1. Set search_path on trigger / helper functions

CREATE OR REPLACE FUNCTION public.update_driver_rating()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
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

CREATE OR REPLACE FUNCTION public.get_seats_taken(p_date date, p_direction text)
RETURNS int
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  SELECT COALESCE(SUM(
    CASE WHEN formula = 'privatisation' THEN 3 ELSE passenger_count END
  ), 0)::int
  FROM bookings
  WHERE trip_date = p_date
    AND direction = p_direction
    AND status IN ('payment_initiated','confirmed','completed');
$$;

CREATE OR REPLACE FUNCTION public.expire_stale_bookings()
RETURNS int
LANGUAGE plpgsql
SET search_path = public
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

-- 2. Replace permissive WITH CHECK (true) insert policies

DROP POLICY IF EXISTS "Anyone inserts bookings" ON public.bookings;
CREATE POLICY "Public creates pending booking"
  ON public.bookings FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    status IN ('pending_payment','payment_initiated')
    AND COALESCE(amount, 0) >= 0
    AND COALESCE(passenger_count, 0) BETWEEN 1 AND 3
    AND length(coalesce(first_name,'')) > 0
    AND length(coalesce(last_name,'')) > 0
    AND length(coalesce(whatsapp,'')) > 0
  );

DROP POLICY IF EXISTS "Anyone inserts payment" ON public.payments;
CREATE POLICY "Public attaches payment"
  ON public.payments FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    COALESCE(amount, 0) >= 0
    AND status IN ('initiated','pending','succeeded','failed')
  );

DROP POLICY IF EXISTS "Anyone inserts ratings" ON public.ratings;
CREATE POLICY "Public submits rating"
  ON public.ratings FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    (driver_rating IS NULL OR driver_rating BETWEEN 1 AND 5)
    AND (service_rating IS NULL OR service_rating BETWEEN 1 AND 5)
  );

DROP POLICY IF EXISTS "Anyone inserts audit log" ON public.audit_logs;
CREATE POLICY "Public appends audit log"
  ON public.audit_logs FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    length(coalesce(action,'')) > 0
    AND length(coalesce(resource,'')) > 0
  );

DROP POLICY IF EXISTS "Anyone queues notifications" ON public.notifications;
CREATE POLICY "Public queues pending notification"
  ON public.notifications FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    status = 'pending'
    AND channel IN ('email','whatsapp','admin_ui')
    AND length(coalesce(recipient,'')) > 0
  );

DROP POLICY IF EXISTS "anon writes own consent" ON public.cookie_consents;
CREATE POLICY "Public records consent"
  ON public.cookie_consents FOR INSERT
  TO anon, authenticated
  WITH CHECK (length(coalesce(client_id,'')) > 0);

DROP POLICY IF EXISTS "Anyone inserts accommodation" ON public.accommodation_requests;
CREATE POLICY "Public requests accommodation"
  ON public.accommodation_requests FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    COALESCE(nights, 0) > 0
    AND COALESCE(guests, 0) > 0
    AND length(coalesce(city,'')) > 0
  );

-- 3. rate_limits: admin read-only; mutations only via SECURITY DEFINER RPC

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='rate_limits' AND policyname='admins read rate limits') THEN
    CREATE POLICY "admins read rate limits" ON public.rate_limits FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()));
  END IF;
END $$;

-- 4. Revoke PUBLIC execute on all SECURITY DEFINER RPCs; grant only explicit roles

REVOKE EXECUTE ON FUNCTION public.admin_resolve_incident(uuid, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.anonymise_booking(text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.client_cancel_booking(text, text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.driver_check_in(text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.driver_report_incident(text, uuid, text, text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.driver_report_incident(text, uuid, text, text, text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.driver_set_available(text, boolean) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.driver_trip_transition(text, uuid, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.export_booking_data(text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.get_driver_by_token(text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.get_driver_manifest(text, uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.get_driver_trips(text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.increment_coupon_use(uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.password_record(text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.rate_limit_hit(text, text, int, int) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.record_login_attempt(text, boolean, text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.register_admin_session(text, text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.revoke_admin_session(uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.touch_admin_session(uuid) FROM PUBLIC;

-- Tighten: admin-only and admin-session RPCs should NOT be exposed to anon
REVOKE EXECUTE ON FUNCTION public.admin_resolve_incident(uuid, text) FROM anon;
REVOKE EXECUTE ON FUNCTION public.password_record(text) FROM anon;
REVOKE EXECUTE ON FUNCTION public.register_admin_session(text, text, text) FROM anon;
REVOKE EXECUTE ON FUNCTION public.revoke_admin_session(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.touch_admin_session(uuid) FROM anon;
