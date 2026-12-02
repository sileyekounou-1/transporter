/*
  # F6 - Require staff rights to change a vehicle price

  1. Problem
     `admin_set_vehicle_price` is a SECURITY DEFINER function executable by the
     `authenticated` role, and its body contained no check that the caller is
     actually a member of staff. Because the sign-up form is open to the
     internet, anybody could create an account and reprice any vehicle.
     The function also had a mutable search_path.

  2. Changes
     - Add an explicit staff check at the top of the function.
     - Pin `search_path` to `public`.
     - Revoke EXECUTE from `anon`; keep it for `authenticated` (the check inside
       now decides).

  3. Notes
     1. The minimum price rule of 35 000 FCFA is preserved unchanged.
*/

CREATE OR REPLACE FUNCTION public.admin_set_vehicle_price(p_vehicle_id uuid, p_price integer)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_users a
    WHERE a.user_id = auth.uid()
      AND a.role IN ('super_admin', 'admin')
  ) THEN
    RAISE EXCEPTION 'forbidden';
  END IF;

  IF p_price < 35000 THEN
    RAISE EXCEPTION 'Prix minimum : 35 000 FCFA';
  END IF;

  UPDATE public.vehicles SET privatisation_price = p_price WHERE id = p_vehicle_id;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.admin_set_vehicle_price(uuid, integer) FROM anon;
GRANT EXECUTE ON FUNCTION public.admin_set_vehicle_price(uuid, integer) TO authenticated;
