/*
  # V6 — Security hardening, RBAC, partners / incidents admin ops

  1. New Tables
    - `password_history`: rolling last-5 hashed passwords per admin (client-hashed placeholder)
    - `admin_sessions`: active session registry (IP + user-agent + device fingerprint)
    - `rate_limits`: sliding-window counters keyed by (scope, key)
    - `login_attempts`: per-identifier tracking of failed logins and last IP/location
  2. Storage bucket
    - `incident-attachments` (private): driver incident photos / audio clips
  3. New RPCs
    - `rate_limit_hit(scope,key,max,window_seconds)` returns remaining count
    - `register_admin_session(fingerprint,user_agent,ip)` — enforces max 3 concurrent sessions
    - `revoke_admin_session(session_id)`
    - `password_record(hash_hex)` — stores a hash, returns false if reuse among last 5
    - `record_login_attempt(identifier, success, ip, user_agent)` — anomaly scoring
    - `admin_resolve_incident(incident_id)` — admin resolves a driver incident
  4. Security
    - RLS enabled; users see only their own sessions; admins see incidents
    - Password history & rate-limits readable only via RPC (service-defined)
*/

CREATE TABLE IF NOT EXISTS password_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  hash_hex text NOT NULL,
  created_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_password_history_user ON password_history(user_id, created_at DESC);
ALTER TABLE password_history ENABLE ROW LEVEL SECURITY;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='password_history' AND policyname='own password history read') THEN
    CREATE POLICY "own password history read" ON password_history FOR SELECT TO authenticated
      USING (user_id = auth.uid());
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS admin_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  fingerprint text NOT NULL DEFAULT '',
  user_agent text NOT NULL DEFAULT '',
  ip_address text NOT NULL DEFAULT '',
  created_at timestamptz DEFAULT now(),
  last_seen_at timestamptz DEFAULT now(),
  revoked_at timestamptz
);
CREATE INDEX IF NOT EXISTS idx_admin_sessions_user ON admin_sessions(user_id, revoked_at);
ALTER TABLE admin_sessions ENABLE ROW LEVEL SECURITY;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='admin_sessions' AND policyname='own sessions read') THEN
    CREATE POLICY "own sessions read" ON admin_sessions FOR SELECT TO authenticated
      USING (user_id = auth.uid());
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='admin_sessions' AND policyname='own sessions revoke') THEN
    CREATE POLICY "own sessions revoke" ON admin_sessions FOR UPDATE TO authenticated
      USING (user_id = auth.uid())
      WITH CHECK (user_id = auth.uid());
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS rate_limits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  scope text NOT NULL,
  key text NOT NULL,
  window_start timestamptz NOT NULL DEFAULT now(),
  count int NOT NULL DEFAULT 0,
  UNIQUE (scope, key)
);
CREATE INDEX IF NOT EXISTS idx_rate_limits_window ON rate_limits(window_start);
ALTER TABLE rate_limits ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS login_attempts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  identifier text NOT NULL,
  success boolean NOT NULL DEFAULT false,
  ip_address text DEFAULT '',
  user_agent text DEFAULT '',
  created_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_login_attempts_identifier ON login_attempts(identifier, created_at DESC);
ALTER TABLE login_attempts ENABLE ROW LEVEL SECURITY;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='login_attempts' AND policyname='admins read login attempts') THEN
    CREATE POLICY "admins read login attempts" ON login_attempts FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

INSERT INTO storage.buckets (id, name, public)
  VALUES ('incident-attachments', 'incident-attachments', false)
  ON CONFLICT (id) DO NOTHING;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'Drivers upload incident attachments' AND schemaname='storage') THEN
    CREATE POLICY "Drivers upload incident attachments" ON storage.objects FOR INSERT TO anon, authenticated
      WITH CHECK (bucket_id = 'incident-attachments');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'Admins read incident attachments' AND schemaname='storage') THEN
    CREATE POLICY "Admins read incident attachments" ON storage.objects FOR SELECT TO authenticated
      USING (bucket_id = 'incident-attachments' AND EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='driver_incidents' AND column_name='attachment_url') THEN
    ALTER TABLE driver_incidents ADD COLUMN attachment_url text DEFAULT '';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name='driver_incidents' AND column_name='resolution_notes') THEN
    ALTER TABLE driver_incidents ADD COLUMN resolution_notes text DEFAULT '';
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='driver_incidents' AND policyname='admins update incidents') THEN
    CREATE POLICY "admins update incidents" ON driver_incidents FOR UPDATE TO authenticated
      USING (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()))
      WITH CHECK (EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION rate_limit_hit(p_scope text, p_key text, p_max int, p_window_seconds int)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_row rate_limits;
  v_remaining int;
BEGIN
  INSERT INTO rate_limits(scope, key, window_start, count)
    VALUES (p_scope, p_key, now(), 0)
    ON CONFLICT (scope, key) DO NOTHING;
  SELECT * INTO v_row FROM rate_limits WHERE scope=p_scope AND key=p_key FOR UPDATE;
  IF v_row.window_start < now() - make_interval(secs => p_window_seconds) THEN
    UPDATE rate_limits SET window_start = now(), count = 1 WHERE id = v_row.id;
    v_remaining := p_max - 1;
  ELSE
    UPDATE rate_limits SET count = v_row.count + 1 WHERE id = v_row.id;
    v_remaining := p_max - (v_row.count + 1);
  END IF;
  RETURN jsonb_build_object('allowed', v_remaining >= 0, 'remaining', GREATEST(v_remaining, 0));
END;
$$;
GRANT EXECUTE ON FUNCTION rate_limit_hit(text,text,int,int) TO anon, authenticated;

CREATE OR REPLACE FUNCTION register_admin_session(p_fingerprint text, p_user_agent text, p_ip text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_user uuid := auth.uid();
  v_active int;
  v_id uuid;
BEGIN
  IF v_user IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'unauthenticated');
  END IF;
  SELECT count(*) INTO v_active FROM admin_sessions
    WHERE user_id = v_user AND revoked_at IS NULL
      AND last_seen_at > now() - interval '8 hours';
  IF v_active >= 3 THEN
    UPDATE admin_sessions SET revoked_at = now()
      WHERE id = (
        SELECT id FROM admin_sessions
          WHERE user_id = v_user AND revoked_at IS NULL
          ORDER BY last_seen_at ASC LIMIT 1
      );
  END IF;
  INSERT INTO admin_sessions(user_id, fingerprint, user_agent, ip_address)
    VALUES (v_user, COALESCE(p_fingerprint,''), COALESCE(p_user_agent,''), COALESCE(p_ip,''))
    RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'session_id', v_id);
END;
$$;
GRANT EXECUTE ON FUNCTION register_admin_session(text,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION touch_admin_session(p_session_id uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  UPDATE admin_sessions SET last_seen_at = now() WHERE id = p_session_id AND user_id = auth.uid();
$$;
GRANT EXECUTE ON FUNCTION touch_admin_session(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION revoke_admin_session(p_session_id uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  UPDATE admin_sessions SET revoked_at = now()
    WHERE id = p_session_id AND user_id = auth.uid();
$$;
GRANT EXECUTE ON FUNCTION revoke_admin_session(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION password_record(p_hash_hex text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_user uuid := auth.uid();
  v_reused boolean;
BEGIN
  IF v_user IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'unauthenticated');
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM password_history WHERE user_id = v_user AND hash_hex = p_hash_hex
    ORDER BY created_at DESC LIMIT 5
  ) INTO v_reused;
  IF v_reused THEN
    RETURN jsonb_build_object('ok', false, 'error', 'reused');
  END IF;
  INSERT INTO password_history(user_id, hash_hex) VALUES (v_user, p_hash_hex);
  DELETE FROM password_history
    WHERE user_id = v_user
      AND id NOT IN (
        SELECT id FROM password_history WHERE user_id = v_user
          ORDER BY created_at DESC LIMIT 5
      );
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION password_record(text) TO authenticated;

CREATE OR REPLACE FUNCTION record_login_attempt(p_identifier text, p_success boolean, p_ip text, p_user_agent text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_recent_failures int;
BEGIN
  INSERT INTO login_attempts(identifier, success, ip_address, user_agent)
    VALUES (lower(p_identifier), COALESCE(p_success,false), COALESCE(p_ip,''), COALESCE(p_user_agent,''));
  SELECT count(*) INTO v_recent_failures FROM login_attempts
    WHERE identifier = lower(p_identifier)
      AND success = false
      AND created_at > now() - interval '5 minutes';
  RETURN jsonb_build_object('ok', true, 'recent_failures', v_recent_failures);
END;
$$;
GRANT EXECUTE ON FUNCTION record_login_attempt(text,boolean,text,text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION admin_resolve_incident(p_incident_id uuid, p_notes text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  UPDATE driver_incidents
    SET resolved_at = now(), resolution_notes = COALESCE(p_notes,'')
    WHERE id = p_incident_id;
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION admin_resolve_incident(uuid,text) TO authenticated;
