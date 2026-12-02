CREATE OR REPLACE FUNCTION public.agent_stats(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_agent record; v_data jsonb;
BEGIN
SELECT * INTO v_agent FROM agent_profiles WHERE access_token = p_token AND is_active = true;
IF v_agent.id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
SELECT jsonb_build_object(
'ok', true,
'agent', jsonb_build_object('name', v_agent.name, 'code', v_agent.code, 'commission_pct', v_agent.commission_pct),
'count', COUNT(*),
'confirmed', COUNT(*) FILTER (WHERE status='confirmed'),
'completed', COUNT(*) FILTER (WHERE status='completed'),
'gross', COALESCE(SUM(amount) FILTER (WHERE status IN ('confirmed','completed')), 0),
'commission', COALESCE(SUM(commission_amount) FILTER (WHERE status IN ('confirmed','completed')), 0),
'items', COALESCE(jsonb_agg(jsonb_build_object(
'reference', reference, 'status', status, 'amount', amount, 'trip_date', trip_date,
'direction', direction, 'created_at', created_at, 'commission_amount', commission_amount
) ORDER BY created_at DESC) FILTER (WHERE id IS NOT NULL), '[]'::jsonb)
) INTO v_data
FROM bookings WHERE agent_code = v_agent.code;
RETURN v_data;
END;

$function$
