/*
  # Prune old admin sessions

  1. New Functions
    - `prune_old_admin_sessions()` -- Cleans up the admin_sessions table for the
      calling user. Deletes revoked sessions older than 30 days and keeps only the
      10 most recent sessions per user (deleting any surplus).

  2. Security
    - Uses SECURITY DEFINER to bypass RLS for the cleanup
    - Scoped to the calling user only (auth.uid())
    - Safe to call repeatedly (idempotent)

  3. Important Notes
    - This limits stored sessions to 10 per user to keep memory/storage lean
    - Revoked sessions older than 30 days are always removed
    - Active (non-revoked) sessions beyond the top 10 are also removed
*/

CREATE OR REPLACE FUNCTION prune_old_admin_sessions()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;

  -- Delete revoked sessions older than 30 days
  DELETE FROM admin_sessions
  WHERE user_id = v_uid
    AND revoked_at IS NOT NULL
    AND revoked_at < now() - interval '30 days';

  -- Keep only the 10 most recent sessions (by last_seen_at)
  DELETE FROM admin_sessions
  WHERE user_id = v_uid
    AND id NOT IN (
      SELECT id FROM admin_sessions
      WHERE user_id = v_uid
      ORDER BY last_seen_at DESC
      LIMIT 10
    );
END;
$$;
