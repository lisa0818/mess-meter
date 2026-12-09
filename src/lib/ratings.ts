import AsyncStorage from '@react-native-async-storage/async-storage';
import NetInfo from '@react-native-community/netinfo';
import { supabase } from './supabase';

const KEY = 'rating_queue_v1';

export type QueuedRating = {
  meal_id: string;
  user_id: string;
  stars: number | null;
  tags: string[];
  skipped: boolean;
  photo_url?: string | null;
  comment?: string | null;
};

export type MealComment = {
  rating_id: string;
  meal_id: string;
  meal_date: string;
  meal_type: string;
  rating: number;
  comment: string;
  photo_url?: string | null;
  tags?: string[];
  created_at: string;
};

export async function getQueue(): Promise<QueuedRating[]> {
  try {
    return JSON.parse((await AsyncStorage.getItem(KEY)) ?? '[]');
  } catch {
    return [];
  }
}

const saveQueue = (q: QueuedRating[]) => AsyncStorage.setItem(KEY, JSON.stringify(q));

const isNetworkError = (e: any) =>
  !!e && (e.status === 0 || /network|fetch/i.test(e.message ?? ''));

/** Inserts online, or queues locally when offline. Throws 'ALREADY_RATED' on duplicates. */
export async function submitRating(r: QueuedRating): Promise<{ queued: boolean }> {
  const payload: QueuedRating = {
    ...r,
    photo_url: getPlatePhotoUrl(r.photo_url),
  };
  const net = await NetInfo.fetch();
  if (net.isConnected !== false) {
    const { error } = await supabase.from('ratings').insert(payload);
    if (!error) return { queued: false };
    if (error.code === '23505') throw new Error('ALREADY_RATED');
    if (!isNetworkError(error)) throw error;
  }
  const q = await getQueue();
  if (!q.some((x) => x.meal_id === r.meal_id && x.user_id === r.user_id)) {
    await saveQueue([...q, payload]);
  }
  return { queued: true };
}

let flushing = false;

/** Sends queued ratings for this user. Returns how many were synced. */
export async function flushQueue(userId: string): Promise<number> {
  if (flushing) return 0;
  flushing = true;
  try {
    const q = await getQueue();
    if (!q.length) return 0;
    const keep: QueuedRating[] = [];
    let synced = 0;
    for (const r of q) {
      if (r.user_id !== userId) { keep.push(r); continue; }
      const payload: QueuedRating = {
        ...r,
        photo_url: getPlatePhotoUrl(r.photo_url),
      };
      const { error } = await supabase.from('ratings').insert(payload);
      if (!error || error.code === '23505') synced++;
      else keep.push(r);
    }
    await saveQueue(keep);
    return synced;
  } finally {
    flushing = false;
  }
}

/** Returns the public CDN URL for an uploaded plate photo */
export function getPlatePhotoUrl(path: string | null | undefined): string | null {
  if (!path) return null;
  if (path.startsWith('http://') || path.startsWith('https://')) return path;
  const { data } = supabase.storage.from('plate-photos').getPublicUrl(path);
  console.log(data);
  return data?.publicUrl || null;
}

/** Sorts meal comments by time added (created_at descending, newest first) */
export function sortCommentsByTimeAdded(comments: MealComment[]): MealComment[] {
  return [...comments].sort((a, b) => {
    const parseTime = (s?: string | null) => {
      if (!s) return 0;
      const t = Date.parse(s.includes('T') ? s : s.replace(' ', 'T'));
      return isNaN(t) ? 0 : t;
    };
    const timeA = parseTime(a.created_at);
    const timeB = parseTime(b.created_at);
    if (timeA !== timeB) return timeB - timeA;
    return (b.meal_date || '').localeCompare(a.meal_date || '');
  });
}

/** Formats review creation timestamp for admin dashboard display (e.g. "Today, 1:15 PM") */
export function formatReviewTime(dateStr?: string | null): string {
  if (!dateStr) return '';
  try {
    const normalized = dateStr.includes('T') ? dateStr : dateStr.replace(' ', 'T');
    const d = new Date(normalized);
    if (isNaN(d.getTime())) return '';

    const now = new Date();
    const isToday =
      d.getDate() === now.getDate() &&
      d.getMonth() === now.getMonth() &&
      d.getFullYear() === now.getFullYear();

    const yesterday = new Date();
    yesterday.setDate(now.getDate() - 1);
    const isYesterday =
      d.getDate() === yesterday.getDate() &&
      d.getMonth() === yesterday.getMonth() &&
      d.getFullYear() === yesterday.getFullYear();

    const timeStr = d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });

    if (isToday) return `Today, ${timeStr}`;
    if (isYesterday) return `Yesterday, ${timeStr}`;
    const dateStrFormatted = d.toLocaleDateString([], { month: 'short', day: 'numeric' });
    return `${dateStrFormatted}, ${timeStr}`;
  } catch {
    return '';
  }
}

/** Fetches recent reviews and comments for the admin dashboard, sorted by time added */
export async function getRecentMealComments(
  limit = 100,
  hostelId?: string | null
): Promise<MealComment[]> {
  try {
    // 1. Try RPC with p_hostel_id
    if (hostelId) {
      const { data: rpcHostel, error: errHostel } = await supabase.rpc(
        'get_recent_meal_comments',
        { limit_count: limit, p_hostel_id: hostelId }
      );
      if (!errHostel && Array.isArray(rpcHostel) && rpcHostel.length > 0) {
        return sortCommentsByTimeAdded(
          rpcHostel.map((r: any) => ({
            rating_id: r.rating_id ?? r.id,
            meal_id: r.meal_id,
            meal_date: r.meal_date ?? '',
            meal_type: r.meal_type ?? '',
            rating: r.rating ?? r.stars ?? 0,
            comment: r.comment ?? '',
            photo_url: getPlatePhotoUrl(r.photo_url),
            tags: Array.isArray(r.tags) ? r.tags : [],
            created_at: r.created_at ?? '',
          }))
        );
      }
    }

    // 2. Try default RPC
    const { data: rpcData, error: rpcErr } = await supabase.rpc(
      'get_recent_meal_comments',
      { limit_count: limit }
    );
    if (!rpcErr && Array.isArray(rpcData) && rpcData.length > 0) {
      return sortCommentsByTimeAdded(
        rpcData.map((r: any) => ({
          rating_id: r.rating_id ?? r.id,
          meal_id: r.meal_id,
          meal_date: r.meal_date ?? '',
          meal_type: r.meal_type ?? '',
          rating: r.rating ?? r.stars ?? 0,
          comment: r.comment ?? '',
          photo_url: getPlatePhotoUrl(r.photo_url),
          tags: Array.isArray(r.tags) ? r.tags : [],
          created_at: r.created_at ?? '',
        }))
      );
    }

    // 3. Fallback direct query on ratings table joined with meals
    const { data: fallback, error: fbErr } = await supabase
      .from('ratings')
      .select('id, meal_id, stars, comment, tags, photo_url, skipped, created_at, meals(id, meal_date, meal_type, hostel_id)')
      .eq('skipped', false)
      .order('created_at', { ascending: false, nullsFirst: false })
      .limit(limit);

    if (!fbErr && Array.isArray(fallback) && fallback.length > 0) {
      const filtered = fallback.filter((f: any) => {
        if (hostelId && f.meals?.hostel_id) {
          return f.meals.hostel_id === hostelId;
        }
        return true;
      });

      return sortCommentsByTimeAdded(
        filtered.map((f: any) => ({
          rating_id: f.id,
          meal_id: f.meal_id,
          meal_date: f.meals?.meal_date ?? '',
          meal_type: f.meals?.meal_type ?? '',
          rating: f.stars ?? 0,
          comment: f.comment ?? '',
          photo_url: getPlatePhotoUrl(f.photo_url),
          tags: Array.isArray(f.tags) ? f.tags : [],
          created_at: f.created_at ?? '',
        }))
      );
    }
  } catch (e) {
    console.warn('Error fetching recent meal comments:', e);
  }
  return [];
}
