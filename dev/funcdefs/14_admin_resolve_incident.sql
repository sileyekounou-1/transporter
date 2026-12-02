CREATE OR REPLACE FUNCTION public.admin_resolve_incident(p_incident_id uuid, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id=auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
UPDATE driver_incidents
SET resolved_at = now(), resolution_notes = COALESCE(p_notes,'')
WHERE id = p_incident_id;
RETURN jsonb_build_object('ok', true);
END;

$function$
