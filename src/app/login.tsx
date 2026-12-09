import { useRef, useState } from 'react';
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
import { supabase } from '../lib/supabase';
import { useTheme } from '../theme/ThemeContext';
import {
  COLORS,
  RADIUS,
  SPACING,
  TYPOGRAPHY,
} from '../theme/designSystem';

export default function Login() {
  const insets = useSafeAreaInsets();
  const { colors } = useTheme();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [mode, setMode] = useState<'in' | 'up'>('in');
  const [busy, setBusy] = useState(false);
  const passwordRef = useRef<any>(null);

  const submit = async () => {
    if (!email.includes('@') || password.length < 6) {
      Alert.alert(
        'Invalid details',
        'Enter a valid email address and a password of at least 6 characters.'
      );
      return;
    }
    setBusy(true);
    try {
      const creds = { email: email.trim(), password };
      if (mode === 'in') {
        const { error } = await supabase.auth.signInWithPassword(creds);
        if (error) Alert.alert('Could not continue', error.message);
        return;
      }

      const { data, error } = await supabase.auth.signUp(creds);
      if (error) {
        Alert.alert('Could not continue', error.message);
      } else if (!data.session) {
        Alert.alert(
          'Verify your email',
          `Email confirmation is required before you can sign in. Open the verification link sent to ${email.trim()}, then come back and sign in.`
        );
        setMode('in');
      }
    } catch (error) {
      Alert.alert(
        'Could not connect',
        error instanceof Error ? error.message : 'Please check your connection and try again.'
      );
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
          {/* Brand Hero */}
          <View style={s.hero}>
            <View style={[s.brandBadge, { backgroundColor: colors.primaryLight, borderColor: colors.primary }]}>
              <Text style={s.brandBadgeEmoji}>🍛</Text>
            </View>
            <Text style={[TYPOGRAPHY.h1, { color: colors.textMain, textAlign: 'center' }]}>
              Mess Meter
            </Text>
            <Text style={[s.tagline, { color: colors.textSecondary }]}>
              Rate every meal in 10 seconds. Real quality change.
            </Text>
          </View>

          {/* Auth Form Card */}
          <Card variant="bordered" style={s.authCard}>
            {/* Segmented Mode Selector */}
            <View style={[s.segmentContainer, { backgroundColor: colors.surfaceSubtle }]}>
              <Pressable
                style={[
                  s.segmentTab,
                  mode === 'in'
                    ? [s.segmentTabActive, { backgroundColor: colors.surface }]
                    : s.segmentTabInactive,
                ]}
                onPress={() => setMode('in')}
              >
                <Text
                  style={[
                    s.segmentText,
                    mode === 'in'
                      ? [s.segmentTextActive, { color: colors.textMain }]
                      : [s.segmentTextInactive, { color: colors.textMuted }],
                  ]}
                >
                  Sign In
                </Text>
              </Pressable>

              <Pressable
                style={[
                  s.segmentTab,
                  mode === 'up'
                    ? [s.segmentTabActive, { backgroundColor: colors.surface }]
                    : s.segmentTabInactive,
                ]}
                onPress={() => setMode('up')}
              >
                <Text
                  style={[
                    s.segmentText,
                    mode === 'up'
                      ? [s.segmentTextActive, { color: colors.textMain }]
                      : [s.segmentTextInactive, { color: colors.textMuted }],
                  ]}
                >
                  Create Account
                </Text>
              </Pressable>
            </View>

            <Text style={[s.inputLabel, { color: colors.textMuted }]}>CAMPUS EMAIL</Text>
            <TextInput
              style={[
                s.input,
                {
                  backgroundColor: colors.surfaceSubtle,
                  borderColor: colors.border,
                  color: colors.textMain,
                },
              ]}
              placeholder="student@university.edu"
              placeholderTextColor={colors.textMuted}
              autoCapitalize="none"
              keyboardType="email-address"
              autoComplete="email"
              textContentType="emailAddress"
              returnKeyType="next"
              onSubmitEditing={() => passwordRef.current?.focus()}
              blurOnSubmit={false}
              value={email}
              onChangeText={setEmail}
            />

            <Text style={[s.inputLabel, { color: colors.textMuted, marginTop: SPACING.md }]}>PASSWORD</Text>
            <TextInput
              ref={passwordRef}
              style={[
                s.input,
                {
                  backgroundColor: colors.surfaceSubtle,
                  borderColor: colors.border,
                  color: colors.textMain,
                },
              ]}
              placeholder="At least 6 characters"
              placeholderTextColor={colors.textMuted}
              secureTextEntry
              autoComplete="password"
              textContentType="password"
              returnKeyType="done"
              onSubmitEditing={submit}
              value={password}
              onChangeText={setPassword}
            />

            <PrimaryButton
              label={mode === 'in' ? 'Sign In' : 'Create Account'}
              onPress={submit}
              busy={busy}
              style={s.submitBtn}
            />
          </Card>

          {/* Footer info */}
          <View style={s.footer}>
            <Text style={[s.footerText, { color: colors.textMuted }]}>
              🔒 100% Anonymous Ratings · Direct to Mess Management
            </Text>
          </View>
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
    marginTop: 2,
    textAlign: 'center',
  },
  authCard: {
    padding: SPACING.lg,
  },
  segmentContainer: {
    flexDirection: 'row',
    backgroundColor: COLORS.surfaceSubtle,
    borderRadius: RADIUS.md,
    padding: 3,
    marginBottom: SPACING.lg,
  },
  segmentTab: {
    flex: 1,
    paddingVertical: 10,
    alignItems: 'center',
    justifyContent: 'center',
    borderRadius: RADIUS.sm,
  },
  segmentTabActive: {
    backgroundColor: COLORS.surface,
    ...Platform.select({
      ios: {
        shadowColor: '#000',
        shadowOffset: { width: 0, height: 1 },
        shadowOpacity: 0.08,
        shadowRadius: 2,
      },
      android: {
        elevation: 1,
      },
    }),
  },
  segmentTabInactive: {},
  segmentText: {
    fontSize: 13,
    fontWeight: '600',
  },
  segmentTextActive: {
    color: COLORS.textMain,
    fontWeight: '700',
  },
  segmentTextInactive: {
    color: COLORS.textMuted,
  },
  inputLabel: {
    ...TYPOGRAPHY.caption,
    textTransform: 'uppercase',
    letterSpacing: 0.8,
    color: COLORS.textMuted,
    marginBottom: SPACING.xs,
  },
  input: {
    backgroundColor: COLORS.surfaceSubtle,
    borderRadius: RADIUS.md,
    borderWidth: 1,
    borderColor: COLORS.border,
    paddingHorizontal: SPACING.md,
    paddingVertical: 12,
    fontSize: 15,
    color: COLORS.textMain,
  },
  submitBtn: {
    marginTop: SPACING.lg,
  },
  footer: {
    marginTop: SPACING.xl,
    alignItems: 'center',
  },
  footerText: {
    ...TYPOGRAPHY.caption,
    color: COLORS.textMuted,
    textAlign: 'center',
  },
});


