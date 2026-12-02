CREATE OR REPLACE FUNCTION public.get_trip_live_stats(p_trip_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_role text;
v_result jsonb;
BEGIN
SELECT role INTO v_role FROM admin_users WHERE user_id = auth.uid();
IF v_role IS NULL OR v_role NOT IN ('super_admin', 'admin') THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;

SELECT jsonb_build_object(
'total', COUNT(*),
'confirmed', COUNT(*) FILTER (WHERE status='confirmed'),
'checked_in', COUNT(*) FILTER (WHERE ticket_used_at IS NOT NULL),
'scanned', COUNT(*) FILTER (WHERE ticket_scanned_by IS NOT NULL)
) INTO v_result
FROM bookings WHERE trip_id = p_trip_id;

RETURN v_result;
END;
$function$
