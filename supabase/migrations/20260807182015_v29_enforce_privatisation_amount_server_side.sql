-- Anti price-tampering: force privatisation booking amount to the vehicle's server-side price.
-- The client-supplied amount is untrusted; RLS only checked amount >= 0.
CREATE OR REPLACE FUNCTION public.enforce_privatisation_amount()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'public'
AS $$
DECLARE
  v_price integer;
BEGIN
  IF NEW.formula = 'privatisation' THEN
    IF NEW.vehicle_preference_id IS NULL THEN
      RAISE EXCEPTION 'privatisation_requires_vehicle';
    END IF;
    SELECT privatisation_price INTO v_price
    FROM vehicles
    WHERE id = NEW.vehicle_preference_id AND status = 'active';
    IF v_price IS NULL THEN
      RAISE EXCEPTION 'invalid_vehicle_for_privatisation';
    END IF;
    -- Override whatever the client sent.
    NEW.amount := v_price;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS bookings_enforce_privatisation_amount ON public.bookings;
CREATE TRIGGER bookings_enforce_privatisation_amount
  BEFORE INSERT ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.enforce_privatisation_amount();
