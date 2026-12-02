/*
# Partner statistics: count confirmed bookings only

1. Changes
- `partner_stats(p_token)` now counts bookings, gross amount and commission only for
  bookings with status `confirmed`. Expired, cancelled, refunded or still-pending
  bookings no longer inflate partner totals (aligned with `agent_stats`).

2. Security
- Function body unchanged otherwise (SECURITY DEFINER, fixed search_path, token check).
- No grant changes.
*/

CREATE OR REPLACE FUNCTION public.partner_stats(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_partner_id uuid; v_data jsonb;
BEGIN
SELECT partner_id INTO v_partner_id FROM partner_users WHERE access_token = p_token AND is_active = true;
IF v_partner_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
SELECT jsonb_build_object(
'ok', true,
'partner', (SELECT jsonb_build_object('name', name, 'city', city, 'commission_pct', commission_pct) FROM accommodation_partners WHERE id = v_partner_id),
'count', COUNT(b.*),
'gross', COALESCE(SUM(b.amount),0),
'commission', COALESCE(SUM(b.commission_amount),0),
'payouts', COALESCE((SELECT jsonb_agg(jsonb_build_object(
'period_start', period_start, 'period_end', period_end, 'commission_amount', commission_amount, 'status', status, 'paid_at', paid_at
) ORDER BY period_end DESC) FROM partner_payouts WHERE partner_id = v_partner_id), '[]'::jsonb),
'documents', COALESCE((SELECT jsonb_agg(jsonb_build_object(
'kind', kind, 'label', label, 'url', url, 'expires_at', expires_at
)) FROM partner_documents WHERE partner_id = v_partner_id), '[]'::jsonb)
) INTO v_data
FROM bookings b WHERE b.partner_id = v_partner_id AND b.status = 'confirmed';
RETURN v_data;
END;
$function$;
