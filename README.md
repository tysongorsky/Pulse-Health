# Pulse Health (SwiftUI + VS Code)

A native iPhone and Apple Watch health app with an account-first sign-in flow and a Premium subscription. Food logging and meal plans remain available locally; Xcode is required to compile, sign, and install the apps.

## Included
- SwiftUI tab navigation
- Brief animated launch screen that respects Reduce Motion
- Native Liquid Glass tab/navigation chrome, category filters, and prominent actions on iOS 26+
- Custom iPhone light/dark app icons; the Watch uses a 1024px icon that watchOS adapts for appearance, plus a matching `favicon.ico` for web use
- Local food diary using SwiftData
- One-tap preset food logging, reusable custom foods, editable entries, and category submenus including a dedicated BBQ & Grill menu
- Google account creation and sign-in, a StoreKit Premium subscription, and per-account cloud meal-plan sync
- AI-generated seven-day meal plans with editable preferences, allergy exclusions, nutrition estimates, and a review step before saving
- Seven-day calorie-log chart on Today
- Expanded starter food choices across searchable categories with nutrition labels, including BBQ mains, sides, and snacks
- Optional food photo attachment using the iOS photo picker
- Settings for appearance, a user-chosen nutrition target, and default meal
- Apple Health dashboard with daily and recent totals, 7/30/90-day metric charts, workouts, and sleep-stage details, organized into icon-labeled sections
- Optional Oura Ring integration with OAuth authorization, on-device Keychain token storage, and 30-day sleep, readiness, activity, stress, SpO₂, workout, session, cardiovascular, VO₂ max, and heart-rate data
- Health data refreshes on app launch and return to foreground; manual refresh controls sit at the bottom of the dashboards
- Additional HealthKit metrics including VO₂ max, walking heart rate, six-minute walk distance, swim activity, falls, time in daylight, and sleeping wrist temperature
- Compact, native scrollable Apple Watch lists with icon-labeled sections, prominent steps and calorie summaries, and drill-downs for detailed metrics; food calories sync from iPhone after Apple Health write access is approved
- No timers or polling loops; Oura syncs only after authorization, on app launch/foreground, or when manually refreshed

## Important HealthKit setup
1. Open the `.xcodeproj` in Xcode.
2. Confirm the **PulseHealth** and **PulseHealth Watch App** targets use a signing team that supports HealthKit.
3. The project includes HealthKit entitlements for both targets. If Xcode reports a signing or provisioning error, confirm your team can use HealthKit and refresh the provisioning profiles.
4. Keep the HealthKit usage descriptions in each target's generated Info.plist settings.

A free Personal Team may not be able to provision the HealthKit entitlement. If Xcode rejects it, the app can still build without HealthKit access, but real Health data will not be readable until signing supports it. Do not treat missing values as zero.

## Oura Ring setup
1. Register an API application at [Oura Cloud](https://cloud.ouraring.com/oauth/applications).
2. Add the exact redirect URI `pulsehealth://oura-auth` to that application.
3. In Xcode, set `OURA_CLIENT_ID` in the **PulseHealth** target's Build Settings to the application's client ID. It is not entered by users.
4. Set the Oura application's `OURA_CLIENT_ID` and `OURA_CLIENT_SECRET` as server secrets with `supabase secrets set OURA_CLIENT_ID=... OURA_CLIENT_SECRET=...`, then deploy the `oura-token` Edge Function with `supabase functions deploy oura-token`. The client secret must never be added to the iOS app.
5. In Pulse **Health** or **Settings → Oura Ring**, tap **Connect Oura**, sign in to Oura, and approve the requested permissions. Pulse then fetches available ring data.

Oura authorization uses OAuth authorization codes and PKCE; the token exchange happens server-side so the Oura client secret is not shipped in the app. Access tokens are stored in the iOS Keychain and expire according to Oura's token response; Pulse will ask you to reconnect when needed. Pulse does not send ring data to Apple Health or another service. Disconnect removes the token from the device; revoke the API app separately in your Oura account. Oura may limit API applications to 10 users until the application is approved.

## Google accounts and cloud setup
1. Create a Supabase project and enable **Google** under **Authentication → Sign In / Providers**. Create a Google OAuth web client in Google Cloud, then enter its client ID and client secret in the Supabase Google provider settings. Add the Supabase callback URL shown on that settings page to the Google OAuth client's authorized redirect URIs.
2. Add `pulsehealth://google-auth` to **Authentication → URL Configuration → Redirect URLs** in Supabase.
3. In Xcode's **PulseHealth** target Build Settings, set `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`. These values configure the account service and are not shown in the app. The publishable/anon key is public client configuration; never use a service-role key in the iOS app.
4. Run [`Resources/supabase-schema.sql`](Resources/supabase-schema.sql) in the Supabase SQL Editor. It creates the meal-plan table, per-user row-level security, and a server-side AI usage limit.
5. Google OAuth automatically creates an account for a new user or signs an existing user in. Users must sign in and have an active Premium subscription to open the app.

## Premium subscriptions
Create these **auto-renewable subscription** products in App Store Connect and add them to a subscription group:
- `ca.pulsehealth.app.premium.monthly`
- `ca.pulsehealth.app.premium.annual`

The app displays the localized product names and prices configured in App Store Connect, checks StoreKit entitlements before opening the app, and provides restore and subscription-management controls. Until both products are available to the current App Store Connect environment, the app stays on its subscription screen. Test purchases with an App Store sandbox tester.

## AI weekly meal plans
The planner calls a Supabase Edge Function so the AI provider key never ships in the app:
1. Install and authenticate the [Supabase CLI](https://supabase.com/docs/guides/cli).
2. Set the function secret with `supabase secrets set OPENAI_API_KEY=...` (optionally also set `OPENAI_MODEL`).
3. Deploy with `supabase functions deploy plan-week`.
4. The function requires a signed-in account, validates the generated 21 meals, and allows up to five plan generations per account in a rolling seven-day period. The planner reviews the result before saving it.

Meal preferences, allergies, and the optional calorie target are sent to the configured AI provider through the function. The output is approximate general meal-planning information, not medical advice; users should verify ingredients and allergen labels. Food diary entries and attached photos remain on-device.

## Open in VS Code
1. Extract the ZIP.
2. In VS Code choose **File → Open Folder** and select `PulseHealth-VSCode`.
3. Install a Swift language extension if desired. VS Code is the editor, not Apple's iOS build system.
4. Open `PulseHealth.xcodeproj` in Xcode to run on an iPhone or Apple Watch.

## Build and run
1. Open `PulseHealth.xcodeproj` in Xcode.
2. Set `APP_BUNDLE_IDENTIFIER` to your app's identifier. Configure `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and `OURA_CLIENT_ID` in the **PulseHealth** target's Build Settings.
3. Sign in to your Apple Developer account in Xcode, then select the same team under **Signing & Capabilities** for both the **PulseHealth** and **PulseHealth Watch App** targets. Enable **Automatically manage signing**.
4. Select your connected iPhone and press **Run**.
5. To run the Watch app directly, choose the **PulseHealth Watch App** scheme and select a paired, unlocked Apple Watch or Watch Simulator. If Xcode cannot create profiles, confirm the bundle identifier is unique to your team and that the team supports HealthKit.

## Notes
- Food entries are stored locally on the device.
- Food energy and macronutrients are shared with Apple Health by default after access is approved; this can be turned off per entry. Local diary totals work independently of Apple Health. Existing diary entries are not automatically backfilled, and deleting a local diary entry does not delete its Apple Health samples.
- The Health dashboard displays recorded activity, recent workouts, nutrition, body measurements, vital signs, and the latest sleep session when those records exist and access is available. Daily totals show today's value or the latest recorded day in the past 30 days, with the date shown; missing records are not treated as zero.
- The Watch app reads HealthKit directly on Apple Watch and requests its own access. It shows data available to the Watch's Health store; it does not mirror every iPhone-only Health record.
- If Watch Health data access was denied, re-enable it in the paired iPhone's Health app: tap the profile picture, open **Apps & Services → Pulse Health**, and enable the desired data types. Return to the Watch app and tap **Refresh**; HealthKit does not show the same read-access prompt again after denial.
- Nutrition values in the preset list are approximate examples, not medical-grade data.
- Photo attachment stores the selected image locally. It does not estimate calories from a photo.
- This is a clean starter project, not a migration of the earlier project because its source files were not available in the conversation or Library.
