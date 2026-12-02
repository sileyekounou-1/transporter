CREATE OR REPLACE FUNCTION public.admin_bulk_update_bookings(p_ids uuid[], p_status text)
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
IF p_status NOT IN ('confirmed','cancelled','completed','no_show','expired') THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_status');
END IF;
UPDATE bookings SET status = p_status, updated_at = now() WHERE id = ANY(p_ids);
GET DIAGNOSTICS v_count = ROW_COUNT;
RETURN jsonb_build_object('ok', true, 'count', v_count);
END;

$function$
