-- v25 revert: Restore SECURITY DEFINER functions in public schema (batch 3/3: get_driver_trip_vehicles through touch_admin_session)

CREATE OR REPLACE FUNCTION public.get_driver_trip_vehicles(p_token text, p_trip_id uuid)
 RETURNS TABLE(vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT driver_id INTO v_driver_id
FROM driver_access_tokens
WHERE token = p_token AND revoked_at IS NULL;
IF v_driver_id IS NULL THEN RETURN; END IF;
RETURN QUERY
SELECT t.vehicle_planned_id,
(COALESCE(vp.make,'') || ' ' || COALESCE(vp.model,'') || ' (' || COALESCE(vp.plate,'') || ')')::text,
t.vehicle_actual_id,
(COALESCE(va.make,'') || ' ' || COALESCE(va.model,'') || ' (' || COALESCE(va.plate,'') || ')')::text
FROM trips t
LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
WHERE t.id = p_trip_id AND t.driver_id = v_driver_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_driver_trips(p_token text)
 RETURNS TABLE(trip_id uuid, trip_date date, direction text, departure_time time without time zone, status text, service_type text, is_locked boolean, capacity integer, passenger_count bigint, confirmed_count bigint, vehicle_plate text, vehicle_planned_id uuid, vehicle_planned_label text, vehicle_actual_id uuid, vehicle_actual_label text, preferred_vehicle_id uuid, preferred_vehicle_label text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT dat.driver_id INTO v_driver_id
FROM driver_access_tokens dat
WHERE dat.token = p_token AND dat.status = 'active';
IF v_driver_id IS NULL THEN RETURN; END IF;
RETURN QUERY
SELECT
t.id,
t.trip_date,
t.direction,
t.departure_time,
t.status,
t.service_type,
COALESCE(t.is_locked, false),
COALESCE(t.capacity, 3)::int,
COALESCE((
SELECT SUM(b.passenger_count) FROM bookings b
WHERE b.trip_id = t.id
AND b.formula = t.service_type
AND b.status IN ('confirmed','payment_initiated','pending_payment')
), 0)::bigint,
COALESCE((
SELECT SUM(b.passenger_count) FROM bookings b
WHERE b.trip_id = t.id
AND b.formula = t.service_type
AND b.status = 'confirmed'
), 0)::bigint,
COALESCE(v.plate, '')::text,
t.vehicle_planned_id,
CASE WHEN vp.id IS NULL THEN ''
ELSE (COALESCE(vp.make,'') || ' ' || COALESCE(vp.model,'') || ' (' || COALESCE(vp.plate,'') || ')')
END::text,
t.vehicle_actual_id,
CASE WHEN va.id IS NULL THEN ''
ELSE (COALESCE(va.make,'') || ' ' || COALESCE(va.model,'') || ' (' || COALESCE(va.plate,'') || ')')
END::text,
COALESCE(t.preferred_vehicle_id, ob.vehicle_preference_id),
CASE WHEN vpref.id IS NULL THEN ''
ELSE (COALESCE(vpref.make,'') || ' ' || COALESCE(vpref.model,'') || ' (' || COALESCE(vpref.plate,'') || ')')
END::text
FROM trips t
LEFT JOIN vehicles v  ON v.id = COALESCE(t.vehicle_actual_id, t.vehicle_planned_id)
LEFT JOIN vehicles vp ON vp.id = t.vehicle_planned_id
LEFT JOIN vehicles va ON va.id = t.vehicle_actual_id
LEFT JOIN bookings ob ON ob.id = t.origin_booking_id
LEFT JOIN vehicles vpref ON vpref.id = COALESCE(t.preferred_vehicle_id, ob.vehicle_preference_id)
WHERE t.driver_id = v_driver_id
AND t.trip_date >= current_date - interval '1 day'
ORDER BY t.trip_date ASC, t.departure_time ASC;
END;
$function$;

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
$function$;

CREATE OR REPLACE FUNCTION public.increment_coupon_use(p_coupon_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
UPDATE coupons
SET
uses = uses + 1,
status = CASE WHEN uses + 1 >= COALESCE(max_uses, 1) THEN 'used' ELSE status END
WHERE id = p_coupon_id
AND status = 'active'
AND uses < COALESCE(max_uses, 1)
AND (expires_at IS NULL OR expires_at > now());
END;
$function$;

CREATE OR REPLACE FUNCTION public.moderate_review(p_rating_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
IF NOT EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid()) THEN
RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
END IF;
IF p_status NOT IN ('approved','rejected','flagged','pending') THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_status');
END IF;
UPDATE ratings SET
moderation_status = p_status,
is_public = (p_status = 'approved'),
moderated_at = now(),
moderated_by = auth.uid()
WHERE id = p_rating_id;
RETURN jsonb_build_object('ok', true);
END;
$function$;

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
FROM bookings b WHERE b.partner_id = v_partner_id;
RETURN v_data;
END;
$function$;

CREATE OR REPLACE FUNCTION public.partner_upload_doc(p_token text, p_label text, p_kind text, p_url text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_partner_id uuid;
v_doc_id uuid;
BEGIN
IF p_url IS NULL OR length(trim(p_url)) = 0 THEN
RETURN jsonb_build_object('ok', false, 'error', 'missing_url');
END IF;
SELECT partner_id INTO v_partner_id
FROM partner_users
WHERE access_token = p_token AND is_active = true;
IF v_partner_id IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'invalid_token');
END IF;
INSERT INTO partner_documents(partner_id, kind, label, url)
VALUES (
v_partner_id,
COALESCE(NULLIF(trim(p_kind), ''), 'other'),
COALESCE(trim(p_label), ''),
trim(p_url)
)
RETURNING id INTO v_doc_id;
RETURN jsonb_build_object('ok', true, 'id', v_doc_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.password_record(p_hash_hex text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_user uuid := auth.uid();
v_reused boolean;
BEGIN
IF v_user IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'unauthenticated');
END IF;
SELECT EXISTS (
SELECT 1 FROM password_history WHERE user_id = v_user AND hash_hex = p_hash_hex
ORDER BY created_at DESC LIMIT 5
) INTO v_reused;
IF v_reused THEN
RETURN jsonb_build_object('ok', false, 'error', 'reused');
END IF;
INSERT INTO password_history(user_id, hash_hex) VALUES (v_user, p_hash_hex);
DELETE FROM password_history
WHERE user_id = v_user
AND id NOT IN (
SELECT id FROM password_history WHERE user_id = v_user
ORDER BY created_at DESC LIMIT 5
);
RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.pick_available_driver(p_trip_date date, p_exclude_driver_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_driver_id uuid;
BEGIN
SELECT d.id INTO v_driver_id
FROM drivers d
WHERE d.status = 'active'
AND (p_exclude_driver_id IS NULL OR d.id <> p_exclude_driver_id)
AND NOT EXISTS (
SELECT 1 FROM trips tp
WHERE tp.trip_date = p_trip_date
AND tp.driver_id = d.id
AND tp.is_locked = true
)
ORDER BY (
SELECT COUNT(*) FROM trips tp
WHERE tp.trip_date = p_trip_date AND tp.driver_id = d.id
) ASC, d.created_at ASC
LIMIT 1;
RETURN v_driver_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.pick_available_vehicle(p_trip_date date, p_exclude_vehicle_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_vehicle_id uuid;
BEGIN
SELECT v.id INTO v_vehicle_id
FROM vehicles v
WHERE v.status = 'active'
AND (p_exclude_vehicle_id IS NULL OR v.id <> p_exclude_vehicle_id)
AND NOT EXISTS (
SELECT 1 FROM trips tp
WHERE tp.trip_date = p_trip_date
AND tp.vehicle_planned_id = v.id
AND tp.is_locked = true
)
ORDER BY (
SELECT COUNT(*) FROM trips tp
WHERE tp.trip_date = p_trip_date AND tp.vehicle_planned_id = v.id
) ASC, v.created_at ASC
LIMIT 1;
RETURN v_vehicle_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.prune_old_admin_sessions()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_uid uuid := auth.uid();
BEGIN
IF v_uid IS NULL THEN
RETURN;
END IF;
DELETE FROM admin_sessions
WHERE user_id = v_uid
AND revoked_at IS NOT NULL
AND revoked_at < now() - interval '30 days';
DELETE FROM admin_sessions
WHERE user_id = v_uid
AND id NOT IN (
SELECT id FROM admin_sessions
WHERE user_id = v_uid
ORDER BY last_seen_at DESC
LIMIT 10
);
END;
$function$;

CREATE OR REPLACE FUNCTION public.public_reviews(p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, driver_rating integer, service_rating integer, punctuality integer, comfort integer, comment text, created_at timestamp with time zone, driver_first_name text, driver_last_name text, response text)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
SELECT r.id, r.driver_rating, r.service_rating, r.punctuality, r.comfort,
r.comment, r.created_at, COALESCE(d.first_name,''), COALESCE(d.last_name,''),
COALESCE((SELECT body FROM review_responses rr WHERE rr.rating_id = r.id ORDER BY rr.created_at DESC LIMIT 1), '')
FROM ratings r
LEFT JOIN drivers d ON d.id = r.driver_id
WHERE r.is_public = true AND r.moderation_status = 'approved'
ORDER BY r.created_at DESC
LIMIT COALESCE(p_limit, 20);
$function$;

CREATE OR REPLACE FUNCTION public.rate_limit_hit(p_scope text, p_key text, p_max integer, p_window_seconds integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_row rate_limits;
v_remaining int;
BEGIN
INSERT INTO rate_limits(scope, key, window_start, count)
VALUES (p_scope, p_key, now(), 0)
ON CONFLICT (scope, key) DO NOTHING;
SELECT * INTO v_row FROM rate_limits WHERE scope=p_scope AND key=p_key FOR UPDATE;
IF v_row.window_start < now() - make_interval(secs => p_window_seconds) THEN
UPDATE rate_limits SET window_start = now(), count = 1 WHERE id = v_row.id;
v_remaining := p_max - 1;
ELSE
UPDATE rate_limits SET count = v_row.count + 1 WHERE id = v_row.id;
v_remaining := p_max - (v_row.count + 1);
END IF;
RETURN jsonb_build_object('allowed', v_remaining >= 0, 'remaining', GREATEST(v_remaining, 0));
END;
$function$;

CREATE OR REPLACE FUNCTION public.record_login_attempt(p_identifier text, p_success boolean, p_ip text, p_user_agent text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_recent_failures int;
BEGIN
INSERT INTO login_attempts(identifier, success, ip_address, user_agent)
VALUES (lower(p_identifier), COALESCE(p_success,false), COALESCE(p_ip,''), COALESCE(p_user_agent,''));
SELECT count(*) INTO v_recent_failures FROM login_attempts
WHERE identifier = lower(p_identifier)
AND success = false
AND created_at > now() - interval '5 minutes';
RETURN jsonb_build_object('ok', true, 'recent_failures', v_recent_failures);
END;
$function$;

CREATE OR REPLACE FUNCTION public.register_admin_session(p_fingerprint text, p_user_agent text, p_ip text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
v_user uuid := auth.uid();
v_active int;
v_id uuid;
BEGIN
IF v_user IS NULL THEN
RETURN jsonb_build_object('ok', false, 'error', 'unauthenticated');
END IF;
SELECT count(*) INTO v_active FROM admin_sessions
WHERE user_id = v_user AND revoked_at IS NULL
AND last_seen_at > now() - interval '8 hours';
IF v_active >= 3 THEN
UPDATE admin_sessions SET revoked_at = now()
WHERE id = (
SELECT id FROM admin_sessions
WHERE user_id = v_user AND revoked_at IS NULL
ORDER BY last_seen_at ASC LIMIT 1
);
END IF;
INSERT INTO admin_sessions(user_id, fingerprint, user_agent, ip_address)
VALUES (v_user, COALESCE(p_fingerprint,''), COALESCE(p_user_agent,''), COALESCE(p_ip,''))
RETURNING id INTO v_id;
RETURN jsonb_build_object('ok', true, 'session_id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.revoke_admin_session(p_session_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
UPDATE admin_sessions SET revoked_at = now()
WHERE id = p_session_id AND user_id = auth.uid();
$function$;

CREATE OR REPLACE FUNCTION public.touch_admin_session(p_session_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
UPDATE admin_sessions SET last_seen_at = now() WHERE id = p_session_id AND user_id = auth.uid();
$function$;