-- File: supabase/migrations/012_demo_ratings_seed.sql
-- Seeds realistic student ratings, feedback tags, qualitative comments, and plate photos for demo meals

-- 1. Ensure all expected columns exist on ratings and profiles tables
ALTER TABLE ratings ADD COLUMN IF NOT EXISTS comment TEXT;
ALTER TABLE ratings ADD COLUMN IF NOT EXISTS photo_url TEXT;
ALTER TABLE ratings ADD COLUMN IF NOT EXISTS tags TEXT[] DEFAULT '{}';
ALTER TABLE ratings ADD COLUMN IF NOT EXISTS skipped BOOLEAN DEFAULT FALSE;
ALTER TABLE ratings ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT NOW();
ALTER TABLE ratings ALTER COLUMN stars DROP NOT NULL;

ALTER TABLE profiles ADD COLUMN IF NOT EXISTS hostel_id UUID;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS role TEXT DEFAULT 'student';

-- 2. Loosen foreign key constraints to allow synthetic student personas for demo simulations
ALTER TABLE ratings DROP CONSTRAINT IF EXISTS ratings_user_id_fkey;
ALTER TABLE profiles DROP CONSTRAINT IF EXISTS profiles_id_fkey;

-- 3. Ensure plate-photos storage bucket exists
INSERT INTO storage.buckets (id, name, public)
VALUES ('plate-photos', 'plate-photos', true)
ON CONFLICT (id) DO NOTHING;

-- 4. Ensure admin can read ratings and comments for meals in their hostel
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies 
    WHERE tablename = 'ratings' AND policyname = 'Admins read hostel meal ratings'
  ) THEN
    CREATE POLICY "Admins read hostel meal ratings"
      ON ratings FOR SELECT
      USING (
        EXISTS (
          SELECT 1 FROM meals m
          JOIN profiles p ON p.hostel_id = m.hostel_id
          WHERE m.id = ratings.meal_id
            AND p.id = auth.uid()
            AND p.role = 'admin'
        )
      );
  END IF;
END $$;

-- 5. Secure RPC to seed realistic student ratings & reviews for yesterday and today's meals
DROP FUNCTION IF EXISTS seed_demo_ratings(UUID);

CREATE OR REPLACE FUNCTION seed_demo_ratings(p_hostel_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_hostel_id UUID;
  v_yesterday DATE;
  v_today DATE;
  v_y_bf UUID;
  v_y_lu UUID;
  v_y_sn UUID;
  v_y_di UUID;
  v_t_bf UUID;
  v_t_lu UUID;
  v_t_sn UUID;
  v_t_di UUID;
  v_count INT := 0;
  i INT;
  v_student_id UUID;
BEGIN
  -- Determine target hostel
  v_hostel_id := p_hostel_id;
  IF v_hostel_id IS NULL THEN
    SELECT hostel_id INTO v_hostel_id FROM profiles WHERE id = auth.uid() AND hostel_id IS NOT NULL LIMIT 1;
  END IF;
  IF v_hostel_id IS NULL THEN
    SELECT id INTO v_hostel_id FROM hostels LIMIT 1;
  END IF;

  v_yesterday := CURRENT_DATE - 1;
  v_today := CURRENT_DATE;

  -- Ensure meals exist for yesterday and today so ratings have valid targets
  IF NOT EXISTS (SELECT 1 FROM meals WHERE meal_date = v_yesterday AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL))) THEN
    INSERT INTO meals (hostel_id, meal_date, meal_type, menu_items) VALUES
      (v_hostel_id, v_yesterday, 'breakfast', ARRAY['Chole Bhature', 'Sweet Lassi', 'Banana', 'Masala Tea']),
      (v_hostel_id, v_yesterday, 'lunch', ARRAY['Veg Dum Biryani', 'Mirchi Ka Salan', 'Boondi Raita', 'Gulab Jamun']),
      (v_hostel_id, v_yesterday, 'snacks', ARRAY['Crispy Samosa with Mint Chutney', 'Cutting Chai', 'Biscuits']),
      (v_hostel_id, v_yesterday, 'dinner', ARRAY['Paneer Butter Masala', 'Butter Naan', 'Jeera Rice', 'Dal Tadka', 'Vanilla Ice Cream'])
    ON CONFLICT (hostel_id, meal_date, meal_type) DO NOTHING;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM meals WHERE meal_date = v_today AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL))) THEN
    INSERT INTO meals (hostel_id, meal_date, meal_type, menu_items) VALUES
      (v_hostel_id, v_today, 'breakfast', ARRAY['Masala Dosa', 'Sambar', 'Coconut Chutney', 'Poha with Sev', 'Filter Coffee']),
      (v_hostel_id, v_today, 'lunch', ARRAY['Rajma Masala', 'Steamed Basmati Rice', 'Butter Roti', 'Aloo Gobi Dry', 'Curd']),
      (v_hostel_id, v_today, 'snacks', ARRAY['Bun Maska', 'Hot Bournvita', 'Roasted Peanuts']),
      (v_hostel_id, v_today, 'dinner', ARRAY['Dal Makhani', 'Mix Veg Korma', 'Tawa Roti', 'Jeera Pulao', 'Kheer'])
    ON CONFLICT (hostel_id, meal_date, meal_type) DO NOTHING;
  END IF;

  -- 1. Ensure 22 synthetic student profiles exist for realistic participation stats (e.g., 18 raters / 22 members = 81%)
  IF v_hostel_id IS NOT NULL THEN
    FOR i IN 1..22 LOOP
      v_student_id := ('10000000-0000-0000-0000-' || LPAD(i::TEXT, 12, '0'))::UUID;
      INSERT INTO profiles (id, hostel_id, role)
      VALUES (v_student_id, v_hostel_id, 'student')
      ON CONFLICT (id) DO UPDATE SET hostel_id = v_hostel_id, role = 'student';
    END LOOP;
  END IF;

  -- 2. Retrieve meal IDs for yesterday
  SELECT id INTO v_y_bf FROM meals WHERE meal_date = v_yesterday AND meal_type = 'breakfast' AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL)) LIMIT 1;
  SELECT id INTO v_y_lu FROM meals WHERE meal_date = v_yesterday AND meal_type = 'lunch' AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL)) LIMIT 1;
  SELECT id INTO v_y_sn FROM meals WHERE meal_date = v_yesterday AND meal_type = 'snacks' AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL)) LIMIT 1;
  SELECT id INTO v_y_di FROM meals WHERE meal_date = v_yesterday AND meal_type = 'dinner' AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL)) LIMIT 1;

  -- 3. Retrieve meal IDs for today
  SELECT id INTO v_t_bf FROM meals WHERE meal_date = v_today AND meal_type = 'breakfast' AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL)) LIMIT 1;
  SELECT id INTO v_t_lu FROM meals WHERE meal_date = v_today AND meal_type = 'lunch' AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL)) LIMIT 1;
  SELECT id INTO v_t_sn FROM meals WHERE meal_date = v_today AND meal_type = 'snacks' AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL)) LIMIT 1;
  SELECT id INTO v_t_di FROM meals WHERE meal_date = v_today AND meal_type = 'dinner' AND (hostel_id = v_hostel_id OR (v_hostel_id IS NULL AND hostel_id IS NULL)) LIMIT 1;

  -- Delete previous synthetic demo ratings for these meals to avoid conflict
  DELETE FROM ratings
  WHERE meal_id IN (v_y_bf, v_y_lu, v_y_sn, v_y_di, v_t_bf, v_t_lu, v_t_sn, v_t_di)
    AND user_id::TEXT LIKE '10000000-0000-0000-0000-%';

  -- =========================================================================
  -- YESTERDAY BREAKFAST: Chole Bhature (Avg ~3.4)
  -- =========================================================================
  IF v_y_bf IS NOT NULL THEN
    INSERT INTO ratings (meal_id, user_id, stars, tags, comment, photo_url, skipped, created_at) VALUES
      (v_y_bf, '10000000-0000-0000-0000-000000000001', 5, ARRAY['Great taste'], 'Best Sunday breakfast! Loved the sweet lassi combo.', NULL, FALSE, v_yesterday + TIME '08:30:00'),
      (v_y_bf, '10000000-0000-0000-0000-000000000002', 2, ARRAY['Too oily', 'Cold'], 'Bhature was soaking in oil and went cold by 9 AM.', 'https://images.unsplash.com/photo-1626777552726-4a6b54c97e46?w=600&q=80', FALSE, v_yesterday + TIME '09:05:00'),
      (v_y_bf, '10000000-0000-0000-0000-000000000003', 4, ARRAY['Great taste'], 'Chole was flavorful, good quantity.', NULL, FALSE, v_yesterday + TIME '08:45:00'),
      (v_y_bf, '10000000-0000-0000-0000-000000000004', 3, ARRAY['Too salty'], 'A bit too salty today, tea was good though.', NULL, FALSE, v_yesterday + TIME '09:12:00'),
      (v_y_bf, '10000000-0000-0000-0000-000000000005', 4, ARRAY['Great taste'], 'Lassi was fresh and thick.', NULL, FALSE, v_yesterday + TIME '08:50:00'),
      (v_y_bf, '10000000-0000-0000-0000-000000000006', 2, ARRAY['Too oily'], 'Please reduce oil in the bhatura dough.', NULL, FALSE, v_yesterday + TIME '09:20:00'),
      (v_y_bf, '10000000-0000-0000-0000-000000000007', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '08:35:00'),
      (v_y_bf, '10000000-0000-0000-0000-000000000008', 3, ARRAY[]::TEXT[], NULL, NULL, FALSE, v_yesterday + TIME '08:40:00'),
      (v_y_bf, '10000000-0000-0000-0000-000000000009', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '09:00:00'),
      (v_y_bf, '10000000-0000-0000-0000-000000000010', NULL, ARRAY[]::TEXT[], NULL, NULL, TRUE, v_yesterday + TIME '09:25:00');
    v_count := v_count + 10;
  END IF;

  -- =========================================================================
  -- YESTERDAY LUNCH: Veg Dum Biryani & Gulab Jamun (Avg ~4.7 - Winner meal!)
  -- =========================================================================
  IF v_y_lu IS NOT NULL THEN
    INSERT INTO ratings (meal_id, user_id, stars, tags, comment, photo_url, skipped, created_at) VALUES
      (v_y_lu, '10000000-0000-0000-0000-000000000001', 5, ARRAY['Great taste'], 'Incredible biryani! Long grain rice, perfectly spiced paneer and cold raita.', 'https://images.unsplash.com/photo-1563379091339-03b21ab4a4f8?w=600&q=80', FALSE, v_yesterday + TIME '13:10:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000002', 5, ARRAY['Great taste'], 'Gulab jamun was warm and soft! 10/10 Sunday lunch.', NULL, FALSE, v_yesterday + TIME '13:25:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000003', 4, ARRAY['Great taste', 'Too oily'], 'Mirchi ka salan had a bit too much oil, but biryani made up for it.', NULL, FALSE, v_yesterday + TIME '13:30:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000004', 5, ARRAY['Great taste'], 'Best mess meal this entire semester!', NULL, FALSE, v_yesterday + TIME '13:15:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000005', 5, ARRAY['Great taste'], 'Raita was fresh and biryani had great aroma.', NULL, FALSE, v_yesterday + TIME '13:40:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000006', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '13:05:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000007', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '13:20:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000008', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '13:35:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000009', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '13:45:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000010', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '13:50:00'),
      (v_y_lu, '10000000-0000-0000-0000-000000000011', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '14:00:00');
    v_count := v_count + 11;
  END IF;

  -- =========================================================================
  -- YESTERDAY SNACKS: Samosa & Cutting Chai (Avg ~3.8)
  -- =========================================================================
  IF v_y_sn IS NOT NULL THEN
    INSERT INTO ratings (meal_id, user_id, stars, tags, comment, photo_url, skipped, created_at) VALUES
      (v_y_sn, '10000000-0000-0000-0000-000000000001', 4, ARRAY['Great taste'], 'Samosas were very crispy and mint chutney was fresh.', 'https://images.unsplash.com/photo-1601050690597-df0568f70950?w=600&q=80', FALSE, v_yesterday + TIME '17:20:00'),
      (v_y_sn, '10000000-0000-0000-0000-000000000002', 2, ARRAY['Small portion'], 'Ran out of samosas before 5:45 PM. Please prepare more.', NULL, FALSE, v_yesterday + TIME '17:50:00'),
      (v_y_sn, '10000000-0000-0000-0000-000000000003', 5, ARRAY['Great taste'], 'Cutting chai with ginger was spot on.', NULL, FALSE, v_yesterday + TIME '17:30:00'),
      (v_y_sn, '10000000-0000-0000-0000-000000000004', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '17:25:00'),
      (v_y_sn, '10000000-0000-0000-0000-000000000005', 3, ARRAY['Cold'], 'Samosas were warm but not hot.', NULL, FALSE, v_yesterday + TIME '18:00:00'),
      (v_y_sn, '10000000-0000-0000-0000-000000000006', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '17:40:00'),
      (v_y_sn, '10000000-0000-0000-0000-000000000007', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '17:35:00'),
      (v_y_sn, '10000000-0000-0000-0000-000000000008', 3, ARRAY[]::TEXT[], NULL, NULL, FALSE, v_yesterday + TIME '17:45:00');
    v_count := v_count + 8;
  END IF;

  -- =========================================================================
  -- YESTERDAY DINNER: Paneer Butter Masala & Butter Naan (Avg ~4.3)
  -- =========================================================================
  IF v_y_di IS NOT NULL THEN
    INSERT INTO ratings (meal_id, user_id, stars, tags, comment, photo_url, skipped, created_at) VALUES
      (v_y_di, '10000000-0000-0000-0000-000000000001', 5, ARRAY['Great taste'], 'Creamy paneer butter masala and hot butter naan. Loved it!', 'https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=600&q=80', FALSE, v_yesterday + TIME '20:30:00'),
      (v_y_di, '10000000-0000-0000-0000-000000000002', 4, ARRAY['Great taste'], 'Dal tadka with jeera rice was comforting.', NULL, FALSE, v_yesterday + TIME '20:45:00'),
      (v_y_di, '10000000-0000-0000-0000-000000000003', 3, ARRAY['Cold'], 'Naan got a bit chewy by 9:30 PM.', NULL, FALSE, v_yesterday + TIME '21:30:00'),
      (v_y_di, '10000000-0000-0000-0000-000000000004', 5, ARRAY['Great taste'], 'Vanilla ice cream was a sweet end to the weekend.', NULL, FALSE, v_yesterday + TIME '20:50:00'),
      (v_y_di, '10000000-0000-0000-0000-000000000005', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '20:40:00'),
      (v_y_di, '10000000-0000-0000-0000-000000000006', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '21:00:00'),
      (v_y_di, '10000000-0000-0000-0000-000000000007', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '21:10:00'),
      (v_y_di, '10000000-0000-0000-0000-000000000008', 3, ARRAY[]::TEXT[], NULL, NULL, FALSE, v_yesterday + TIME '21:15:00'),
      (v_y_di, '10000000-0000-0000-0000-000000000009', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_yesterday + TIME '21:20:00');
    v_count := v_count + 9;
  END IF;

  -- =========================================================================
  -- TODAY BREAKFAST: Masala Dosa, Sambar, Coconut Chutney (Avg ~4.5)
  -- =========================================================================
  IF v_t_bf IS NOT NULL THEN
    INSERT INTO ratings (meal_id, user_id, stars, tags, comment, photo_url, skipped, created_at) VALUES
      (v_t_bf, '10000000-0000-0000-0000-000000000001', 5, ARRAY['Great taste'], 'Dosas made live on tawa! Golden brown, crispy and hot sambar.', 'https://images.unsplash.com/photo-1668236543090-82eba5ee5976?w=600&q=80', FALSE, v_today + TIME '08:15:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000002', 4, ARRAY['Great taste'], 'Coconut chutney was very fresh. Great morning food.', NULL, FALSE, v_today + TIME '08:30:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000003', 3, ARRAY['Small portion'], 'Portions could be larger, had to wait in long queue.', NULL, FALSE, v_today + TIME '08:50:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000004', 5, ARRAY['Great taste'], 'Filter coffee was aromatic and strong!', NULL, FALSE, v_today + TIME '08:20:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000005', 4, ARRAY['Great taste'], 'Poha was light with tasty crunchy sev.', NULL, FALSE, v_today + TIME '08:40:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000006', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '08:25:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000007', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '08:35:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000008', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '08:45:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000009', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '09:00:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000010', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '09:10:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000011', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '09:15:00'),
      (v_t_bf, '10000000-0000-0000-0000-000000000012', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '09:20:00');
    v_count := v_count + 12;
  END IF;

  -- =========================================================================
  -- TODAY LUNCH: Rajma Masala & Rice (Avg ~2.8 - Area for improvement)
  -- =========================================================================
  IF v_t_lu IS NOT NULL THEN
    INSERT INTO ratings (meal_id, user_id, stars, tags, comment, photo_url, skipped, created_at) VALUES
      (v_t_lu, '10000000-0000-0000-0000-000000000001', 2, ARRAY['Undercooked', 'Cold'], 'Rajma was watery and beans were still hard/undercooked.', NULL, FALSE, v_today + TIME '13:05:00'),
      (v_t_lu, '10000000-0000-0000-0000-000000000002', 3, ARRAY['Cold'], 'Aloo gobi was okay, but rotis were cold and stiff.', NULL, FALSE, v_today + TIME '13:20:00'),
      (v_t_lu, '10000000-0000-0000-0000-000000000003', 2, ARRAY['Undercooked'], 'Rice was clumpy today. Please give rajma more simmer time.', NULL, FALSE, v_today + TIME '13:30:00'),
      (v_t_lu, '10000000-0000-0000-0000-000000000004', 4, ARRAY['Great taste'], 'Curd was fresh and thick, saved the lunch for me.', NULL, FALSE, v_today + TIME '13:15:00'),
      (v_t_lu, '10000000-0000-0000-0000-000000000005', 2, ARRAY['Too salty'], 'Too salty gravy, please check seasonings before serving.', NULL, FALSE, v_today + TIME '13:45:00'),
      (v_t_lu, '10000000-0000-0000-0000-000000000006', 3, ARRAY[]::TEXT[], NULL, NULL, FALSE, v_today + TIME '13:10:00'),
      (v_t_lu, '10000000-0000-0000-0000-000000000007', 3, ARRAY['Undercooked'], NULL, NULL, FALSE, v_today + TIME '13:25:00'),
      (v_t_lu, '10000000-0000-0000-0000-000000000008', 2, ARRAY['Cold'], NULL, NULL, FALSE, v_today + TIME '13:35:00'),
      (v_t_lu, '10000000-0000-0000-0000-000000000009', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '13:50:00'),
      (v_t_lu, '10000000-0000-0000-0000-000000000010', 3, ARRAY[]::TEXT[], NULL, NULL, FALSE, v_today + TIME '14:00:00');
    v_count := v_count + 10;
  END IF;

  -- =========================================================================
  -- TODAY SNACKS: Bun Maska & Hot Bournvita (Avg ~4.3)
  -- =========================================================================
  IF v_t_sn IS NOT NULL THEN
    INSERT INTO ratings (meal_id, user_id, stars, tags, comment, photo_url, skipped, created_at) VALUES
      (v_t_sn, '10000000-0000-0000-0000-000000000001', 5, ARRAY['Great taste'], 'Softest bun maska! Generous butter and warm Bournvita.', 'https://images.unsplash.com/photo-1606491956689-2ea866880c84?w=600&q=80', FALSE, v_today + TIME '17:15:00'),
      (v_t_sn, '10000000-0000-0000-0000-000000000002', 4, ARRAY['Great taste'], 'Roasted peanuts were nice and crunchy.', NULL, FALSE, v_today + TIME '17:30:00'),
      (v_t_sn, '10000000-0000-0000-0000-000000000003', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '17:25:00'),
      (v_t_sn, '10000000-0000-0000-0000-000000000004', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '17:40:00'),
      (v_t_sn, '10000000-0000-0000-0000-000000000005', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '17:45:00'),
      (v_t_sn, '10000000-0000-0000-0000-000000000006', 3, ARRAY['Small portion'], 'Wanted one more bun, limited to one per student.', NULL, FALSE, v_today + TIME '17:55:00');
    v_count := v_count + 6;
  END IF;

  -- =========================================================================
  -- TODAY DINNER: Dal Makhani, Mix Veg & Kheer (Avg ~4.4)
  -- =========================================================================
  IF v_t_di IS NOT NULL THEN
    INSERT INTO ratings (meal_id, user_id, stars, tags, comment, photo_url, skipped, created_at) VALUES
      (v_t_di, '10000000-0000-0000-0000-000000000001', 5, ARRAY['Great taste'], 'Dal Makhani slow cooked with rich flavor! Tawa rotis served straight from counter.', 'https://images.unsplash.com/photo-1546833999-b9f581a1996d?w=600&q=80', FALSE, v_today + TIME '20:15:00'),
      (v_t_di, '10000000-0000-0000-0000-000000000002', 4, ARRAY['Great taste'], 'Kheer was creamy with lots of dry fruits.', NULL, FALSE, v_today + TIME '20:30:00'),
      (v_t_di, '10000000-0000-0000-0000-000000000003', 4, ARRAY['Great taste'], 'Mix veg korma was nicely prepared.', NULL, FALSE, v_today + TIME '20:45:00'),
      (v_t_di, '10000000-0000-0000-0000-000000000004', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '20:25:00'),
      (v_t_di, '10000000-0000-0000-0000-000000000005', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '20:35:00'),
      (v_t_di, '10000000-0000-0000-0000-000000000006', 4, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '20:50:00'),
      (v_t_di, '10000000-0000-0000-0000-000000000007', 5, ARRAY['Great taste'], NULL, NULL, FALSE, v_today + TIME '21:00:00');
    v_count := v_count + 7;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'hostel_id', v_hostel_id,
    'ratings_seeded', v_count,
    'members_seeded', 22
  );
END;
$$;

GRANT EXECUTE ON FUNCTION seed_demo_ratings(UUID) TO authenticated, anon;

-- 6. Ensure get_recent_meal_comments RPC is up-to-date with photo support
CREATE OR REPLACE FUNCTION get_recent_meal_comments(limit_count INT DEFAULT 20)
RETURNS TABLE (
  rating_id UUID,
  meal_id UUID,
  meal_date DATE,
  meal_type TEXT,
  rating NUMERIC,
  comment TEXT,
  photo_url TEXT,
  created_at TIMESTAMPTZ
)
LANGUAGE sql
SECURITY DEFINER
AS $$
  SELECT 
    r.id AS rating_id,
    r.meal_id,
    m.meal_date,
    m.meal_type,
    r.stars AS rating,
    r.comment,
    r.photo_url,
    r.created_at
  FROM ratings r
  JOIN meals m ON m.id = r.meal_id
  WHERE ((r.comment IS NOT NULL AND LENGTH(TRIM(r.comment)) > 0)
     OR (r.photo_url IS NOT NULL AND LENGTH(TRIM(r.photo_url)) > 0))
    AND (m.hostel_id = (SELECT hostel_id FROM profiles WHERE id = auth.uid()) OR m.hostel_id IS NULL)
  ORDER BY r.created_at DESC
  LIMIT limit_count;
$$;

GRANT EXECUTE ON FUNCTION get_recent_meal_comments(INT) TO authenticated;

-- Immediately execute the seed function so running this migration populates the demo data
SELECT seed_demo_ratings(NULL);
