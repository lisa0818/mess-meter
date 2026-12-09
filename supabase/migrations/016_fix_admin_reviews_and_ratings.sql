-- File: supabase/migrations/016_fix_admin_reviews_and_ratings.sql
-- Fixes admin dashboard reviews retrieval:
-- 1. Drops legacy get_recent_meal_comments function overloads
-- 2. Creates flexible get_recent_meal_comments accepting limit_count and optional p_hostel_id
-- 3. Retrieves all non-skipped reviews (with or without comments/photos/tags)
-- 4. Corrects RLS policy on ratings for admins to include global meals and match hostel

DROP FUNCTION IF EXISTS get_recent_meal_comments(INT);
DROP FUNCTION IF EXISTS get_recent_meal_comments(INT, UUID);

CREATE OR REPLACE FUNCTION get_recent_meal_comments(
  limit_count INT DEFAULT 100,
  p_hostel_id UUID DEFAULT NULL
)
RETURNS TABLE (
  rating_id UUID,
  meal_id UUID,
  meal_date DATE,
  meal_type TEXT,
  rating NUMERIC,
  comment TEXT,
  photo_url TEXT,
  tags TEXT[],
  created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
AS $$
  WITH target_hostel AS (
    SELECT COALESCE(p_hostel_id, (SELECT hostel_id FROM profiles WHERE id = auth.uid())) AS id
  )
  SELECT 
    r.id AS rating_id,
    r.meal_id,
    m.meal_date,
    m.meal_type::TEXT,
    r.stars::NUMERIC AS rating,
    COALESCE(r.comment, '')::TEXT AS comment,
    r.photo_url::TEXT,
    COALESCE(r.tags, '{}'::TEXT[]) AS tags,
    r.created_at
  FROM ratings r
  JOIN meals m ON m.id = r.meal_id
  WHERE r.skipped = false
    AND (
      (SELECT id FROM target_hostel) IS NULL 
      OR m.hostel_id = (SELECT id FROM target_hostel) 
      OR m.hostel_id IS NULL
    )
  ORDER BY r.created_at DESC NULLS LAST
  LIMIT limit_count;
$$;

-- Ensure RLS policy on ratings allows hostel admins to view ratings for their hostel (or global meals)
DROP POLICY IF EXISTS "Admins read hostel meal ratings" ON ratings;
CREATE POLICY "Admins read hostel meal ratings"
ON ratings FOR SELECT
TO authenticated
USING (
  user_id = auth.uid()
  OR EXISTS (
    SELECT 1 FROM profiles p
    JOIN meals m ON m.id = ratings.meal_id
    WHERE p.id = auth.uid()
      AND p.role = 'admin'
      AND (p.hostel_id = m.hostel_id OR m.hostel_id IS NULL OR p.hostel_id IS NULL)
  )
);
