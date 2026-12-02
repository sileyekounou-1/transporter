CREATE OR REPLACE FUNCTION public.flag_review(p_rating_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
INSERT INTO review_flags(rating_id, reason) VALUES (p_rating_id, COALESCE(p_reason,''));
UPDATE ratings SET flag_count = COALESCE(flag_count,0) + 1 WHERE id = p_rating_id;
RETURN jsonb_build_object('ok', true);
END;
$function$
