/*
  # V2b - Coupon usage increment RPC
  Provides a safe RPC used by the reservation flow to atomically mark a coupon use.
*/

CREATE OR REPLACE FUNCTION increment_coupon_use(p_coupon_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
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
$$;

GRANT EXECUTE ON FUNCTION increment_coupon_use(uuid) TO anon, authenticated;
