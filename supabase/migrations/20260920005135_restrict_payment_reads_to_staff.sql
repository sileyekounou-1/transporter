/*
  # F3 - Stop anonymous reads of payment records

  1. Problem
     The policy "Anyone reads payments" on `payments` used the predicate `true`,
     publishing every payment row (amount, method, provider reference, proof
     note and proof file path) to any anonymous caller of the public API.

  2. Changes
     - Drop the blanket public SELECT policy on `payments`.
     - Add "Admins read payments" so the back office keeps its visibility.

  3. Notes
     1. No page in the customer-facing site reads this table; the confirmation
        page only inserts a payment proof. Nothing in the app loses data access.
*/

DROP POLICY IF EXISTS "Anyone reads payments" ON public.payments;

DROP POLICY IF EXISTS "Admins read payments" ON public.payments;
CREATE POLICY "Admins read payments"
  ON public.payments FOR SELECT
  TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users a WHERE a.user_id = auth.uid()));
