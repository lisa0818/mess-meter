import { useEffect, useState } from 'react';
import {
  Alert,
  KeyboardAvoidingView,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { Card, PrimaryButton } from '../components/ui';
import { useAuth } from '../lib/auth';
import {
  createHostel,
  generateInviteCode,
  getAvailableHostels,
  HostelSummary,
  joinHostelWithCode,
} from '../lib/hostels';
import { supabase } from '../lib/supabase';
import { useTheme } from '../theme/ThemeContext';
import {
  COLORS,
  GLOBAL_STYLES,
  RADIUS,
  SPACING,
  TYPOGRAPHY,
} from '../theme/designSystem';

export default function Join() {
  const insets = useSafeAreaInsets();
  const { isDark, colors } = useTheme();
  const [mode, setMode] = useState<'join' | 'create'>('join');
  const [code, setCode] = useState('');
  const [hostelName, setHostelName] = useState('');
  const [inviteCode, setInviteCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [availableHostels, setAvailableHostels] = useState<HostelSummary[]>([]);
  const { refreshProfile } = useAuth();

  useEffect(() => {
    getAvailableHostels().then((list) => {
      setAvailableHostels(list);
    });
  }, []);

  const handleHostelNameChange = (text: string) => {
    setHostelName(text);
    setErrorMsg(null);
    if (!inviteCode || inviteCode.length <= 6) {
      setInviteCode(generateInviteCode(text));
    }
  };

  const submitJoin = async () => {
    setErrorMsg(null);
    const cleanCode = code.trim().toUpperCase();
    if (!cleanCode) {
      setErrorMsg('Please enter your hostel invite code.');
      return;
    }
    setBusy(true);
    try {
      await joinHostelWithCode(cleanCode);
      await refreshProfile();
    } catch (e: any) {
      setErrorMsg(e?.message || `Hostel with invite code "${cleanCode}" does not exist.`);
    } finally {
      setBusy(false);
    }
  };

  const submitCreate = async () => {
    setErrorMsg(null);
    if (!hostelName.trim() || hostelName.trim().length < 2) {
      setErrorMsg('Please enter a valid hostel name (e.g. "Cauvery Hostel").');
      return;
    }
    const finalCode = (inviteCode || generateInviteCode(hostelName)).trim().toUpperCase();
    if (finalCode.length < 3 || finalCode.length > 10) {
      setErrorMsg('Invite code must be between 3 and 10 characters.');
      return;
    }
    setBusy(true);
    try {
      const res = await createHostel(hostelName, finalCode);
      await refreshProfile();
      Alert.alert(
        'Hostel Created 🎉',
        `Welcome! Share invite code "${res.invite_code}" with students to join your hostel.`
      );
    } catch (e: any) {
      setErrorMsg(e?.message || 'Could not register hostel.');
    } finally {
      setBusy(false);
    }
  };

  return (
    <KeyboardAvoidingView
      style={[s.screen, { backgroundColor: colors.background }]}
      behavior={Platform.OS === 'ios' ? 'padding' : undefined}
      keyboardVerticalOffset={Platform.OS === 'ios' ? insets.top : 0}
    >
      <ScrollView
        keyboardShouldPersistTaps="handled"
        keyboardDismissMode="on-drag"
        contentContainerStyle={[
          s.content,
          {
            paddingTop: Math.max(insets.top + SPACING.md, 36),
            paddingBottom: Math.max(insets.bottom + SPACING.xl, 90),
          },
        ]}
        showsVerticalScrollIndicator={false}
      >
        <View style={s.innerWrapper}>
          <View style={s.hero}>
            <View style={[s.brandBadge, { backgroundColor: colors.primaryLight, borderColor: colors.primary }]}>
              <Text style={s.brandBadgeEmoji}>{mode === 'join' ? '🏠' : '🏢'}</Text>
            </View>
            <Text
              style={[
                TYPOGRAPHY.h1,
                { color: colors.textMain, textAlign: 'center' },
              ]}
            >
              {mode === 'join' ? 'Join Your Hostel' : 'Register Your Hostel'}
            </Text>
            <Text style={[s.tagline, { color: colors.textSecondary }]}>
              {mode === 'join'
                ? 'Enter the 6-character code provided by your mess committee or warden.'
                : 'Set up your mess to schedule menus, create student polls, and review ratings.'}
            </Text>
          </View>

          <Card variant="bordered" style={s.card}>
            {errorMsg ? (
              <View
                style={[
                  s.errorBox,
                  {
                    backgroundColor: isDark ? 'rgba(239, 68, 68, 0.15)' : '#FEF2F2',
                    borderColor: colors.danger,
                  },
                ]}
              >
                <Text style={[s.errorText, { color: colors.danger }]}>⚠️ {errorMsg}</Text>
              </View>
            ) : null}

            {mode === 'join' ? (
              <>
                <Text style={[s.inputLabel, { color: colors.textMuted }]}>HOSTEL INVITE CODE</Text>
                <TextInput
                  style={[
                    s.input,
                    {
                      backgroundColor: colors.surfaceSubtle,
                      borderColor: errorMsg ? colors.danger : colors.border,
                      color: colors.textMain,
                    },
                  ]}
                  placeholder="MESS01"
                  placeholderTextColor={colors.textMuted}
                  autoCapitalize="characters"
                  autoCorrect={false}
                  value={code}
                  onChangeText={(text) => {
                    setCode(text.toUpperCase());
                    setErrorMsg(null);
                  }}
                />

                {availableHostels.length > 0 && (
                  <View style={s.availableWrap}>
                    <Text style={[s.availableTitle, { color: colors.textMuted }]}>
                      TAP TO SELECT AN ACTIVE HOSTEL:
                    </Text>
                    <View style={s.chipsRow}>
                      {availableHostels.map((h) => {
                        const hCode = h.invite_code || '';
                        const isSelected = code && hCode ? code.toUpperCase() === hCode.toUpperCase() : false;
                        return (
                          <Pressable
                            key={h.id}
                            style={[
                              s.hostelChip,
                              {
                                backgroundColor: isSelected ? colors.primaryLight : colors.surfaceSubtle,
                                borderColor: isSelected ? colors.primary : colors.border,
                              },
                            ]}
                            onPress={() => {
                              if (hCode) {
                                setCode(hCode);
                                setErrorMsg(null);
                              }
                            }}
                          >
                            <Text
                              style={[
                                s.chipText,
                                {
                                  color: isSelected ? colors.primary : colors.textMain,
                                  fontWeight: isSelected ? '700' : '600',
                                },
                              ]}
                            >
                              🏠 {h.name} {hCode ? `(${hCode})` : ''}
                            </Text>
                          </Pressable>
                        );
                      })}
                    </View>
                  </View>
                )}

                <PrimaryButton
                  label="Join Hostel"
                  onPress={submitJoin}
                  busy={busy}
                  style={s.submitBtn}
                />

              <View style={[s.divider, { backgroundColor: colors.border }]} />

              <Pressable
                style={s.switchModeBtn}
                onPress={() => {
                  setMode('create');
                  if (!inviteCode) setInviteCode(generateInviteCode());
                }}
                hitSlop={8}
              >
                <Text style={[s.switchModeText, { color: colors.primary }]}>
                  Warden or Mess Committee? Register a new hostel →
                </Text>
              </Pressable>
            </>
          ) : (
            <>
              <Text style={[s.label, { color: colors.textMuted }]}>HOSTEL NAME</Text>
              <TextInput
                style={[s.textInput, { backgroundColor: colors.surfaceSubtle, borderColor: colors.border, color: colors.textMain }]}
                placeholder="e.g. Cauvery Hostel"
                placeholderTextColor={colors.textMuted}
                value={hostelName}
                onChangeText={handleHostelNameChange}
              />

              <View style={[GLOBAL_STYLES.rowBetween, { marginTop: SPACING.md, marginBottom: SPACING.xs }]}>
                <Text style={[s.label, { color: colors.textMuted, marginBottom: 0 }]}>INVITE CODE</Text>
                <Pressable
                  onPress={() => setInviteCode(generateInviteCode(hostelName))}
                  hitSlop={6}
                >
                  <Text style={[s.regenerateText, { color: colors.primary }]}>🎲 Regenerate</Text>
                </Pressable>
              </View>
              <TextInput
                style={[s.input, { backgroundColor: colors.surfaceSubtle, borderColor: colors.border, color: colors.textMain }]}
                placeholder="CAUV24"
                placeholderTextColor={colors.textMuted}
                autoCapitalize="characters"
                autoCorrect={false}
                maxLength={10}
                value={inviteCode}
                onChangeText={(text) => setInviteCode(text.toUpperCase())}
              />

              <PrimaryButton
                label="Create Hostel & Start as Admin"
                onPress={submitCreate}
                busy={busy}
                style={s.submitBtn}
              />

              <View style={[s.divider, { backgroundColor: colors.border }]} />

              <Pressable
                style={s.switchModeBtn}
                onPress={() => setMode('join')}
                hitSlop={8}
              >
                <Text style={[s.switchModeText, { color: colors.textSecondary }]}>
                  ← Back to Join Hostel with Code
                </Text>
              </Pressable>
            </>
          )}

          <Pressable
            style={s.signoutBtn}
            onPress={() => supabase.auth.signOut()}
            hitSlop={8}
          >
            <Text style={[s.signoutText, { color: colors.textMuted }]}>Sign out of this account</Text>
          </Pressable>
        </Card>
      </View>
    </ScrollView>
  </KeyboardAvoidingView>
  );
}

const s = StyleSheet.create({
  screen: {
    flex: 1,
    backgroundColor: COLORS.background,
  },
  content: {
    flexGrow: 1,
    paddingHorizontal: SPACING.lg,
  },
  innerWrapper: {
    width: '100%',
    maxWidth: 420,
    alignSelf: 'center',
  },
  hero: {
    alignItems: 'center',
    marginBottom: SPACING.lg,
  },
  brandBadge: {
    width: 60,
    height: 60,
    borderRadius: 30,
    backgroundColor: COLORS.primaryLight,
    alignItems: 'center',
    justifyContent: 'center',
    marginBottom: SPACING.sm,
    borderWidth: 1,
    borderColor: COLORS.primary,
  },
  brandBadgeEmoji: {
    fontSize: 28,
  },
  tagline: {
    ...TYPOGRAPHY.body,
    color: COLORS.textSecondary,
    marginTop: SPACING.xs,
    textAlign: 'center',
    paddingHorizontal: SPACING.md,
  },
  card: {
    padding: SPACING.lg,
  },
  inputLabel: {
    ...TYPOGRAPHY.caption,
    textTransform: 'uppercase',
    letterSpacing: 0.8,
    color: COLORS.textMuted,
    marginBottom: SPACING.xs,
    textAlign: 'center',
  },
  label: {
    ...TYPOGRAPHY.caption,
    textTransform: 'uppercase',
    letterSpacing: 0.8,
    fontWeight: '700',
    marginBottom: SPACING.xs,
  },
  input: {
    backgroundColor: COLORS.surfaceSubtle,
    borderRadius: RADIUS.md,
    borderWidth: 1,
    borderColor: COLORS.border,
    paddingHorizontal: SPACING.md,
    paddingVertical: 14,
    fontSize: 22,
    fontWeight: '800',
    letterSpacing: 4,
    textAlign: 'center',
    color: COLORS.textMain,
    marginBottom: SPACING.md,
  },
  textInput: {
    backgroundColor: COLORS.surfaceSubtle,
    borderRadius: RADIUS.md,
    borderWidth: 1,
    borderColor: COLORS.border,
    paddingHorizontal: SPACING.md,
    paddingVertical: 12,
    fontSize: 15,
    color: COLORS.textMain,
    marginBottom: SPACING.xs,
  },
  submitBtn: {
    marginTop: SPACING.sm,
  },
  divider: {
    height: 1,
    marginVertical: SPACING.lg,
  },
  switchModeBtn: {
    alignItems: 'center',
    paddingVertical: SPACING.xs,
  },
  switchModeText: {
    ...TYPOGRAPHY.body,
    fontWeight: '600',
    textAlign: 'center',
    fontSize: 13,
  },
  regenerateText: {
    ...TYPOGRAPHY.caption,
    fontWeight: '700',
  },
  signoutBtn: {
    marginTop: SPACING.md,
    alignItems: 'center',
    paddingVertical: SPACING.xs,
  },
  signoutText: {
    ...TYPOGRAPHY.caption,
    color: COLORS.textMuted,
    fontWeight: '600',
  },
  errorBox: {
    padding: SPACING.md,
    borderRadius: RADIUS.md,
    borderWidth: 1,
    marginBottom: SPACING.md,
  },
  errorText: {
    ...TYPOGRAPHY.body,
    fontSize: 13,
    fontWeight: '600',
  },
  availableWrap: {
    marginBottom: SPACING.md,
  },
  availableTitle: {
    ...TYPOGRAPHY.caption,
    fontSize: 11,
    letterSpacing: 0.8,
    marginBottom: SPACING.xs,
    textAlign: 'center',
  },
  chipsRow: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: SPACING.xs,
    justifyContent: 'center',
  },
  hostelChip: {
    paddingHorizontal: SPACING.sm + 2,
    paddingVertical: 6,
    borderRadius: RADIUS.full,
    borderWidth: 1,
  },
  chipText: {
    fontSize: 12,
  },
});
