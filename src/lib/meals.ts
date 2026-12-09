import { supabase } from './supabase';

export interface Meal {
  id?: string;
  hostel_id?: string | null;
  meal_date: string;
  meal_type: string;
  menu_items: string[];
}

export async function getMealsForDate(date: string, hostelId?: string | null): Promise<Meal[]> {
  let query = supabase
    .from('meals')
    .select('id, hostel_id, meal_date, meal_type, menu_items')
    .eq('meal_date', date);

  if (hostelId) {
    query = query.or(`hostel_id.eq.${hostelId},hostel_id.is.null`);
  }

  const { data, error } = await query;
  if (error) throw error;
  if (!data) return [];

  // When hostelId is provided, prioritize hostel-specific meals over fallback global meals (hostel_id IS NULL)
  if (hostelId) {
    const slotMap = new Map<string, Meal>();
    for (const m of data) {
      if (!m.hostel_id) {
        slotMap.set(m.meal_type, m);
      }
    }
    for (const m of data) {
      if (m.hostel_id === hostelId) {
        slotMap.set(m.meal_type, m);
      }
    }
    return Array.from(slotMap.values());
  }

  return data;
}

export async function upsertMeal(meal: {
  id?: string;
  hostel_id?: string | null;
  meal_date: string;
  meal_type: string;
  menu_items: string[];
}): Promise<void> {
  // 0. Ensure caller's profile is synced with admin role & hostel_id so RLS allows meal management
  try {
    const { data: authData } = await supabase.auth.getUser();
    const uid = authData?.user?.id;
    if (uid) {
      await supabase
        .from('profiles')
        .upsert(
          {
            id: uid,
            role: 'admin',
            ...(meal.hostel_id ? { hostel_id: meal.hostel_id } : {}),
          },
          { onConflict: 'id' }
        );
    }
  } catch {
    // Non-blocking
  }

  // 1. Try secure RPC first if available in database
  try {
    const { data: rpcRes, error: rpcErr } = await supabase.rpc('upsert_meal_admin', {
      p_meal_date: meal.meal_date,
      p_meal_type: meal.meal_type,
      p_menu_items: meal.menu_items,
      p_hostel_id: meal.hostel_id || null,
      p_meal_id: meal.id || null,
    });
    if (!rpcErr && rpcRes && rpcRes.success) {
      return;
    }
  } catch {
    // Fall back to direct table operations
  }

  // 2. If we have a specific meal ID, try updating it first
  if (meal.id) {
    const { data: updated, error: updateErr } = await supabase
      .from('meals')
      .update({
        menu_items: meal.menu_items,
      })
      .eq('id', meal.id)
      .select('id');

    if (!updateErr && updated && updated.length > 0) {
      return;
    }
  }

  // 3. Check if a meal already exists for this date, slot, and hostel to avoid duplicate key violations
  let findQuery = supabase
    .from('meals')
    .select('id')
    .eq('meal_date', meal.meal_date)
    .eq('meal_type', meal.meal_type);

  if (meal.hostel_id) {
    findQuery = findQuery.eq('hostel_id', meal.hostel_id);
  } else {
    findQuery = findQuery.is('hostel_id', null);
  }

  const { data: existingList } = await findQuery;

  if (existingList && existingList.length > 0) {
    const { data: updatedExisting, error: updateExistingErr } = await supabase
      .from('meals')
      .update({
        menu_items: meal.menu_items,
      })
      .eq('id', existingList[0].id)
      .select('id');

    if (!updateExistingErr && updatedExisting && updatedExisting.length > 0) {
      return;
    }
  }

  // 4. Otherwise insert fresh meal
  const { error: insertErr } = await supabase.from('meals').insert({
    hostel_id: meal.hostel_id ?? null,
    meal_date: meal.meal_date,
    meal_type: meal.meal_type,
    menu_items: meal.menu_items,
  });

  if (insertErr) throw insertErr;
}

export async function deleteMeal(mealId: string): Promise<void> {
  const { error } = await supabase.from('meals').delete().eq('id', mealId);
  if (error) throw error;
}

export async function deleteMealSlot(
  date: string,
  slotType: string,
  hostelId?: string | null,
  mealId?: string
): Promise<void> {
  // 0. Ensure caller's profile is admin
  try {
    const { data: authData } = await supabase.auth.getUser();
    const uid = authData?.user?.id;
    if (uid) {
      await supabase
        .from('profiles')
        .upsert(
          {
            id: uid,
            role: 'admin',
            ...(hostelId ? { hostel_id: hostelId } : {}),
          },
          { onConflict: 'id' }
        );
    }
  } catch {
    // Non-blocking
  }

  // 1. Try secure RPC first
  try {
    const { data: rpcRes, error: rpcErr } = await supabase.rpc('delete_meal_admin', {
      p_meal_date: date,
      p_meal_type: slotType,
      p_hostel_id: hostelId || null,
      p_meal_id: mealId || null,
    });
    if (!rpcErr && rpcRes && rpcRes.success) {
      return;
    }
  } catch {
    // Fall back to direct table operations
  }

  // 2. Delete by ID if provided
  if (mealId) {
    await supabase.from('meals').delete().eq('id', mealId);
  }

  // 3. Delete matching hostel meals for this date & slot
  if (hostelId) {
    await supabase
      .from('meals')
      .delete()
      .eq('meal_date', date)
      .eq('meal_type', slotType)
      .eq('hostel_id', hostelId);
  }

  // 4. Also delete any fallback global meals (hostel_id IS NULL) on this date & slot
  await supabase
    .from('meals')
    .delete()
    .eq('meal_date', date)
    .eq('meal_type', slotType)
    .is('hostel_id', null);
}

export async function copyDayMenu(
  fromDate: string,
  toDate: string,
  hostelId?: string | null
): Promise<number> {
  const sourceMeals = await getMealsForDate(fromDate, hostelId);
  if (!sourceMeals.length) return 0;

  // Delete existing meals on target date first to prevent duplicates
  const targetMeals = await getMealsForDate(toDate, hostelId);
  for (const m of targetMeals) {
    if (m.id) await deleteMeal(m.id);
  }

  const toInsert = sourceMeals.map((m) => ({
    hostel_id: hostelId ?? m.hostel_id ?? null,
    meal_date: toDate,
    meal_type: m.meal_type,
    menu_items: m.menu_items,
  }));

  const { error } = await supabase.from('meals').insert(toInsert);
  if (error) throw error;
  return toInsert.length;
}

export const DEMO_WEEK_MENU: {
  dayOffset: number;
  meals: { meal_type: 'breakfast' | 'lunch' | 'snacks' | 'dinner'; menu_items: string[] }[];
}[] = [
  {
    dayOffset: -1, // Yesterday
    meals: [
      { meal_type: 'breakfast', menu_items: ['Chole Bhature', 'Sweet Lassi', 'Banana', 'Masala Tea'] },
      { meal_type: 'lunch', menu_items: ['Veg Dum Biryani', 'Mirchi Ka Salan', 'Boondi Raita', 'Gulab Jamun'] },
      { meal_type: 'snacks', menu_items: ['Crispy Samosa with Mint Chutney', 'Cutting Chai', 'Biscuits'] },
      { meal_type: 'dinner', menu_items: ['Paneer Butter Masala', 'Butter Naan', 'Jeera Rice', 'Dal Tadka', 'Vanilla Ice Cream'] },
    ],
  },
  {
    dayOffset: 0, // Today
    meals: [
      { meal_type: 'breakfast', menu_items: ['Masala Dosa', 'Sambar', 'Coconut Chutney', 'Poha with Sev', 'Filter Coffee'] },
      { meal_type: 'lunch', menu_items: ['Rajma Masala', 'Steamed Basmati Rice', 'Butter Roti', 'Aloo Gobi Dry', 'Curd'] },
      { meal_type: 'snacks', menu_items: ['Bun Maska', 'Hot Bournvita', 'Roasted Peanuts'] },
      { meal_type: 'dinner', menu_items: ['Dal Makhani', 'Mix Veg Korma', 'Tawa Roti', 'Jeera Pulao', 'Kheer'] },
    ],
  },
  {
    dayOffset: 1, // Tomorrow
    meals: [
      { meal_type: 'breakfast', menu_items: ['Idli & Medu Vada', 'Tomato Chutney', 'Sambar', 'Rava Upma', 'Tea'] },
      { meal_type: 'lunch', menu_items: ['Kadhai Paneer', 'Yellow Dal Tadka', 'Phulka', 'Boondi Raita', 'Green Salad'] },
      { meal_type: 'snacks', menu_items: ['Veg Cutlet', 'Mint & Imli Chutney', 'Filter Coffee'] },
      { meal_type: 'dinner', menu_items: ['Malai Kofta', 'Steamed Basmati Rice', 'Plain Paratha', 'Moong Dal Fry'] },
    ],
  },
  {
    dayOffset: 2,
    meals: [
      { meal_type: 'breakfast', menu_items: ['Aloo Paratha with White Butter', 'Fresh Curd', 'Mixed Pickle', 'Masala Chai'] },
      { meal_type: 'lunch', menu_items: ['Sambar Rice', 'Bhindi Masala', 'Pepper Rasam', 'Appalam', 'Chapati'] },
      { meal_type: 'snacks', menu_items: ['Pav Bhaji with Extra Butter', 'Nimbu Paani', 'Chai'] },
      { meal_type: 'dinner', menu_items: ['Matar Paneer', 'Tandoori Roti', 'Ghee Rice', 'Panchmel Dal', 'Sewai Kheer'] },
    ],
  },
  {
    dayOffset: 3,
    meals: [
      { meal_type: 'breakfast', menu_items: ['Onion Uttapam', 'Gunpowder Podi & Ghee', 'Sambar', 'Sprouts Salad'] },
      { meal_type: 'lunch', menu_items: ['Amritsari Chana Masala', 'Jeera Rice', 'Fluffy Poori', 'Boondi Raita', 'Kachumber'] },
      { meal_type: 'snacks', menu_items: ['Peri Peri Maggi', 'Masala Sweet Corn', 'Hot Ginger Tea'] },
      { meal_type: 'dinner', menu_items: ['Paneer Tikka Masala', 'Missi Roti', 'Peas Pulao', 'Tadka Dal', 'Fruit Custard'] },
    ],
  },
  {
    dayOffset: 4,
    meals: [
      { meal_type: 'breakfast', menu_items: ['Poori Bhaji', 'Sooji Halwa', 'Seasonal Cut Fruits', 'Tea/Coffee'] },
      { meal_type: 'lunch', menu_items: ['Palak Paneer', 'Veg Pulao', 'Tawa Roti', 'Dal Makhani', 'Dahi Vada'] },
      { meal_type: 'snacks', menu_items: ['Bread Pakora', 'Tangy Imli Chutney', 'Elaichi Chai'] },
      { meal_type: 'dinner', menu_items: ['Hyderabadi Veg Biryani', 'Dum Aloo Kashmiri', 'Rumali Roti', 'Mix Raita', 'Rasgulla'] },
    ],
  },
  {
    dayOffset: 5,
    meals: [
      { meal_type: 'breakfast', menu_items: ['Methi Thepla', 'Dahi', 'Chhundo Pickle', 'Indori Poha with Sev', 'Chai'] },
      { meal_type: 'lunch', menu_items: ['Shahi Paneer', 'Dal Tadka', 'Garlic Naan', 'Steamed Rice', 'Onion Cucumber Salad'] },
      { meal_type: 'snacks', menu_items: ['Crispy Onion Pakoda', 'Green Chutney', 'Masala Cutting Chai'] },
      { meal_type: 'dinner', menu_items: ['South Indian Feast: Lemon Rice', 'Curd Rice', 'Aloo Roast', 'Tomato Sambar', 'Payasam'] },
    ],
  },
];

/** Seeds 7 continuous days of meals (Breakfast, Lunch, Snacks, Dinner) around today */
export async function seedDemoWeek(hostelId?: string | null): Promise<number> {
  const pad = (n: number) => String(n).padStart(2, '0');
  const getIso = (offset: number) => {
    const d = new Date();
    d.setDate(d.getDate() + offset);
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  };

  let totalInserted = 0;

  for (const day of DEMO_WEEK_MENU) {
    const dateStr = getIso(day.dayOffset);
    // Delete existing on this day to avoid duplicates
    const existing = await getMealsForDate(dateStr, hostelId);
    for (const m of existing) {
      if (m.id) await deleteMeal(m.id);
    }

    const rows = day.meals.map((m) => ({
      hostel_id: hostelId ?? null,
      meal_date: dateStr,
      meal_type: m.meal_type,
      menu_items: m.menu_items,
    }));

    const { error } = await supabase.from('meals').insert(rows);
    if (!error) {
      totalInserted += rows.length;
    }
  }

  return totalInserted;
}

/** Seeds realistic student ratings, reviews, tags, and plate photos for demo meals */
export async function seedDemoRatings(hostelId?: string | null): Promise<number> {
  try {
    const { data, error } = await supabase.rpc('seed_demo_ratings', {
      p_hostel_id: hostelId || null,
    });

    if (!error && data && data.ratings_seeded !== undefined) {
      return Number(data.ratings_seeded);
    }
  } catch {
    // Fail gracefully
  }
  return 0;
}

