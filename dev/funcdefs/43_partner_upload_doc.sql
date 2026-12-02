CREATE OR REPLACE FUNCTION public.partner_upload_doc(p_token text, p_label text, p_kind text, p_url text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$
