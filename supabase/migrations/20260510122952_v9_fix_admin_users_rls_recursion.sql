/*
  # Fix recursive RLS on admin_users

  1. Problem
    - Existing SELECT policy on public.admin_users uses EXISTS (SELECT 1 FROM admin_users ...)
      which recurses into the same table's RLS, causing lookups to return zero rows
      and breaking the admin role check in the frontend.

  2. Changes
    - Drop the recursive "Admins read admin_users" SELECT policy.
    - Add a non-recursive SELECT policy allowing each authenticated user
      to read only their own admin_users row (user_id = auth.uid()).
    - Keep write access implicitly restricted: no INSERT/UPDATE/DELETE policies
      are defined, so only service_role (bypassing RLS) can mutate admin_users.

  3. Security
    - Users can only see their own role row. They cannot enumerate other admins.
    - RLS remains enabled on admin_users.
*/

DROP POLICY IF EXISTS "Admins read admin_users" ON public.admin_users;

CREATE POLICY "Users read own admin_users row"
  ON public.admin_users
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());
