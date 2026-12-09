# Mess Meter

Mess Meter is a cross-platform hostel mess feedback app built with Expo, React Native, and Supabase. It gives students a fast way to rate daily meals and lets mess administrators turn that feedback into practical menu decisions.

## What the app does

### For students

- Browse the current day's breakfast, lunch, snacks, and dinner menus.
- Submit a 1-5 star rating for each meal.
- Mark skipped meals.
- Select feedback tags such as "Great taste", "Too oily", "Cold", or "Small portion".
- Add an optional text review and attach a plate photo.
- Save ratings while offline and automatically sync them when the connection returns.
- Join a hostel using a shared invite code.
- Vote for the preferred option in weekly meal polls.
- Send bug reports, feature ideas, or general feedback.
- Receive scheduled daily meal reminders.
- Switch between light and dark themes.
- Change their password, leave a hostel, or sign out.

### For mess administrators

- Manage menus for different dates and meal slots.
- Edit, add, delete, and copy meal slots.
- View live student rating summaries and analytics.
- Review the lowest-rated meals over configurable time ranges.
- See common feedback tags, meal-type averages, and recent student reviews.
- View and open submitted plate photos.
- Create and close weekly menu polls.
- Monitor live poll results and total student votes.

## How data and access work

Each user belongs to a hostel profile. Students can only submit ratings and participate in polls for their assigned hostel, while administrators can manage and view data for their hostel. Authentication, menus, ratings, polls, feedback, profiles, and analytics are backed by Supabase.

The app requires a Supabase backend for a full working experience. Several database RPC functions and row-level security policies are included in the migration files under `supabase/migrations`.

## Tech stack

- Expo SDK 58
- React Native 0.88
- React 19
- Expo Router with file-based routing
- TypeScript
- Supabase Auth, PostgreSQL, Storage, Realtime, and RPC
- AsyncStorage for local preferences and offline rating queues
- NetInfo for connectivity detection
- Expo Notifications and Haptics
- Expo Image Picker
- React Native Gifted Charts

## Project structure

```text
src/
  app/            Expo Router screens and layouts
    (tabs)/       Today, voting, trends, profile, menu, and admin tabs
  components/     Reusable UI and loading components
  lib/            Supabase, auth, ratings, polls, menus, hostel, and notification logic
  theme/          Theme context and design tokens
supabase/
  migrations/     Database schema, policies, RPC functions, and demo seed setup
scripts/
  seed-demo-week.js  Seeds example menus and demo ratings
assets/
  images/         App icons and splash assets
```

## Prerequisites

- Node.js 20 or later
- npm
- Expo CLI through `npx`
- A Supabase project
- Android Studio, an Android emulator, Xcode and iOS Simulator, or Expo Go

## Supabase setup

1. Create a Supabase project.
2. Open the Supabase SQL editor.
3. Apply every file in `supabase/migrations` in numbered order, starting at `000_initial_schema.sql` and ending with `016_fix_admin_reviews_and_ratings.sql`.

The migrations create the required tables and RPC functions, configure row-level security, add the plate-photo storage bucket, and include supporting demo data.

Create a `.env` file in the project root:

```env
EXPO_PUBLIC_SUPABASE_URL=https://your-project-ref.supabase.co
EXPO_PUBLIC_SUPABASE_KEY=your-supabase-publishable-or-anon-key
```

`EXPO_PUBLIC_SUPABASE_ANON_KEY` is also accepted as an alternative key name.

Do not use a Supabase service-role key in the mobile app or commit secret environment values.

## Install and run

Install dependencies:

```bash
npm install
```

Start the Expo development server:

```bash
npm start
```

You can then open the app on:

- Expo Go
- An Android emulator
- An iOS simulator
- A web browser

Platform-specific commands are also available:

```bash
npm run android
npm run ios
npm run web
```

## Demo data

The repository includes a demo-week seeding script. It adds one week of sample menus and attempts to seed sample ratings if the required Supabase RPC migration is available.

Using a `.env` file:

```bash
npm run seed
```

To seed with an authenticated admin account:

```bash
node scripts/seed-demo-week.js admin@example.com your-password
```

The seed script uses the first available hostel in the database. When no hostel exists, it creates hostel-independent demo meals.

## Available scripts

| Command | Description |
| --- | --- |
| `npm start` | Start the Expo development server |
| `npm run android` | Start the app on Android |
| `npm run ios` | Start the app on iOS |
| `npm run web` | Start the app in a web browser |
| `npm run lint` | Run Expo/ESLint checks |
| `npm run seed` | Seed demo meals and ratings |

## Quality checks

Run the lint and TypeScript checks before submitting changes:

```bash
npm run lint
npx tsc --noEmit
```

## Building

An `eas.json` configuration is included for EAS previews and production builds.

Build an Android preview APK:

```bash
npx eas-cli@latest build --platform android --profile preview
```

Build for production:

```bash
npx eas-cli@latest build --platform all --profile production
```

Before a production build, update the app package identifier and signing configuration for your organization.
