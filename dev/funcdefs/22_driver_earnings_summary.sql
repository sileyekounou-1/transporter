CREATE OR REPLACE FUNCTION public.driver_earnings_summary(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_driver_id uuid; v_data jsonb;
BEGIN
SELECT driver_id INTO v_driver_id FROM driver_access_tokens
WHERE token = p_token AND status = 'active';
IF v_driver_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
SELECT jsonb_build_object(
'ok', true,
'total_pending', COALESCE(SUM(CASE WHEN status='pending' THEN amount ELSE 0 END),0),
'total_paid', COALESCE(SUM(CASE WHEN status='paid' THEN amount ELSE 0 END),0),
'this_month', COALESCE(SUM(CASE WHEN created_at >= date_trunc('month', now()) THEN amount ELSE 0 END),0),
'items', COALESCE(jsonb_agg(jsonb_build_object(
'id', id, 'amount', amount, 'status', status, 'created_at', created_at, 'paid_at', paid_at, 'note', note
) ORDER BY created_at DESC) FILTER (WHERE id IS NOT NULL), '[]'::jsonb)
) INTO v_data
FROM driver_earnings
WHERE driver_id = v_driver_id;
RETURN v_data;
END;

$function$
