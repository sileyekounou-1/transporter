/*
  # F2 - Stop anonymous listing of every booking

  1. Problem
     The policy "Anyone reads bookings by reference" on `bookings` had the
     predicate `true`, so any anonymous visitor using the public API key could
     download every booking: names, WhatsApp numbers, e-mail addresses, travel
     dates and amounts. The name of the policy described an intent the predicate
     never enforced.

  2. Changes
     - Drop the blanket public SELECT policy on `bookings`.
     - Add "Admins read bookings" so the back office keeps working.
     - Add `get_booking_by_reference(p_reference)`, a SECURITY DEFINER function
       that returns exactly one booking (plus its linked return leg and the
       assigned driver id) to a caller who already knows the unguessable
       reference code. This is the only public path to booking data now.

  3. Notes
     1. The confirmation page and the rating page call the new function instead
        of querying the table.
     2. The booking creation forms now generate the booking id and reference
        client side, so they no longer need to read a row back after insert.
*/

DROP POLICY IF EXISTS "Anyone reads bookings by reference" ON public.bookings;

DROP POLICY IF EXISTS "Admins read bookings" ON public.bookings;
CREATE POLICY "Admins read bookings"
  ON public.bookings FOR SELECT
  TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users a WHERE a.user_id = auth.uid()));

CREATE OR REPLACE FUNCTION public.get_booking_by_reference(p_reference text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_b public.bookings%ROWTYPE;
  v_l public.bookings%ROWTYPE;
  v_driver uuid;
  v_found boolean := false;
BEGIN
  IF p_reference IS NULL OR length(btrim(p_reference)) < 8 THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_b FROM public.bookings WHERE reference = btrim(p_reference) LIMIT 1;
  IF v_b.id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_l
  FROM public.bookings
  WHERE (linked_booking_id = v_b.id OR id = v_b.linked_booking_id)
    AND id <> v_b.id
  LIMIT 1;
  v_found := v_l.id IS NOT NULL;

  IF v_b.trip_id IS NOT NULL THEN
    SELECT driver_id INTO v_driver FROM public.trips WHERE id = v_b.trip_id;
  END IF;

  RETURN jsonb_build_object(
    'booking', jsonb_build_object(
      'id', v_b.id,
      'reference', v_b.reference,
      'formula', v_b.formula,
      'direction', v_b.direction,
      'trip_date', v_b.trip_date,
      'departure_time', v_b.departure_time,
      'first_name', v_b.first_name,
      'last_name', v_b.last_name,
      'whatsapp', v_b.whatsapp,
      'amount', v_b.amount,
      'status', v_b.status,
      'location_id', v_b.location_id,
      'trip_id', v_b.trip_id,
      'ticket_valid_from', v_b.ticket_valid_from,
      'ticket_valid_until', v_b.ticket_valid_until,
      'linked_booking_id', v_b.linked_booking_id
    ),
    'linked', CASE WHEN v_found THEN jsonb_build_object(
      'id', v_l.id,
      'reference', v_l.reference,
      'direction', v_l.direction,
      'trip_date', v_l.trip_date,
      'departure_time', v_l.departure_time,
      'amount', v_l.amount,
      'status', v_l.status
    ) ELSE NULL END,
    'driver_id', v_driver
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_booking_by_reference(text) TO anon, authenticated;
