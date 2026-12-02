CREATE OR REPLACE FUNCTION public.rate_limit_hit(p_scope text, p_key text, p_max integer, p_window_seconds integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_row rate_limits;
v_remaining int;
BEGIN
INSERT INTO rate_limits(scope, key, window_start, count)
VALUES (p_scope, p_key, now(), 0)
ON CONFLICT (scope, key) DO NOTHING;
SELECT * INTO v_row FROM rate_limits WHERE scope=p_scope AND key=p_key FOR UPDATE;
IF v_row.window_start < now() - make_interval(secs => p_window_seconds) THEN
UPDATE rate_limits SET window_start = now(), count = 1 WHERE id = v_row.id;
v_remaining := p_max - 1;
ELSE
UPDATE rate_limits SET count = v_row.count + 1 WHERE id = v_row.id;
v_remaining := p_max - (v_row.count + 1);
END IF;
RETURN jsonb_build_object('allowed', v_remaining >= 0, 'remaining', GREATEST(v_remaining, 0));
END;
$function$
