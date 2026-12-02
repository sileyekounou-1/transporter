/*
  # v11 Partner self-service document upload RPC

  ## Summary
  Adds a `partner_upload_doc` RPC so accommodation partners (authenticated via
  their portal access token) can register a document they uploaded to Supabase
  Storage. The storage upload itself is done client-side into the
  `partner-docs` bucket; this function simply validates the token and inserts
  a row into `partner_documents` with the storage path.

  1. New Functions
    - `partner_upload_doc(p_token text, p_label text, p_kind text, p_url text)` -
      Validates the partner token via `partner_users`, inserts into
      `partner_documents`, returns `{ok, id}` or `{ok:false, error}`.

  2. Security
    - SECURITY DEFINER with `search_path = public`
    - Looks up partner_id from `partner_users` where `access_token = p_token`
      and `is_active = true` — so only valid tokens can register documents
    - Granted to `anon, authenticated` so token holders can use it without
      Supabase Auth login

  3. Notes
    - Does NOT create or modify any tables; only a function
    - Does NOT grant write access to `partner_documents` directly; all writes
      still go through this SECURITY DEFINER function
*/

CREATE OR REPLACE FUNCTION partner_upload_doc(
  p_token text,
  p_label text,
  p_kind text,
  p_url text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_partner_id uuid;
  v_doc_id uuid;
BEGIN
  IF p_url IS NULL OR length(trim(p_url)) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_url');
  END IF;

  SELECT partner_id INTO v_partner_id
  FROM partner_users
  WHERE access_token = p_token AND is_active = true;

  IF v_partner_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
  END IF;

  INSERT INTO partner_documents(partner_id, kind, label, url)
  VALUES (
    v_partner_id,
    COALESCE(NULLIF(trim(p_kind), ''), 'other'),
    COALESCE(trim(p_label), ''),
    trim(p_url)
  )
  RETURNING id INTO v_doc_id;

  RETURN jsonb_build_object('ok', true, 'id', v_doc_id);
END;
$$;

GRANT EXECUTE ON FUNCTION partner_upload_doc(text, text, text, text)
  TO anon, authenticated;
