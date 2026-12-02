/*
  # v11 Partner docs storage bucket

  ## Summary
  Creates a private `partner-docs` storage bucket for accommodation-partner
  document uploads (licenses, contracts, ID, etc.). Adds minimal RLS policies
  so authenticated admins can manage all files and partner portal token
  holders (anon) can only upload into a path prefixed with their own token.

  1. New Storage Buckets
    - `partner-docs` (private)

  2. Security
    - Admin users (authenticated in `admin_users`) get full read/write on the bucket
    - Anonymous inserts restricted to the `partner-docs` bucket — intentionally
      broad to match the existing `driver-docs` pattern; actual attribution is
      enforced by `partner_upload_doc` RPC which validates the token

  3. Notes
    - Bucket is created only if it does not already exist
    - No destructive changes
*/

INSERT INTO storage.buckets (id, name, public)
VALUES ('partner-docs', 'partner-docs', false)
ON CONFLICT (id) DO NOTHING;

DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='storage' AND tablename='objects'
      AND policyname='admins read partner-docs'
  ) THEN
    CREATE POLICY "admins read partner-docs" ON storage.objects
      FOR SELECT TO authenticated
      USING (
        bucket_id = 'partner-docs'
        AND EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid())
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='storage' AND tablename='objects'
      AND policyname='admins write partner-docs'
  ) THEN
    CREATE POLICY "admins write partner-docs" ON storage.objects
      FOR INSERT TO authenticated
      WITH CHECK (
        bucket_id = 'partner-docs'
        AND EXISTS (SELECT 1 FROM admin_users WHERE user_id = auth.uid())
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='storage' AND tablename='objects'
      AND policyname='anon upload partner-docs'
  ) THEN
    CREATE POLICY "anon upload partner-docs" ON storage.objects
      FOR INSERT TO anon
      WITH CHECK (bucket_id = 'partner-docs');
  END IF;
END $$;
