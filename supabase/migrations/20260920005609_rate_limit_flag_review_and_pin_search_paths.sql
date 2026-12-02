/*
  # F16, F18 - Rate limit review flagging and pin two routine lookup paths

  1. Problems
     - `flag_review` incremented a review's flag counter on every call with no
       limit, so one anonymous caller could bury any public review by flagging
       it in a loop until moderation hid it.
     - `check_trip_availability` and `list_disabled_days_public` are SECURITY
       DEFINER but ran with a mutable `search_path`, the pattern Supabase's own
       linter flags because it can allow a caller-controlled schema to shadow
       the objects the function references.

  2. Changes
     - `flag_review` now consults the existing `rate_limit_hit` limiter and
       accepts at most 5 flags per review per hour, returning
       `{ok: false, error: 'rate_limited'}` beyond that.
     - Both read-only routines now pin `search_path` to `public`.

  3. Notes
     1. The return shape of `flag_review` is unchanged for the success case, so
        the moderation UI keeps working.
*/

CREATE OR REPLACE FUNCTION public.flag_review(p_rating_id uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  v_limit jsonb;
BEGIN
  IF p_rating_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_rating');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.ratings WHERE id = p_rating_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_rating');
  END IF;

  v_limit := public.rate_limit_hit('flag_review', p_rating_id::text, 5, 3600);
  IF NOT COALESCE((v_limit->>'allowed')::boolean, false) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'rate_limited');
  END IF;

  INSERT INTO public.review_flags(rating_id, reason)
  VALUES (p_rating_id, left(COALESCE(p_reason, ''), 500));

  UPDATE public.ratings
  SET flag_count = COALESCE(flag_count, 0) + 1
  WHERE id = p_rating_id;

  RETURN jsonb_build_object('ok', true);
END;
$function$;

ALTER FUNCTION public.check_trip_availability(text, date, integer, text, text) SET search_path = public;
ALTER FUNCTION public.list_disabled_days_public(date, date) SET search_path = public;
