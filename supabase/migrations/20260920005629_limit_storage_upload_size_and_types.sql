/*
  # F12 - Limit upload size and file types on every bucket

  1. Problem
     All six storage buckets had no size limit and no allowed file type list,
     and five of them accept uploads from anonymous visitors whose only write
     check is the bucket name. A visitor could therefore upload files of any
     type and any size (scripts, archives, multi-gigabyte files) straight into
     the project's storage. The browser-side checks in the booking forms do not
     apply to a direct API call.

  2. Changes
     Set a size limit and an explicit image/PDF allow list on each bucket:
     - `id-documents`, `yellow-cards`, `payment-proofs`: 5 MB
     - `incident-attachments`, `driver-docs`, `partner-docs`: 10 MB

  3. Notes
     1. These limits are enforced by the storage service itself, so they apply
        to direct API calls as well as to uploads made through the site.
*/

UPDATE storage.buckets
SET file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/jpeg','image/png','image/webp','image/heic','application/pdf']
WHERE id IN ('id-documents', 'yellow-cards', 'payment-proofs');

UPDATE storage.buckets
SET file_size_limit = 10485760,
    allowed_mime_types = ARRAY['image/jpeg','image/png','image/webp','image/heic','application/pdf']
WHERE id IN ('incident-attachments', 'driver-docs', 'partner-docs');
