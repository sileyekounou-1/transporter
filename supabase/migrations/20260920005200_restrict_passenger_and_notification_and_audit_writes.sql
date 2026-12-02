/*
  # F9, F10, F11 - Close three public data surfaces

  1. Problems
     - `booking_passengers`: the policy "anon reads passengers" had the
       predicate `true`, publishing the names and WhatsApp numbers of every
       co-traveller to anonymous callers.
     - `notifications`: the policy "Public queues pending notification" let any
       anonymous caller queue an unlimited number of e-mail or WhatsApp messages
       to any recipient, using the company as the sender.
     - `audit_logs`: the policy "Public appends audit log" let any anonymous
       caller write arbitrary rows into the audit trail, so the record of what
       happened could be flooded or poisoned by an outsider.

  2. Changes
     - Drop the public SELECT policy on `booking_passengers`; add a staff read
       policy so the back office keeps working.
     - Drop the public INSERT policy on `notifications`. Server-side jobs use
       the service role and are unaffected.
     - Drop the public INSERT policy on `audit_logs` and replace it with a
       staff-only insert policy.

  3. Notes
     1. The existing insert policy on `booking_passengers` already requires the
        referenced booking to exist, so group bookings continue to work.
     2. The browser helper that wrote audit entries now does nothing for
        visitors; audit entries written by the back office and by server-side
        routines are unaffected.
*/

DROP POLICY IF EXISTS "anon reads passengers" ON public.booking_passengers;

DROP POLICY IF EXISTS "Admins read passengers" ON public.booking_passengers;
CREATE POLICY "Admins read passengers"
  ON public.booking_passengers FOR SELECT
  TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users a WHERE a.user_id = auth.uid()));

DROP POLICY IF EXISTS "Public queues pending notification" ON public.notifications;

DROP POLICY IF EXISTS "Public appends audit log" ON public.audit_logs;

DROP POLICY IF EXISTS "Admins append audit log" ON public.audit_logs;
CREATE POLICY "Admins append audit log"
  ON public.audit_logs FOR INSERT
  TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_users a WHERE a.user_id = auth.uid()));
