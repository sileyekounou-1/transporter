/*
  # F5 - Prevent the public from declaring a payment successful

  1. Problem
     The INSERT policy "Public attaches payment" on `payments` accepted a status
     of 'succeeded' and an amount of zero from any anonymous caller, and did not
     require the payment to belong to a real booking. Anyone could insert a
     fake successful payment row for any booking id.

  2. Changes
     - Replace the write check so a public caller may only create a payment that
       - references an existing booking,
       - carries a strictly positive amount,
       - and has one of the customer-creatable statuses
         ('proof_received', 'initiated', 'pending').
     - Only the payment provider webhook (which uses the service role and
       bypasses row level security) and staff may mark a payment succeeded.

  3. Notes
     1. 'proof_received' is added to the allowed list because the confirmation
        page uses it when a customer uploads a transfer receipt; it was missing
        from the previous check, so that feature was silently failing.
*/

DROP POLICY IF EXISTS "Public attaches payment" ON public.payments;
CREATE POLICY "Public attaches payment"
  ON public.payments FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    COALESCE(amount, 0) > 0
    AND status = ANY (ARRAY['proof_received'::text, 'initiated'::text, 'pending'::text])
    AND EXISTS (SELECT 1 FROM public.bookings b WHERE b.id = payments.booking_id)
  );
