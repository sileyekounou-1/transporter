/*
# v42b - Fix coupon consumption when no coupon is used

`enforce_covoiturage_amount` read a record variable that is never assigned when the booking
has no coupon, which made every coupon-less covoiturage booking fail. The coupon id is now
kept in a plain uuid variable. Behaviour is otherwise identical to v42.
*/
CREATE OR REPLACE FUNCTION public.enforce_covoiturage_amount()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE
v_cfg jsonb; v_base integer; v_urgent integer; v_count integer; v_gross integer;
v_discount integer := 0; v_allowed integer := 0; v_c record; v_coupon_id uuid;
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
  -- Row lock makes the uses < max_uses check and the increment atomic.
  SELECT * INTO v_c FROM public.coupons
  WHERE code = upper(btrim(NEW.coupon_code))
    AND status = 'active'
    AND (expires_at IS NULL OR expires_at > now())
    AND COALESCE(uses, 0) < COALESCE(max_uses, 1)
    AND COALESCE(min_amount, 0) <= v_gross
  LIMIT 1
  FOR UPDATE;

  IF FOUND
     AND (v_c.client_whatsapp IS NULL OR v_c.client_whatsapp = ''
          OR v_c.client_whatsapp = btrim(COALESCE(NEW.whatsapp, ''))) THEN
    v_coupon_id := v_c.id;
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

IF v_discount > 0 AND v_coupon_id IS NOT NULL THEN
  UPDATE coupons
  SET uses = COALESCE(uses, 0) + 1,
      status = CASE WHEN COALESCE(uses, 0) + 1 >= COALESCE(max_uses, 1) THEN 'used' ELSE status END
  WHERE id = v_coupon_id;
END IF;

NEW.discount_amount := v_discount;
NEW.amount := GREATEST(v_gross - v_discount, 0);
RETURN NEW;
END;
$function$;
