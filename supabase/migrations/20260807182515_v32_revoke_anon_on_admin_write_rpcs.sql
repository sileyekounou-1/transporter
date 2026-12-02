-- Least privilege: the admin write RPCs mutate money and pickup data. They already reject
-- non-admins internally, but anon has no legitimate reason to call them. Restrict to authenticated.
REVOKE EXECUTE ON FUNCTION public.admin_set_vehicle_price(uuid, integer) FROM anon;
REVOKE EXECUTE ON FUNCTION public.admin_update_booking_pickup(uuid, text, text, text, double precision, double precision, text) FROM anon;
