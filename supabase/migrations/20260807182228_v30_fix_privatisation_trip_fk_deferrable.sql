-- The bookings_set_trip_id() BEFORE INSERT trigger inserts a trip whose origin_booking_id
-- references the booking row that is not yet persisted. With a non-deferrable FK this fails
-- on every privatisation booking. Make the FK deferrable so it is validated at commit,
-- by which time the booking row exists. Preserves ON DELETE SET NULL.
ALTER TABLE public.trips DROP CONSTRAINT trips_origin_booking_id_fkey;
ALTER TABLE public.trips
  ADD CONSTRAINT trips_origin_booking_id_fkey
  FOREIGN KEY (origin_booking_id) REFERENCES public.bookings(id)
  ON DELETE SET NULL
  DEFERRABLE INITIALLY DEFERRED;
