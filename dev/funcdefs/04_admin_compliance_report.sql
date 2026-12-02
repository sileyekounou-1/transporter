CREATE OR REPLACE FUNCTION public.admin_compliance_report(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_data jsonb;
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
SELECT jsonb_build_object(
'period_start', p_from, 'period_end', p_to,
'bookings_total', (SELECT COUNT(*) FROM bookings WHERE trip_date BETWEEN p_from AND p_to),
'bookings_confirmed', (SELECT COUNT(*) FROM bookings WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to),
'incidents', (SELECT COUNT(*) FROM driver_incidents WHERE reported_at BETWEEN p_from AND p_to + 1),
'audit_events', (SELECT COUNT(*) FROM audit_logs WHERE created_at BETWEEN p_from AND p_to + 1),
'revenue', (SELECT COALESCE(SUM(amount),0) FROM bookings WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to),
'ratings_pending_moderation', (SELECT COUNT(*) FROM ratings WHERE moderation_status = 'pending'),
'yellow_card_missing', (SELECT COUNT(*) FROM bookings WHERE has_yellow_card = false AND status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to)
) INTO v_data;
INSERT INTO compliance_reports(period_start, period_end, kind, data, generated_by)
VALUES (p_from, p_to, 'custom', v_data, auth.uid());
RETURN v_data;
END;

$function$
