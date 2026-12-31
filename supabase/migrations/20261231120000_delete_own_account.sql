-- ============================================================
-- Repster — Let users delete their own account from the app
-- ------------------------------------------------------------
-- Google Play and the App Store both require account deletion to start
-- inside the app. Training data follows `auth.users` by cascade.
--
-- Support messages are kept on purpose (privacy policy, section 8), so they
-- are detached first: their foreign key has no ON DELETE action and would
-- otherwise block the deletion.
--
-- The avatar is a storage object, out of SQL's reach: the app removes it
-- before calling this.
-- ============================================================

CREATE OR REPLACE FUNCTION public.delete_own_account()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  uid UUID := auth.uid();
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'delete_own_account: not signed in'
      USING ERRCODE = '42501';
  END IF;

  UPDATE public.contact_requests SET user_id = NULL WHERE user_id = uid;
  DELETE FROM auth.users WHERE id = uid;
END;
$$;

REVOKE ALL ON FUNCTION public.delete_own_account() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.delete_own_account() FROM anon;
GRANT EXECUTE ON FUNCTION public.delete_own_account() TO authenticated;
