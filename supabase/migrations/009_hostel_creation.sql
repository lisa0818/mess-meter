-- File: supabase/migrations/009_hostel_creation.sql
-- In-app hostel creation function and security policies

-- Ensure join_code (if present) is NOT NULL safe
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 
    FROM information_schema.columns 
    WHERE table_name = 'hostels' AND column_name = 'join_code'
  ) THEN
    ALTER TABLE hostels ALTER COLUMN join_code DROP NOT NULL;
  END IF;
END $$;

-- Ensure invite_code column exists on hostels (handling 'code' column or missing column)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 
    FROM information_schema.columns 
    WHERE table_name = 'hostels' AND column_name = 'invite_code'
  ) THEN
    IF EXISTS (
      SELECT 1 
      FROM information_schema.columns 
      WHERE table_name = 'hostels' AND column_name = 'code'
    ) THEN
      ALTER TABLE hostels RENAME COLUMN code TO invite_code;
    ELSE
      ALTER TABLE hostels ADD COLUMN invite_code TEXT;
    END IF;
  END IF;
END $$;

-- Ensure RLS is active on hostels
ALTER TABLE hostels ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE tablename = 'hostels' AND policyname = 'Public read hostels'
  ) THEN
    CREATE POLICY "Public read hostels" ON hostels FOR SELECT USING (true);
  END IF;
END $$;

-- RPC to create a new hostel and automatically set the creator as admin
CREATE OR REPLACE FUNCTION create_hostel(p_name TEXT, p_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_user_id UUID;
  v_clean_name TEXT;
  v_clean_code TEXT;
  v_hostel_id UUID;
  v_has_join_code BOOLEAN;
  v_result JSONB;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required to create a hostel';
  END IF;

  v_clean_name := TRIM(p_name);
  v_clean_code := UPPER(TRIM(p_code));

  IF LENGTH(v_clean_name) < 2 THEN
    RAISE EXCEPTION 'Hostel name must be at least 2 characters long';
  END IF;

  IF LENGTH(v_clean_code) < 3 OR LENGTH(v_clean_code) > 10 THEN
    RAISE EXCEPTION 'Invite code must be between 3 and 10 characters';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns 
    WHERE table_name = 'hostels' AND column_name = 'join_code'
  ) INTO v_has_join_code;

  -- Check if code is already taken
  IF EXISTS (SELECT 1 FROM hostels WHERE UPPER(invite_code) = v_clean_code) THEN
    RAISE EXCEPTION 'Invite code "%" is already in use. Please choose another.', v_clean_code;
  END IF;

  IF v_has_join_code AND EXISTS (SELECT 1 FROM hostels WHERE UPPER(join_code) = v_clean_code) THEN
    RAISE EXCEPTION 'Invite code "%" is already in use. Please choose another.', v_clean_code;
  END IF;

  -- Insert new hostel
  IF v_has_join_code THEN
    INSERT INTO hostels (name, invite_code, join_code)
    VALUES (v_clean_name, v_clean_code, v_clean_code)
    RETURNING id INTO v_hostel_id;
  ELSE
    INSERT INTO hostels (name, invite_code)
    VALUES (v_clean_name, v_clean_code)
    RETURNING id INTO v_hostel_id;
  END IF;

  -- Link profile to this hostel and grant admin role
  UPDATE profiles
  SET hostel_id = v_hostel_id,
      role = 'admin'
  WHERE id = v_user_id;

  -- Return created hostel details
  SELECT jsonb_build_object(
    'id', v_hostel_id,
    'name', v_clean_name,
    'invite_code', v_clean_code
  ) INTO v_result;

  RETURN v_result;
END;
$$;
