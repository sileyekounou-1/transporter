CREATE OR REPLACE FUNCTION public.anonymise_booking(p_reference text, p_whatsapp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_id uuid;
BEGIN
SELECT id INTO v_id FROM bookings
WHERE reference = p_reference AND whatsapp = p_whatsapp
LIMIT 1;
IF v_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'not_found');
END IF;
UPDATE bookings SET
first_name = 'Anonymised',
last_name = v_id::text,
nationality = '',
whatsapp = '',
email = '',
emergency_contact = '',
notes = '',
id_document_url = '',
yellow_card_url = '',
updated_at = now()
WHERE id = v_id;
INSERT INTO audit_logs(action, resource, resource_id, metadata, success)
VALUES ('booking.anonymise', 'bookings', v_id::text, '{}'::jsonb, true);
RETURN jsonb_build_object('ok', true);
END;

$function$
