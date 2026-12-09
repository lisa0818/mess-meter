-- File: supabase/migrations/013_ensure_demo_hostel.sql
-- Fixes missing column & NOT NULL constraints across join_code and invite_code.
-- Automatically keeps join_code and invite_code synchronized and provisions default MESS01 hostel.

-- 1. Ensure join_code (if present) is NOT NULL safe
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 
    FROM information_schema.columns 
    WHERE table_name = 'hostels' AND column_name = 'join_code'
  ) THEN
    -- Drop NOT NULL constraint so it never blocks inserts
    ALTER TABLE hostels ALTER COLUMN join_code DROP NOT NULL;
  END IF;
END $$;

-- 2. Ensure column invite_code exists on hostels (handling 'code' rename or missing column)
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

-- 3. Bi-directional sync between join_code and invite_code if join_code exists
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 
    FROM information_schema.columns 
    WHERE table_name = 'hostels' AND column_name = 'join_code'
  ) THEN
    -- Copy data between the two columns
    UPDATE hostels SET invite_code = join_code WHERE invite_code IS NULL AND join_code IS NOT NULL;
    UPDATE hostels SET join_code = invite_code WHERE join_code IS NULL AND invite_code IS NOT NULL;
  END IF;
END $$;

-- 4. Create trigger to keep join_code and invite_code synchronized automatically on future writes
CREATE OR REPLACE FUNCTION sync_hostel_codes()
RETURNS TRIGGER AS $$
BEGIN
  IF TG_OP = 'INSERT' OR TG_OP = 'UPDATE' THEN
    -- If table has join_code column
    BEGIN
      IF NEW.invite_code IS NULL AND NEW.join_code IS NOT NULL THEN
        NEW.invite_code := NEW.join_code;
      ELSIF NEW.join_code IS NULL AND NEW.invite_code IS NOT NULL THEN
        NEW.join_code := NEW.invite_code;
      END IF;
    EXCEPTION WHEN undefined_column THEN
      -- join_code column does not exist on table; nothing to sync
    END;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_sync_hostel_codes ON hostels;
CREATE TRIGGER trg_sync_hostel_codes
  BEFORE INSERT OR UPDATE ON hostels
  FOR EACH ROW
  EXECUTE FUNCTION sync_hostel_codes();

-- 5. Populate any remaining hostels with NULL invite_code
UPDATE hostels
SET invite_code = UPPER(SUBSTRING(REPLACE(name, ' ', '') FROM 1 FOR 4) || LPAD(FLOOR(RANDOM() * 90 + 10)::TEXT, 2, '0'))
WHERE invite_code IS NULL;

-- 6. Ensure unique index on invite_code exists
CREATE UNIQUE INDEX IF NOT EXISTS hostels_invite_code_idx ON hostels (UPPER(invite_code));

-- 7. Ensure Demo Hostel A exists with invite_code MESS01
DO $$
DECLARE
  v_has_join_code BOOLEAN;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns 
    WHERE table_name = 'hostels' AND column_name = 'join_code'
  ) INTO v_has_join_code;

  IF EXISTS (SELECT 1 FROM hostels WHERE UPPER(invite_code) = 'MESS01') THEN
    UPDATE hostels SET name = 'Demo Hostel A' WHERE UPPER(invite_code) = 'MESS01';
    IF v_has_join_code THEN
      UPDATE hostels SET join_code = 'MESS01' WHERE UPPER(invite_code) = 'MESS01';
    END IF;
  ELSIF EXISTS (SELECT 1 FROM hostels WHERE id = 'a0000000-0000-0000-0000-000000000001') THEN
    UPDATE hostels SET invite_code = 'MESS01', name = 'Demo Hostel A' WHERE id = 'a0000000-0000-0000-0000-000000000001';
    IF v_has_join_code THEN
      UPDATE hostels SET join_code = 'MESS01' WHERE id = 'a0000000-0000-0000-0000-000000000001';
    END IF;
  ELSE
    IF v_has_join_code THEN
      INSERT INTO hostels (id, name, invite_code, join_code)
      VALUES ('a0000000-0000-0000-0000-000000000001', 'Demo Hostel A', 'MESS01', 'MESS01');
    ELSE
      INSERT INTO hostels (id, name, invite_code)
      VALUES ('a0000000-0000-0000-0000-000000000001', 'Demo Hostel A', 'MESS01');
    END IF;
  END IF;
END $$;

-- 8. Drop existing join_hostel variations to avoid signature conflicts
DROP FUNCTION IF EXISTS join_hostel(text);
DROP FUNCTION IF EXISTS join_hostel(character varying);

-- 9. Robust join_hostel RPC with auto-healing for MESS01 and descriptive errors
CREATE OR REPLACE FUNCTION join_hostel(code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_clean_code TEXT;
  v_hostel_id UUID;
  v_hostel_name TEXT;
  v_user_id UUID;
  v_has_join_code BOOLEAN;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required to join a hostel';
  END IF;

  v_clean_code := UPPER(TRIM(code));

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns 
    WHERE table_name = 'hostels' AND column_name = 'join_code'
  ) INTO v_has_join_code;

  -- Auto-heal: If user requests MESS01 and it was missing, create/restore it
  IF v_clean_code = 'MESS01' AND NOT EXISTS (SELECT 1 FROM hostels WHERE UPPER(invite_code) = 'MESS01') THEN
    IF EXISTS (SELECT 1 FROM hostels WHERE id = 'a0000000-0000-0000-0000-000000000001') THEN
      UPDATE hostels SET invite_code = 'MESS01', name = 'Demo Hostel A' WHERE id = 'a0000000-0000-0000-0000-000000000001';
      IF v_has_join_code THEN
        UPDATE hostels SET join_code = 'MESS01' WHERE id = 'a0000000-0000-0000-0000-000000000001';
      END IF;
    ELSE
      IF v_has_join_code THEN
        INSERT INTO hostels (id, name, invite_code, join_code)
        VALUES ('a0000000-0000-0000-0000-000000000001', 'Demo Hostel A', 'MESS01', 'MESS01');
      ELSE
        INSERT INTO hostels (id, name, invite_code)
        VALUES ('a0000000-0000-0000-0000-000000000001', 'Demo Hostel A', 'MESS01');
      END IF;
    END IF;
  END IF;

  -- Find hostel by invite_code (or join_code fallback)
  SELECT id, name INTO v_hostel_id, v_hostel_name
  FROM hostels
  WHERE UPPER(TRIM(invite_code)) = v_clean_code
  LIMIT 1;

  IF v_hostel_id IS NULL AND v_has_join_code THEN
    SELECT id, name INTO v_hostel_id, v_hostel_name
    FROM hostels
    WHERE UPPER(TRIM(join_code)) = v_clean_code
    LIMIT 1;
  END IF;

  IF v_hostel_id IS NULL THEN
    RAISE EXCEPTION 'Hostel with invite code "%" does not exist', v_clean_code;
  END IF;

  -- Update caller's profile
  UPDATE profiles
  SET hostel_id = v_hostel_id,
      role = 'student'
  WHERE id = v_user_id;

  RETURN jsonb_build_object(
    'success', true,
    'hostel_id', v_hostel_id,
    'hostel_name', v_hostel_name,
    'invite_code', v_clean_code
  );
END;
$$;

GRANT EXECUTE ON FUNCTION join_hostel(text) TO authenticated, anon;
