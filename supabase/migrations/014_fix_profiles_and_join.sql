-- File: supabase/migrations/014_fix_profiles_and_join.sql
-- Fixes missing user profiles on signup and ensures join_hostel creates/links profile properly.

-- 1. Ensure trigger on auth.users automatically creates a profile on signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, role)
  VALUES (NEW.id, 'student')
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();

-- 2. Backfill profiles for any existing auth.users without a profile
INSERT INTO public.profiles (id, role)
SELECT id, 'student'
FROM auth.users
ON CONFLICT (id) DO NOTHING;

-- 3. Upgrade join_hostel to upsert profile and return clear errors
CREATE OR REPLACE FUNCTION join_hostel(code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_hostel_id UUID;
  v_hostel_name TEXT;
  v_clean_code TEXT;
  v_user_id UUID;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required to join a hostel. Please sign in again.';
  END IF;

  v_clean_code := UPPER(TRIM(code));
  IF v_clean_code IS NULL OR LENGTH(v_clean_code) = 0 THEN
    RAISE EXCEPTION 'Please provide a valid hostel invite code.';
  END IF;

  -- Match against invite_code, join_code, or code
  BEGIN
    SELECT id, name INTO v_hostel_id, v_hostel_name
    FROM hostels
    WHERE UPPER(COALESCE(invite_code, '')) = v_clean_code
    LIMIT 1;
  EXCEPTION WHEN undefined_column THEN
    v_hostel_id := NULL;
  END;

  IF v_hostel_id IS NULL THEN
    BEGIN
      SELECT id, name INTO v_hostel_id, v_hostel_name
      FROM hostels
      WHERE UPPER(COALESCE(join_code, '')) = v_clean_code
      LIMIT 1;
    EXCEPTION WHEN undefined_column THEN
      v_hostel_id := NULL;
    END;
  END IF;

  IF v_hostel_id IS NULL THEN
    RAISE EXCEPTION 'Hostel with invite code "%" does not exist. Please check with your hostel admin.', v_clean_code;
  END IF;

  -- Ensure profile exists and set hostel_id (preserving role if already admin)
  INSERT INTO public.profiles (id, hostel_id, role)
  VALUES (v_user_id, v_hostel_id, 'student')
  ON CONFLICT (id) DO UPDATE
  SET hostel_id = v_hostel_id;

  RETURN jsonb_build_object(
    'success', true,
    'hostel_id', v_hostel_id,
    'hostel_name', v_hostel_name
  );
END;
$$;

-- 4. Ensure RLS policies allow authenticated users to manage their own profile
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE tablename = 'profiles' AND policyname = 'Users insert own profile'
  ) THEN
    CREATE POLICY "Users insert own profile" ON profiles FOR INSERT WITH CHECK (id = auth.uid());
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE tablename = 'profiles' AND policyname = 'Users update own profile'
  ) THEN
    CREATE POLICY "Users update own profile" ON profiles FOR UPDATE USING (id = auth.uid());
  END IF;
END $$;
