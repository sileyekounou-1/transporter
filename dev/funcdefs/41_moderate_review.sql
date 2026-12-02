CREATE OR REPLACE FUNCTION public.moderate_review(p_rating_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
IF p_status NOT IN ('approved','rejected','flagged','pending') THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_status');
END IF;
UPDATE ratings SET
moderation_status = p_status,
is_public = (p_status = 'approved'),
moderated_at = now(),
moderated_by = auth.uid()
WHERE id = p_rating_id;
RETURN jsonb_build_object('ok', true);
END;
$function$
