-- v25 revert: Drop the private schema and all its functions
-- The public schema now has the original SECURITY DEFINER functions restored
DROP SCHEMA IF EXISTS private CASCADE;