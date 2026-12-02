CREATE OR REPLACE FUNCTION public.password_record(p_hash_hex text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$
