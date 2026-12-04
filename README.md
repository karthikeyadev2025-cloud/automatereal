# Real Automation

Smart home products + consultant network platform.

| Folder | What it is | Stack |
| --- | --- | --- |
| `landing/` | Public website (realautomation.in) | Static HTML/CSS/JS |
| `admin/` | Super admin panel | React + Vite + TypeScript |
| `app/` | Consultant app for Android and iOS | Flutter |
| `supabase/` | Database, compensation engine, cron jobs, edge functions | Postgres + Supabase |
| `brand/` | Logo, app icons, notification icon, store graphics | SVG + PNG |

All three front ends talk to one Supabase project. Every money and BV decision (placement, BV posting, weekly matching, carry forward, payouts, EMI claims, rewards) runs inside Postgres functions, so the apps can never miscalculate or be tampered with.

---

## How the business plan works

**Joining.** A consultant registers with a sponsor's consultant ID. They are placed in the sponsor's binary tree on Team A or Team B (their choice, the sponsor's preference, or the weaker team). If that spot is taken they spill down the outer edge of that team. New accounts are `pending` until KYC is approved.

**Plans.** The first sale must be a **B2B Plan** sale and gets the **first purchase benefit** (15% default). After that first B2B sale is confirmed, B2C sales unlock.

**Orders.** A consultant creates an order in the app (POS). It stays `pending` until the company confirms payment in the admin panel. Confirming posts:
- Personal BV to the seller.
- B2B: the order BV to every upline in the binary tree, on the team (A or B) the seller sits in.
- B2C: B2C level income up the sponsor line (5/3/2/1/1% default).
- Direct product sale earning to the seller (10% B2B / 12% B2C of taxable value).

**Qualification wallet.** Earnings of a consultant who has not done a first B2B sale are `reserved`. They move to confirmed automatically when the first B2B sale is confirmed.

**Weekly closing** (Monday 00:30 IST, automatic). For every consultant: Team A (week + carry) vs Team B (week + carry). Matched = the smaller side. Income = matched × 10%, capped at Rs 50,000/week. The unmatched remainder carries forward. Matched BV adds to lifetime matched BV.

**Rewards.** Achievements qualify on lifetime matched BV. Admin approves → cash reward credited.

**EMI benefits.** Unlock when the **Car Down Payment** achievement (30,00,000 BV) is approved. On the 2nd of every month a claim is created from last month's matched BV (2,25,000 BV → Rs 15,000, 4,50,000 → Rs 30,000, 6,50,000 → Rs 45,000), max 60 claims. Admin approves → credited.

**Payouts.** Admin creates a batch → every KYC-verified consultant with a confirmed balance ≥ Rs 500 is included, TDS (2%) and charges deducted → approve → download bank file → mark each transfer paid with the UTR.

**Returns.** Returning a confirmed order backs the BV out in the current week and reverses unpaid earnings; already-paid earnings are recovered through a negative adjustment.

Every percentage, cap, slab and reward is editable in **Admin → Settings / Rewards**. The starting values are placeholders, set your real plan before launch. Products in `seed.sql` use placeholder prices and BV.

---

## 1. Supabase

1. Create a project at supabase.com (region: Mumbai).
2. Database → Extensions → enable **pg_cron**.
3. Run the SQL files in order in the SQL editor (or `supabase db push`):
   - `supabase/migrations/20261203000001_schema.sql`
   - `supabase/migrations/20261203000002_engine.sql`
   - `supabase/migrations/20261203000003_settings_and_cron.sql`
   - `supabase/seed.sql`
4. Authentication → Providers → Email: keep enabled. Turn **Confirm email** off if you want consultants to sign in right after registering.
5. Authentication → URL configuration: set Site URL to your admin URL.
6. Deploy the edge functions:
   ```bash
   supabase link --project-ref YOUR_REF
   supabase functions deploy admin-create-user
   supabase functions deploy send-push --no-verify-jwt
   supabase secrets set FCM_SERVICE_ACCOUNT="$(cat firebase-service-account.json | tr -d '\n')"
   supabase secrets set WEBHOOK_SECRET="$(openssl rand -hex 24)"
   ```
7. Database → Webhooks → Create: table `notifications`, event **Insert**, type **Supabase Edge Function** → `send-push`, add HTTP header `x-webhook-secret` = the same WEBHOOK_SECRET.

### First super admin
Create a user in Authentication → Users (email + password), copy its UUID, then run:
```sql
insert into admins (user_id, full_name, email, role)
values ('PASTE-UUID', 'Karthikeya V', 'you@realautomation.in', 'super_admin');
```
Then sign in to the admin panel → Consultants → **Add consultant** → type **Company root**. Every other consultant joins under this root.

---

## 2. Admin panel (`admin/`)

```bash
cd admin
cp .env.example .env      # fill VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY
npm install
npm run dev               # local
npm run build             # production build in dist/
```
Deploy `admin/` to Vercel (framework: Vite, env vars as above). `vercel.json` already handles page refreshes. Suggested domain: `admin.realautomation.in`.

Pages: Dashboard · Consultants (search, filters, KYC review with documents, activate/suspend, manual adjustment) · Genealogy (binary tree, 6 levels at a time) · Orders (confirm payment, cancel, return, create for a consultant, CSV) · Products / categories / app banners · Leads · Weekly Closing (run + per-consultant detail + CSV) · Payouts (batches, bank CSV, UTR) · EMI Claims · Rewards (approve/deliver, edit achievements and EMI slabs) · Notifications (push to one or all) · Settings (compensation plan) · Staff (roles) · Audit Log.

---

## 3. Landing page (`landing/`)

1. Fill `landing/config.js` with the Supabase URL + anon key (products then load live and the dealership form saves to **Admin → Leads**) and the store links once the apps are live.
2. Upload the whole folder to your hosting (Vercel, Netlify, cPanel). It is plain HTML, no build step.
3. `landing/privacy.html` is the privacy policy URL both stores require.

All text and photos come from your current site, rebranded to Real Automation. The old carousel photo with DVE signage was left out. Brochure: `landing/assets/Real-Automation-Brochure.pdf`.

---

## 4. Consultant app (`app/`)

Package / bundle id: `in.realautomation.consultant`

```bash
cd app
cp env.example.json env.json     # fill SUPABASE_URL, SUPABASE_ANON_KEY, SITE_ASSETS_URL
flutter pub get
flutter run --dart-define-from-file=env.json
```

### Firebase (push notifications)
1. Create a Firebase project, add an Android app (`in.realautomation.consultant`) and an iOS app (same id).
2. Put `google-services.json` in `app/android/app/` and `GoogleService-Info.plist` in `app/ios/Runner/` (add it to the Runner target in Xcode).
3. iOS: upload your APNs key in Firebase → Project settings → Cloud Messaging.
4. Project settings → Service accounts → Generate private key → that JSON is `FCM_SERVICE_ACCOUNT` above.

### Play Store
```bash
keytool -genkey -v -keystore ~/realautomation-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias realautomation
cp android/key.properties.example android/key.properties   # fill in paths and passwords
flutter build appbundle --release --dart-define-from-file=env.json
```
Upload `build/app/outputs/bundle/release/app-release.aab`. Store assets are in `brand/store/` (512 icon, 1024×500 feature graphic).

### App Store
```bash
flutter build ipa --release --dart-define-from-file=env.json
```
Open `ios/Runner.xcworkspace` in Xcode once to pick your team. Push entitlement is already set. Upload with Transporter. App icon: `brand/store/ios-app-store-1024.png`.

Store review notes: the app has in-app account deletion (Profile → Delete account) and a privacy policy link, both required. Give reviewers a demo consultant login in the review notes.

---

## Brand

- `brand/svg/` master files: horizontal logo (light/dark), stacked logo, mark, app icon, adaptive icon layers, notification icon, feature graphic.
- `brand/png/`, `brand/web/`, `brand/store/` ready-to-use exports.
- `brand/android-notification/` the white status-bar icon at all densities (already copied into the app).

Colours: Navy `#0E2A47`, Deep navy `#071526`, Teal `#12A8B8`, Bright teal `#2EE6C9`. Type: Poppins (headings), Inter (body).

---

## Before launch checklist

- [ ] Set real product prices and BV, plan percentages, caps, reward and EMI values.
- [ ] Get the plan reviewed by your CA / legal adviser for the Consumer Protection (Direct Selling) Rules, 2021 (no joining fee income, buy-back/return policy, KYC, grievance officer), and confirm the TDS rate on commissions.
- [ ] Domain: replace `realautomation.in` / `info@realautomation.in` if you use a different domain (landing, `app/lib/config.dart`, settings `support_contact`).
- [ ] Legal entity name on the site and invoices must match your registration.
