-- File: supabase/migrations/010_leave_hostel.sql
-- Dedicated migration for safely leaving hostels and keeping profile states synchronized

-- 1. Ensure created_at and RLS exist on profiles
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT NOW();

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE tablename = 'profiles' AND policyname = 'Users update own profile'
  ) THEN
    CREATE POLICY "Users update own profile" ON profiles FOR UPDATE USING (id = auth.uid());
  END IF;
END $$;

-- 2. Secure RPC to leave the current hostel
-- Resets hostel_id to NULL and resets role to 'student'
DROP FUNCTION IF EXISTS leave_hostel();

CREATE OR REPLACE FUNCTION leave_hostel()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_user_id UUID;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required to leave hostel';
  END IF;

  UPDATE profiles
  SET hostel_id = NULL,
      role = 'student'
  WHERE id = v_user_id;

  RETURN jsonb_build_object(
    'success', true,
    'message', 'Successfully left hostel'
  );
END;
$$;

GRANT EXECUTE ON FUNCTION leave_hostel() TO authenticated;

-- 3. Synchronize get_my_profile to accurately return NULL hostel_id and NULL hostel_name when not in a hostel
-- Uses u.created_at from auth.users to ensure cross-schema compatibility
DROP FUNCTION IF EXISTS get_my_profile();

CREATE OR REPLACE FUNCTION get_my_profile()
RETURNS TABLE (
  id          UUID,
  email       TEXT,
  hostel_id   UUID,
  hostel_name TEXT,
  role        TEXT,
  created_at  TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
AS $$
  SELECT
    p.id,
    COALESCE(u.email, '')::TEXT AS email,
    p.hostel_id,
    h.name::TEXT AS hostel_name,
    p.role::TEXT,
    COALESCE(u.created_at, NOW()) AS created_at
  FROM profiles p
  LEFT JOIN auth.users u ON u.id = p.id
  LEFT JOIN hostels h ON h.id = p.hostel_id
  WHERE p.id = auth.uid();
$$;

GRANT EXECUTE ON FUNCTION get_my_profile() TO authenticated;

-- 4. Update join_hostel to reset role to student upon joining via invite code
DROP FUNCTION IF EXISTS join_hostel(text);

CREATE OR REPLACE FUNCTION join_hostel(code TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_hostel_id UUID;
BEGIN
  SELECT id INTO v_hostel_id FROM hostels WHERE UPPER(invite_code) = UPPER(TRIM(code));
  IF v_hostel_id IS NULL THEN
    RAISE EXCEPTION 'Invalid hostel invite code';
  END IF;

  UPDATE profiles
  SET hostel_id = v_hostel_id,
      role = 'student'
  WHERE id = auth.uid();
END;
$$;

GRANT EXECUTE ON FUNCTION join_hostel(text) TO authenticated;
