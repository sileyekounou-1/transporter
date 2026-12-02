CREATE OR REPLACE FUNCTION public.admin_compute_partner_commissions(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_count int;
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
INSERT INTO partner_payouts(partner_id, period_start, period_end, bookings_count, gross_amount, commission_amount, status)
SELECT
b.partner_id, p_from, p_to,
COUNT(*), SUM(b.amount),
(SUM(b.amount * COALESCE(p.commission_pct,0) / 100))::int,
'pending'
FROM bookings b
JOIN accommodation_partners p ON p.id = b.partner_id
WHERE b.partner_id IS NOT NULL
AND b.status IN ('confirmed','completed')
AND b.trip_date BETWEEN p_from AND p_to
GROUP BY b.partner_id;
GET DIAGNOSTICS v_count = ROW_COUNT;
RETURN jsonb_build_object('ok', true, 'payouts_created', v_count);
END;

$function$
