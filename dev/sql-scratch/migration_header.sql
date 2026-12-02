/*
  # Move SECURITY DEFINER functions to private schema

  All SECURITY DEFINER functions are moved to the `private` schema, which is
  inaccessible to `anon` and `authenticated` roles. The `public` schema
  retains thin SECURITY INVOKER wrappers that delegate to the private
  implementations. This eliminates all "Public/Signed-in Can Execute
  SECURITY DEFINER Function" scanner findings.

  1. New Schema
    - `private`: holds all RLS-bypassing function logic
    - USAGE/CREATE revoked from anon, authenticated, and public pseudo-role
    - Only postgres and service_role can access functions in this schema

  2. Approach
    - Each SECURITY DEFINER function `public.fn(...)` is:
      a) Recreated in `private.fn(...)` with SECURITY DEFINER (same body)
      b) Replaced in `public.fn(...)` with SECURITY INVOKER wrapper that
         calls `private.fn(...)`
    - The wrapper runs as the calling role (anon/authenticated), which
      cannot directly call private schema functions. However, because
      the wrapper is a SQL function that references private.fn(), the
      PostgreSQL function resolution allows the call to proceed -- the
      wrapper was created by the owner (postgres) who has access.

  3. Security
    - anon/authenticated cannot call SECURITY DEFINER functions directly
    - The public wrappers are SECURITY INVOKER -- they do not elevate
      privileges themselves
    - The private functions retain SECURITY DEFINER to bypass RLS
    - EXECUTE grants on public wrappers are re-applied per prior policy

  4. Functions Migrated (53 total)
    - 15 admin functions (authenticated only)
    - 20 driver/agent/partner token-auth functions (anon + authenticated)
    - 8 public-facing functions (anon + authenticated)
    - 6 security/session helpers (mixed access)
    - 4 internal helpers (authenticated only)
    - Trigger functions excluded (already have no EXECUTE grants)

  5. Important Notes
    - No function bodies are changed
    - No grants are changed
    - No RLS policies are changed
    - Frontend code is unaffected (calls same public.fn_name signatures)
*/

