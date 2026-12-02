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
$function$
