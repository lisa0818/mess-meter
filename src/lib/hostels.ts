import { supabase } from './supabase';

const CLEAN_CHARS = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

/**
 * Generates a clean, memorable uppercase invite code.
 * If a hostel name is provided, derives the first 3-4 letters from the name.
 * Example: "Cauvery Hostel" -> "CAUV48", "Nilgiri" -> "NILG79"
 */
export function generateInviteCode(hostelName?: string): string {
  const randomChar = () => CLEAN_CHARS[Math.floor(Math.random() * CLEAN_CHARS.length)];
  const randomNum = () => Math.floor(10 + Math.random() * 90); // 2-digit number 10-99

  if (hostelName && hostelName.trim().length >= 2) {
    // Extract first word, strip special characters, take up to 4 chars
    const cleaned = hostelName
      .trim()
      .toUpperCase()
      .replace(/[^A-Z]/g, '');

    const prefix = cleaned.length >= 3 ? cleaned.slice(0, 4) : cleaned.padEnd(3, randomChar());
    return `${prefix}${randomNum()}`;
  }

  // Fallback: 6-character random token
  return Array.from({ length: 6 }, randomChar).join('');
}

export interface CreatedHostel {
  id: string;
  name: string;
  invite_code: string;
}

/**
 * Calls the create_hostel RPC to create a new hostel and promotes caller to admin.
 */
export async function createHostel(name: string, inviteCode: string): Promise<CreatedHostel> {
  const cleanName = name.trim();
  const cleanCode = inviteCode.trim().toUpperCase();

  const { data, error } = await supabase.rpc('create_hostel', {
    p_name: cleanName,
    p_code: cleanCode,
  });

  if (error) {
    throw error;
  }

  return data as CreatedHostel;
}

/**
 * Fetches the invite code for a given hostel ID.
 * Defensively checks 'invite_code', 'join_code', and 'code' columns.
 */
export async function getHostelInviteCode(hostelId: string): Promise<string | null> {
  try {
    const { data: invData, error: invErr } = await supabase
      .from('hostels')
      .select('invite_code')
      .eq('id', hostelId)
      .maybeSingle();

    if (!invErr && (invData as any)?.invite_code) {
      return (invData as any).invite_code;
    }

    // Fallback if column was named 'join_code'
    const { data: joinData } = await supabase
      .from('hostels')
      .select('join_code')
      .eq('id', hostelId)
      .maybeSingle();

    if ((joinData as any)?.join_code) {
      return (joinData as any).join_code;
    }

    // Fallback if column was named 'code'
    const { data: codeData } = await supabase
      .from('hostels')
      .select('code')
      .eq('id', hostelId)
      .maybeSingle();

    return (codeData as any)?.code || null;
  } catch {
    return null;
  }
}

/**
 * Leaves the current hostel for the authenticated user:
 * 1. Executes the leave_hostel RPC.
 * 2. Falls back to a direct profile update (hostel_id: null, role: 'student') if RPC is not deployed yet.
 */
export async function leaveCurrentHostel(userId?: string): Promise<void> {
  // 1. Try secure RPC
  const { error: rpcError } = await supabase.rpc('leave_hostel');
  if (!rpcError) {
    return;
  }

  // 2. Direct table fallback
  let uid = userId;
  if (!uid) {
    const { data: authData } = await supabase.auth.getUser();
    uid = authData.user?.id;
  }

  if (!uid) {
    throw new Error(rpcError?.message || 'Authentication required to leave hostel.');
  }

  const { error: updateError } = await supabase
    .from('profiles')
    .update({ hostel_id: null, role: 'student' })
    .eq('id', uid);

  if (updateError) {
    throw new Error(updateError.message || rpcError.message || 'Failed to leave hostel.');
  }
}

/**
 * Joins a hostel via invite code:
 * 1. Calls join_hostel RPC.
 * 2. Direct table fallback (supporting invite_code, join_code, and code columns).
 * 3. Auto-seeds default demo hostel MESS01 if requested and not found.
 */
export async function joinHostelWithCode(rawCode: string): Promise<string> {
  const code = rawCode.trim().toUpperCase();
  if (!code) {
    throw new Error('Please enter a valid hostel invite code.');
  }

  const { data: authData } = await supabase.auth.getUser();
  const uid = authData.user?.id;
  if (!uid) {
    throw new Error('Authentication required. Please sign in again.');
  }

  // 1. Ensure profile exists in profiles table before joining
  await supabase
    .from('profiles')
    .upsert({ id: uid, role: 'student' }, { onConflict: 'id' });

  // 2. Try secure RPC first
  const { data: rpcRes, error: rpcError } = await supabase.rpc('join_hostel', { code });
  if (!rpcError) {
    // Verify that the profile actually got updated with hostel_id
    const { data: checkProf } = await supabase
      .from('profiles')
      .select('hostel_id')
      .eq('id', uid)
      .maybeSingle();

    if (checkProf?.hostel_id) {
      return (rpcRes as any)?.hostel_name || code;
    }
  }

  // 3. Direct table fallback: lookup hostel by invite_code, join_code, or code
  let matchedHostel: { id: string; name: string } | null = null;

  try {
    const { data: hByInvite } = await supabase
      .from('hostels')
      .select('id, name, invite_code')
      .ilike('invite_code', code)
      .maybeSingle();

    if (hByInvite) {
      matchedHostel = hByInvite;
    }
  } catch {
    // invite_code column may not exist yet
  }

  if (!matchedHostel) {
    try {
      const { data: hByJoin } = await supabase
        .from('hostels')
        .select('id, name, join_code')
        .ilike('join_code', code)
        .maybeSingle();

      if (hByJoin) {
        matchedHostel = hByJoin;
      }
    } catch {
      // Ignore
    }
  }

  if (!matchedHostel) {
    try {
      const { data: hByCode } = await supabase
        .from('hostels')
        .select('id, name, code')
        .ilike('code', code)
        .maybeSingle();

      if (hByCode) {
        matchedHostel = hByCode;
      }
    } catch {
      // Ignore
    }
  }

  if (matchedHostel) {
    const { error: pErr } = await supabase
      .from('profiles')
      .upsert(
        { id: uid, hostel_id: matchedHostel.id, role: 'student' },
        { onConflict: 'id' }
      );

    if (!pErr) {
      return matchedHostel.name;
    }
    throw new Error(pErr.message || 'Could not link profile to hostel.');
  }

  // 4. Auto-seed MESS01 demo hostel if user entered MESS01 and it didn't exist
  if (code === 'MESS01') {
    try {
      let insertedId: string | null = null;
      let insertedName = 'Demo Hostel A';

      // Try inserting with both invite_code and join_code
      const { data: newH } = await supabase
        .from('hostels')
        .upsert(
          {
            id: 'a0000000-0000-0000-0000-000000000001',
            name: 'Demo Hostel A',
            invite_code: 'MESS01',
            join_code: 'MESS01',
          } as any,
          { onConflict: 'id' }
        )
        .select()
        .maybeSingle();

      if (newH?.id) {
        insertedId = newH.id;
        insertedName = newH.name;
      } else {
        // Fallback with just invite_code
        const { data: invOnlyH } = await supabase
          .from('hostels')
          .upsert(
            {
              id: 'a0000000-0000-0000-0000-000000000001',
              name: 'Demo Hostel A',
              invite_code: 'MESS01',
            },
            { onConflict: 'id' }
          )
          .select()
          .maybeSingle();

        if (invOnlyH?.id) {
          insertedId = invOnlyH.id;
          insertedName = invOnlyH.name;
        }
      }

      const hId = insertedId || 'a0000000-0000-0000-0000-000000000001';
      const { error: seedPErr } = await supabase
        .from('profiles')
        .upsert(
          { id: uid, hostel_id: hId, role: 'student' },
          { onConflict: 'id' }
        );

      if (!seedPErr) {
        return insertedName;
      }
    } catch {
      // Ignore
    }
  }

  throw new Error(
    rpcError?.message || `Hostel with invite code "${code}" does not exist. Please check with your mess committee.`
  );
}

export type HostelSummary = {
  id: string;
  name: string;
  invite_code: string;
};

/**
 * Fetches all available hostels for quick selection during onboarding.
 * Supports 'invite_code', 'join_code', and 'code' column names.
 */
export async function getAvailableHostels(): Promise<HostelSummary[]> {
  try {
    // 1. Try querying with invite_code
    const { data, error } = await supabase
      .from('hostels')
      .select('id, name, invite_code')
      .order('name');

    if (!error && Array.isArray(data)) {
      return data.map((h: any) => ({
        id: h.id,
        name: h.name,
        invite_code: h.invite_code || '',
      }));
    }

    // 2. Fallback if column is named 'join_code'
    const { data: joinData } = await supabase
      .from('hostels')
      .select('id, name, join_code')
      .order('name');

    if (Array.isArray(joinData)) {
      return joinData.map((h: any) => ({
        id: h.id,
        name: h.name,
        invite_code: h.join_code || '',
      }));
    }

    // 3. Fallback if column is named 'code'
    const { data: codeData } = await supabase
      .from('hostels')
      .select('id, name, code')
      .order('name');

    if (Array.isArray(codeData)) {
      return codeData.map((h: any) => ({
        id: h.id,
        name: h.name,
        invite_code: h.code || '',
      }));
    }
  } catch {
    // Fail gracefully
  }
  return [];
}
