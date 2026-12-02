CREATE OR REPLACE FUNCTION public.register_admin_session(p_fingerprint text, p_user_agent text, p_ip text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$
