/*
  # V5: Driver availability toggle RPC

  1. Changes
    - Drop and recreate `get_driver_by_token` to include availability
    - Add `driver_set_available(token, boolean)` RPC for token-auth availability toggle
  2. Security
    - SECURITY DEFINER with explicit search_path
    - Access gated by driver_access_tokens table
*/

DROP FUNCTION IF EXISTS get_driver_by_token(text);

CREATE OR REPLACE FUNCTION get_driver_by_token(p_token text)
RETURNS TABLE (driver_id uuid, first_name text, last_name text, whatsapp text, rating_avg numeric, rating_count int, available boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE driver_access_tokens SET last_used_at = now()
    WHERE token = p_token AND status = 'active';

  RETURN QUERY
  SELECT d.id, d.first_name, d.last_name, d.whatsapp, d.rating_avg, d.rating_count, COALESCE(d.available, true)
  FROM driver_access_tokens t
  JOIN drivers d ON d.id = t.driver_id
  WHERE t.token = p_token AND t.status = 'active';
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_by_token(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION driver_set_available(p_token text, p_available boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_driver_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id FROM driver_access_tokens
    WHERE token = p_token AND status = 'active';
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  UPDATE drivers SET available = COALESCE(p_available, true) WHERE id = v_driver_id;
  RETURN jsonb_build_object('ok', true);
END;
$$;
GRANT EXECUTE ON FUNCTION driver_set_available(text, boolean) TO anon, authenticated;
