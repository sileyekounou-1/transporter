/*
  # F1 - Stop anonymous enumeration of driver access tokens

  1. Problem
     The policy "anon can read by token" on `driver_access_tokens` used the
     predicate `status = 'active'`. That filters by token STATE, not by which
     token the caller presented, so any anonymous visitor could list every live
     driver token and impersonate any driver in the driver portal.

  2. Change
     - Drop the anonymous SELECT policy on `driver_access_tokens`.

  3. Why nothing breaks
     The driver portal never reads this table directly. It validates a typed
     code through `get_driver_by_token(p_token)`, which is SECURITY DEFINER and
     therefore bypasses row level security. Staff keep full access through the
     existing "admins manage tokens" policy.
*/

DROP POLICY IF EXISTS "anon can read by token" ON public.driver_access_tokens;
