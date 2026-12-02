/*
  # F7 - Compute the carpool price on the server

  1. Problem
     For the `covoiturage` formula the booking price was computed entirely in
     the browser and sent in the insert. The row level security check only
     required `amount >= 0`, so anyone could book a seat for 0 FCFA, and could
     also claim an arbitrary `discount_amount` with a coupon code that did not
     exist. The `privatisation` formula already had a server-side price trigger;
     carpooling did not.

  2. Changes
     - Add the `covoiturage_pricing` entry to `app_settings` holding the base
       seat price and the urgency surcharge, so staff can change prices without
       a code change.
     - Add `enforce_covoiturage_amount()`, a BEFORE INSERT trigger on `bookings`
       that recomputes `amount` for carpool bookings from those settings and the
       passenger count, and that caps `discount_amount` at the value of a real,
       active, unexpired coupon matching the submitted code. Any unmatched
       coupon code yields a zero discount.

  3. Notes
     1. The trigger overrides whatever the browser sent, so the displayed price
        and the charged price can no longer diverge.
     2. Round trips are inserted as two rows, each priced independently, which
        the trigger handles naturally.
*/

INSERT INTO public.app_settings (key, value)
VALUES ('covoiturage_pricing', '{"base_price": 10000, "urgent_surcharge": 5000}'::jsonb)
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public.enforce_covoiturage_amount()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_cfg jsonb;
  v_base integer;
  v_urgent integer;
  v_count integer;
  v_gross integer;
  v_discount integer := 0;
  v_allowed integer := 0;
  v_c record;
BEGIN
  IF NEW.formula IS DISTINCT FROM 'covoiturage' THEN
    RETURN NEW;
  END IF;

  SELECT value INTO v_cfg FROM public.app_settings WHERE key = 'covoiturage_pricing';
  v_base := COALESCE((v_cfg->>'base_price')::integer, 10000);
  v_urgent := COALESCE((v_cfg->>'urgent_surcharge')::integer, 5000);

  v_count := GREATEST(COALESCE(NEW.passenger_count, 1), 1);
  v_gross := v_base * v_count;
  IF COALESCE(NEW.urgent, false) THEN
    v_gross := v_gross + (v_urgent * v_count);
  END IF;

  IF COALESCE(btrim(NEW.coupon_code), '') <> '' THEN
    SELECT * INTO v_c
    FROM public.coupons
    WHERE code = upper(btrim(NEW.coupon_code))
      AND status = 'active'
      AND (expires_at IS NULL OR expires_at > now())
      AND COALESCE(uses, 0) < COALESCE(max_uses, 1)
      AND COALESCE(min_amount, 0) <= v_gross
    LIMIT 1;

    IF v_c.id IS NOT NULL
       AND (v_c.client_whatsapp IS NULL
            OR v_c.client_whatsapp = ''
            OR v_c.client_whatsapp = btrim(COALESCE(NEW.whatsapp, ''))) THEN
      IF v_c.type = 'percentage' THEN
        v_allowed := round(v_gross * COALESCE(v_c.value, 0)::numeric / 100)::integer;
      ELSIF v_c.type = 'fixed' THEN
        v_allowed := COALESCE(v_c.value, 0);
      ELSIF v_c.type = 'free_trip' THEN
        v_allowed := v_gross;
      END IF;
    END IF;
  END IF;

  v_discount := LEAST(GREATEST(COALESCE(NEW.discount_amount, 0), 0), GREATEST(v_allowed, 0));
  v_discount := LEAST(v_discount, v_gross);

  NEW.discount_amount := v_discount;
  NEW.amount := GREATEST(v_gross - v_discount, 0);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_covoiturage_amount ON public.bookings;
CREATE TRIGGER trg_enforce_covoiturage_amount
  BEFORE INSERT ON public.bookings
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_covoiturage_amount();
