/*
  # F13 - Only let a real, travelled booking be rated, and only once

  1. Problem
     The INSERT policy "Public submits rating" on `ratings` checked only that
     the star values were between 1 and 5. Anyone could post unlimited reviews
     for any driver, for bookings that do not exist, inflating or destroying a
     driver's public rating.

  2. Changes
     - Replace the write check so a review must reference an existing booking
       that is confirmed or completed and whose travel date has passed, and the
       driver named on the review must be the driver of that booking's trip
       (or be left empty).
     - Add a unique index so a booking can only be reviewed once.

  3. Notes
     1. The unique index is only created when the existing data contains no
        duplicate reviews, so this migration never fails on live data.
*/

DROP POLICY IF EXISTS "Public submits rating" ON public.ratings;
CREATE POLICY "Public submits rating"
  ON public.ratings FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    ((driver_rating IS NULL) OR (driver_rating >= 1 AND driver_rating <= 5))
    AND ((service_rating IS NULL) OR (service_rating >= 1 AND service_rating <= 5))
    AND ((punctuality IS NULL) OR (punctuality >= 1 AND punctuality <= 5))
    AND ((comfort IS NULL) OR (comfort >= 1 AND comfort <= 5))
    AND EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = ratings.booking_id
        AND b.status IN ('confirmed', 'completed')
        AND b.trip_date <= CURRENT_DATE
    )
    AND (
      driver_id IS NULL
      OR EXISTS (
        SELECT 1 FROM public.bookings b
        JOIN public.trips tr ON tr.id = b.trip_id
        WHERE b.id = ratings.booking_id AND tr.driver_id = ratings.driver_id
      )
    )
  );

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.ratings WHERE booking_id IS NOT NULL
    GROUP BY booking_id HAVING count(*) > 1
  ) THEN
    CREATE UNIQUE INDEX IF NOT EXISTS ratings_booking_id_unique
      ON public.ratings (booking_id) WHERE booking_id IS NOT NULL;
  END IF;
END $$;
