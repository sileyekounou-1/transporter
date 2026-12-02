/*
  # V7 — Incident RPC accepts attachment path

  1. Update `driver_report_incident` to take an optional attachment path.
  2. Keeps existing signature working via overload-style default.

  Security:
    - Path is a storage key under `incident-attachments`; bucket is private.
    - Only admins can read via signed URL.
*/

CREATE OR REPLACE FUNCTION driver_report_incident(
  p_token text,
  p_trip_id uuid,
  p_kind text,
  p_severity text,
  p_description text,
  p_attachment_url text DEFAULT ''
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_driver_id uuid;
  v_id uuid;
BEGIN
  SELECT driver_id INTO v_driver_id FROM driver_access_tokens
    WHERE token = p_token AND status = 'active';
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;
  INSERT INTO driver_incidents(driver_id, trip_id, kind, severity, description, attachment_url)
    VALUES (
      v_driver_id,
      p_trip_id,
      COALESCE(p_kind,'other'),
      COALESCE(p_severity,'low'),
      COALESCE(p_description,''),
      COALESCE(p_attachment_url,'')
    )
    RETURNING id INTO v_id;
  UPDATE drivers SET incidents_count = COALESCE(incidents_count,0) + 1 WHERE id = v_driver_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$$;

GRANT EXECUTE ON FUNCTION driver_report_incident(text,uuid,text,text,text,text) TO anon, authenticated;
