CREATE OR REPLACE FUNCTION public.admin_revenue_breakdown(p_from date, p_to date)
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
'by_formula', (SELECT jsonb_object_agg(formula, total) FROM (
SELECT formula, SUM(amount) AS total FROM bookings
WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to
GROUP BY formula
) x),
'by_direction', (SELECT jsonb_object_agg(direction, total) FROM (
SELECT direction, SUM(amount) AS total FROM bookings
WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to
GROUP BY direction
) x),
'by_day', (SELECT jsonb_agg(jsonb_build_object('day', d, 'total', total) ORDER BY d) FROM (
SELECT trip_date AS d, SUM(amount) AS total FROM bookings
WHERE status IN ('confirmed','completed') AND trip_date BETWEEN p_from AND p_to
GROUP BY trip_date
) x)
) INTO v_result;

RETURN v_result;
END;

$function$
