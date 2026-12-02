CREATE OR REPLACE FUNCTION public.export_booking_data(p_reference text, p_whatsapp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_data jsonb;
BEGIN
SELECT to_jsonb(b.*) INTO v_data
FROM bookings b
WHERE b.reference = p_reference AND b.whatsapp = p_whatsapp
LIMIT 1;
IF v_data IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_found');
END IF;
RETURN jsonb_build_object('ok', true, 'booking', v_data);
END;
$function$
