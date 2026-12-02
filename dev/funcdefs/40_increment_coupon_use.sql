CREATE OR REPLACE FUNCTION public.increment_coupon_use(p_coupon_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
UPDATE coupons
SET
uses = uses + 1,
status = CASE WHEN uses + 1 >= COALESCE(max_uses, 1) THEN 'used' ELSE status END
WHERE id = p_coupon_id
AND status = 'active'
AND uses < COALESCE(max_uses, 1)
AND (expires_at IS NULL OR expires_at > now());
END;
$function$
