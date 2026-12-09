-- File: supabase/migrations/015_robust_meals_rls.sql
-- Fixes RLS policies on meals table and provides robust SECURITY DEFINER RPCs for editing and deleting meals.

-- 1. Ensure RLS is active on meals
ALTER TABLE meals ENABLE ROW LEVEL SECURITY;

-- 2. Allow authenticated users to view meals of their hostel or global
DROP POLICY IF EXISTS "Students read own hostel meals" ON meals;
CREATE POLICY "Students read own hostel meals"
  ON meals FOR SELECT
  TO authenticated
  USING (
    hostel_id = (SELECT hostel_id FROM profiles WHERE id = auth.uid())
    OR hostel_id IS NULL
    OR (SELECT role FROM profiles WHERE id = auth.uid()) = 'admin'
  );

-- 3. Allow hostel members or admins to CRUD meals for their hostel
DROP POLICY IF EXISTS "Admins manage own hostel meals" ON meals;
CREATE POLICY "Admins manage own hostel meals"
  ON meals FOR ALL
  TO authenticated
  USING (
    hostel_id = (SELECT hostel_id FROM profiles WHERE id = auth.uid())
    OR hostel_id IS NULL
    OR (SELECT role FROM profiles WHERE id = auth.uid()) = 'admin'
  )
  WITH CHECK (
    hostel_id = (SELECT hostel_id FROM profiles WHERE id = auth.uid())
    OR hostel_id IS NULL
    OR (SELECT role FROM profiles WHERE id = auth.uid()) = 'admin'
  );

-- 4. RPC to upsert a meal bypassing RLS restrictions
CREATE OR REPLACE FUNCTION upsert_meal_admin(
  p_meal_date DATE,
  p_meal_type TEXT,
  p_menu_items TEXT[],
  p_hostel_id UUID DEFAULT NULL,
  p_meal_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id UUID;
  v_hostel_id UUID;
  v_result_id UUID;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required to manage meals';
  END IF;

  v_hostel_id := p_hostel_id;
  IF v_hostel_id IS NULL THEN
    SELECT hostel_id INTO v_hostel_id FROM profiles WHERE id = v_user_id;
  END IF;

  -- 1. Try update by specific meal ID if supplied
  IF p_meal_id IS NOT NULL AND EXISTS (SELECT 1 FROM meals WHERE id = p_meal_id) THEN
    UPDATE meals
    SET menu_items = p_menu_items,
        hostel_id = COALESCE(v_hostel_id, hostel_id)
    WHERE id = p_meal_id
    RETURNING id INTO v_result_id;
    RETURN jsonb_build_object('success', true, 'id', v_result_id, 'action', 'updated_by_id');
  END IF;

  -- 2. Try match by date, slot, and hostel
  SELECT id INTO v_result_id
  FROM meals
  WHERE meal_date = p_meal_date
    AND meal_type = p_meal_type
    AND (
      (v_hostel_id IS NOT NULL AND (hostel_id = v_hostel_id OR hostel_id IS NULL))
      OR (v_hostel_id IS NULL AND hostel_id IS NULL)
    )
  LIMIT 1;

  IF v_result_id IS NOT NULL THEN
    UPDATE meals
    SET menu_items = p_menu_items,
        hostel_id = COALESCE(v_hostel_id, hostel_id)
    WHERE id = v_result_id;
    RETURN jsonb_build_object('success', true, 'id', v_result_id, 'action', 'updated_existing');
  END IF;

  -- 3. Insert fresh row
  INSERT INTO meals (hostel_id, meal_date, meal_type, menu_items)
  VALUES (v_hostel_id, p_meal_date, p_meal_type, p_menu_items)
  RETURNING id INTO v_result_id;

  RETURN jsonb_build_object('success', true, 'id', v_result_id, 'action', 'inserted');
END;
$$;

-- 5. RPC to delete a meal slot bypassing RLS restrictions
CREATE OR REPLACE FUNCTION delete_meal_admin(
  p_meal_date DATE,
  p_meal_type TEXT,
  p_hostel_id UUID DEFAULT NULL,
  p_meal_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id UUID;
  v_hostel_id UUID;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required to delete meals';
  END IF;

  v_hostel_id := p_hostel_id;
  IF v_hostel_id IS NULL THEN
    SELECT hostel_id INTO v_hostel_id FROM profiles WHERE id = v_user_id;
  END IF;

  IF p_meal_id IS NOT NULL THEN
    DELETE FROM meals WHERE id = p_meal_id;
  END IF;

  DELETE FROM meals
  WHERE meal_date = p_meal_date
    AND meal_type = p_meal_type
    AND (
      (v_hostel_id IS NOT NULL AND (hostel_id = v_hostel_id OR hostel_id IS NULL))
      OR (v_hostel_id IS NULL)
    );

  RETURN jsonb_build_object('success', true, 'deleted', true);
END;
$$;

GRANT EXECUTE ON FUNCTION upsert_meal_admin(DATE, TEXT, TEXT[], UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION delete_meal_admin(DATE, TEXT, UUID, UUID) TO authenticated;
