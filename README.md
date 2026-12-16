# Real Automation

Smart home products + consultant network platform.

Designed and developed by **Karthikeya Dev** (Karthikeya Vempati), Nikki Technologies, Guntur.

| Folder | What it is | Stack |
| --- | --- | --- |
| `landing/` | Public website (realautomation.in) | Static HTML/CSS/JS |
| `admin/` | Super admin panel | React + Vite + TypeScript |
| `app/` | Consultant app for Android and iOS | Flutter |
| `supabase/` | Database, compensation engine, cron jobs, edge functions | Postgres + Supabase |
| `brand/` | Logo, app icons, notification icon, store graphics | SVG + PNG |

All three front ends talk to one Supabase project. Every money and BV decision (placement, BV posting, weekly matching, carry forward, payouts, EMI claims, rewards) runs inside Postgres functions, so the apps can never miscalculate or be tampered with.

---

## How the business plan works (Hybrid Plan)

Every number below is a starting value in **Admin → Compensation plan**, **Ranks**, **Rewards** and **Products**. Nothing is hard-coded, and only a **super admin** can change prices, DP, BV ratios, plan percentages, ranks, rewards and EMI slabs (enforced in the database; other staff roles see them read-only). Every price change is written to the audit log.

**Per product:** MRP and GST, then DP = fixed DP, else the product's DP discount %, else the plan's 15%. B2B BV = fixed BV, else the product's BV % of DP after GST, else the plan's 50%. B2C BV = fixed BV, else the product's BV % of MRP after GST, else the plan's 5%.

**Joining.** A consultant registers with a sponsor's ID and is placed in the binary tree on Team A, Team B or the weaker team (spill-over down the outer edge). Accounts are `pending` until KYC is approved. The first purchase must be B2B; until then earnings wait in the qualification wallet.

**Orders.** Consultants create orders in the app; the company confirms payment in the admin panel, which posts BV and earnings.

### B2B: business purchase (binary)
- **Self discount 15%**: B2B price is DP = MRP − 15% (or a fixed DP per product).
- **BV = 50% of DP after GST** (or a fixed BV per product). BV goes to every upline in the binary tree on the buyer's side.
- **Referral 10% of BV** to the direct sponsor (every B2B purchase, or first only).
- **Weekly matching** (Monday 00:30 IST): smaller team (week BV + carry forward) × **8% with 2 direct sponsors, 10% with 4, 12% with 6+**. The leftover carries forward. Without 2 counted directs there is no matching and everything stays in carry forward. Directs count only after their own B2B purchase (setting). Optional: require a direct on both teams, weekly cap, carry limit.

### B2C: customer sale at MRP
- **B2C BV = 5% of MRP after GST** (or fixed per product). Example ₹1 lakh MRP → ~4,250 BV.
- Seller earns **retail margin 15%** of the sale after GST, **personal commission 20%** of BV and **demo expenses 3%** of BV, instantly.
- **Rank difference income**: TM 3%, Sr TM 6%, DM 9%, Sr DM 12%, AM 15%, RM 18%, Director 21%, Area Director 24% of B2C BV. Each person in the sponsor line earns their % minus the highest % already paid below them. TM needs 1,25,000 personal + team B2C BV in 3 months; set the targets for the other ranks in **Ranks**. Ranks are checked at every monthly closing (or with "Recalculate ranks now") and kept once achieved.
- **Performance bonus** (monthly): extra 2/4/6/8/10/12% on the month's personal B2C BV, slab picked from the last 2 months' cumulative BV (25k/50k/75k/1L/1.25L/1.5L).
- **Royalty pool**: 10% of the month's total company BV, shared equally by Director and above.
- **Experience centre pool**: 10% of the month's B2C BV, shared equally by consultants marked as Experience Centre.
- Monthly closing runs on the 2nd at 00:45 IST (**Admin → Monthly Closing** to run by hand).

### Fixed incentives (lifetime matched BV)
- 3 lakh → ₹40,000 worth kit. 30 lakh → ₹2 lakh car down payment. House Fund is added but switched off until you define it.
- After the car down payment is approved: monthly **EMI support** from the month's matched BV: 2.25L → ₹15,000, 4.5L → ₹30,000, 6.5L → ₹45,000, for up to 60 months (claims created on the 2nd, admin approves).

### Payouts
Admin creates a batch → every KYC-verified consultant with confirmed balance ≥ ₹500, TDS 2% deducted → approve → bank CSV → mark paid with UTR.

**Returns** back the BV out in the current week, reverse unpaid earnings and recover paid ones by a negative adjustment.

Products in `seed.sql` have placeholder MRPs. GST is per product (18% default); your hand-written example used about 5%, so set the right rate on each product.

---

## 1. Supabase

1. Create a project at supabase.com (region: Mumbai).
2. Database → Extensions → enable **pg_cron**.
3. Run the SQL files in order in the SQL editor (or `supabase db push`):
   - `supabase/migrations/20261203000001_schema.sql`
   - `supabase/migrations/20261203000002_engine.sql`
   - `supabase/migrations/20261203000003_settings_and_cron.sql`
   - `supabase/migrations/20261205000004_hybrid_plan.sql`
   - `supabase/migrations/20261206000005_super_admin_pricing.sql`
   - `supabase/migrations/20261206000006_api_grants.sql`
   - `supabase/seed.sql`
   - `supabase/migrations/20261214000007_price_list.sql`
   - `supabase/migrations/20261214000008_rb_points.sql`
   - `supabase/migrations/20261216000009_quotes_dispatch_dve.sql`
4. Authentication → Providers → Email: keep enabled. Consultants sign in with their **mobile number** and password; accounts are created by the `register` function, so no confirmation email is involved.
5. Authentication → URL configuration: set Site URL to your admin URL.
6. Deploy the edge functions:
   ```bash
   supabase link --project-ref YOUR_REF
   supabase functions deploy admin-create-user
   supabase functions deploy register --no-verify-jwt
   supabase functions deploy send-push --no-verify-jwt
   supabase functions deploy send-email --no-verify-jwt
   supabase secrets set FCM_SERVICE_ACCOUNT="$(cat firebase-service-account.json | tr -d '\n')"
   supabase secrets set WEBHOOK_SECRET="$(openssl rand -hex 24)"
   supabase secrets set RESEND_API_KEY=re_xxx MAIL_FROM="Real Automation <quotes@realautomation.in>" SITE_URL=https://realautomation.in
   ```
7. Database → Webhooks → Create: table `notifications`, event **Insert**, type **Supabase Edge Function** → `send-push`, add HTTP header `x-webhook-secret` = the same WEBHOOK_SECRET.
8. Database → Webhooks → Create: table `email_outbox`, event **Insert**, type **Supabase Edge Function** → `send-email`, same `x-webhook-secret` header.
9. Resend: add and verify the domain `realautomation.in` (DNS records from Resend), create an API key, set it as `RESEND_API_KEY`.

### DVE Automation panel
Super admin → Staff → **Add staff** with role *DVE Automation head*. That login opens the same admin URL but sees only
Dispatch & LR, the account with Real Automation and *My team*, where the head adds DVE staff. DVE logins never see
consultants, earnings, payouts or the network.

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

Pages: Dashboard · Consultants (search, filters, KYC review with documents, activate/suspend, rank, experience centre, manual adjustment) · Genealogy (binary tree, 6 levels at a time) · Orders (confirm payment, cancel, return, create for a consultant, CSV) · Products (MRP, DP, BV per plan) / categories / app banners · Leads · Compensation Plan (every % and slab) · Ranks · Weekly Matching · Monthly Closing · Payouts (batches, bank CSV, UTR) · EMI Claims · Rewards (kit, car, house fund, EMI slabs) · Notifications · Staff (roles) · Audit Log.

---

## 3. Landing page (`landing/`)

1. Fill `landing/config.js` with the Supabase URL + anon key (products then load live and the dealership form saves to **Admin → Leads**) and the store links once the apps are live.
2. Upload the whole folder to your hosting (Vercel, Netlify, cPanel). It is plain HTML, no build step.
3. `landing/privacy.html` is the privacy policy URL both stores require.

All text and photos come from your current site, rebranded to Real Automation. The old carousel photo with DVE signage was left out. Catalogue and price list: `landing/assets/Real-Automation-Catalogue.pdf`.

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
