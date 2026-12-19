# UI/UX & Localization Specification

**Target Platforms:** Flutter Android (Customer, Provider, Merchant) + Next.js Web (Admin/Ops)  
**Design Goal:** Effortless for first-time smartphone users on low-cost Android phones (2 GB RAM, small screens, weak 2G/3G/4G) while fast and modern for Imphal urban youth.

---

## 1. Visual Design System & Accessibility

| Token | Baseline Spec | Rationale |
|---|---|---|
| **Palette** | High-contrast neutral surface (`#FFFFFF` / `#F6F8FA`), Deep Slate text (`#0F172A`), Primary Teal (`#0F766E`), Amber warning (`#B45309`), Crimson SOS (`#B91C1C`) | Neutral, trustworthy, non-partisan color identity suitable for valley & hill districts |
| **Touch Targets** | Minimum **48×48 dp**; primary CTAs **56 dp height** full-width | Thumb-friendly on small screens & moving vehicles |
| **Iconography** | Large outlined/filled vector pictograms **always paired with short text labels** | Low-literacy comprehension; tiny APK footprint |
| **Typography** | **English:** `Inter` / `Roboto` • **Meitei Mayek:** bundled `NotoSansMeeteiMayek` • **Bengali script (optional):** bundled `NotoSansBengali` | Eliminates `□` tofu boxes on Android 8–10 devices |
| **Font Scaling** | Support Android system font scale up to **1.3×** without clipping vowel/diacritic marks | Meitei Mayek Cheitap Iyek & Bengali conjuncts need generous line height (`1.45×–1.55×`) |
| **Contrast** | WCAG AA (≥ 4.5:1 body, ≥ 3:1 large text/icons) | Outdoor sunlight readability for drivers |
| **Low-Data Discipline** | Zero auto-playing videos, compressed WebP images (Food phase only), skeleton loaders, vector icons | Works cleanly over weak/2G links |

---

## 2. Localization, Script Strategy & Audio Hints

### 2.1 Language Switcher
- Shown on **first launch** (before login — icon cards with native script label + audio preview) and accessible in 1 tap from the **Home header**.
- Supported locale codes:
  - `en` — English
  - `mni-Mtei` — ꯃꯩꯇꯩꯂꯣꯟ (Meitei Mayek — primary Manipuri script)
  - `mni-Beng` — মৈতৈলোন্ (Bengali script toggle — recommended if discovery confirms older-user demand)
  - *Extensible Phase 2+:* `tcz` (Thadou), `nmf` (Tangkhul), `hi` (Hindi)
- **Strict rule:** Never concatenate translated fragments. Use full ARB ICU messages (`intl` / Flutter `gen_l10n`), human-reviewed by a native Manipuri speaker for **fares, cancellations, consent, safety, and SOS**.

### 2.2 Pre-Recorded Voice Prompts (Low-Literacy Assist)
Small speaker icon (`🔊`) on critical screens plays compact compressed Opus/MP3 clips (< 30 KB each, bundled locally so they work **offline!**):
- `hint_select_service` (*"Choose Ride, Food, or Delivery"*)
- `hint_pickup_drop` (*"Tap where you are and where you want to go"*)
- `hint_confirm_fare` (*"Check the fare before tapping Book"*)
- `hint_share_otp` (*"Tell this 4-digit number to your driver when entering"*)
- `hint_sos_warning` (*"Press only in an emergency to alert our safety team"*)

---

## 3. Navigation & Screen Inventory

### 3.1 Customer App (Flutter Android)

```text
Splash/Bootstrap → Language Picker (first run) → Phone + OTP Login → DPDP Notice & Consent
  └── Home (3 Big Service Cards: Ride | Food* | Delivery*, Helpline Icon, Language Switch, Zone Banner)
       ├── Ride Flow: Pickup/Drop Picker (GPS | Landmark Search | Map Pin)
       │    → Vehicle & Fare Estimate (Cash/UPI toggle) → Searching / Retry / Call Support
       │    → Driver Assigned (Photo, Plate, OTP, Call, Share Trip, SOS*)
       │    → In-Trip (Live/Last-known Map, SOS*) → Trip Summary & Payment → Rating
       ├── Orders History (Unified Ride / Food* / Parcel*) + Digital Receipt
       ├── Saved Places (Home, Work, Custom Landmarks)
       └── Help & Account (Call Helpline, Tickets, Language, DPDP Privacy/Delete Account)
```
*(Items marked `*` are hidden or disabled when their backend feature flag is OFF.)*

**Screen List (18 Core Screens in v1):**
1. Splash & Remote Config Bootstrap (handles Force Update / Maintenance)
2. Language & Script Picker (with audio preview)
3. Phone Number Input + Adult Age Declaration
4. OTP Verification (auto-read SMS Retriever API + countdown + Call Support help)
5. DPDP Privacy Notice & Granular Consent Sheet
6. Home Screen (Ride active; Food/Parcel gated; Active Ride Resume Card; Zone Pause Banner if paused)
7. Pickup & Destination Picker (tabbed: Landmark Search | Map Pin | Saved Places; pickup note box)
8. Route & Fare Quote Screen (large vehicle cards, transparent fare breakdown sheet, Cash/UPI pill)
9. Finding Driver Screen (animated timer, cancel option, instant "Call Support" fallback after 45 s)
10. Active Ride — Driver Arriving (Driver photo, name, vehicle plate, large **4-digit OTP box**, Call Driver, Cancel w/ reason list)
11. Active Ride — In Transit (Map with `Updated HH:MM` badge, Share Trip, SOS* button)
12. No Provider Available Screen (Clear message + **Retry** + **Call Support**)
13. Trip Completed & Payment Screen (Itemized fare, UPI checkout button or "Pay Cash ₹X to Driver")
14. Mutual Rating Screen (1–5 stars + icon chips)
15. Orders History & Receipt Detail (Download/share receipt text)
16. Saved Locations Manager
17. Support & Grievance Screen (One-tap Call Helpline + simple ticket form)
18. Account & DPDP Privacy Center (Consents toggle, Export Data, Delete Account)

### 3.2 Provider App (Flutter Android)

**Design priority:** One-handed gloved/sunlight operation, unmistakable online/offline status, ultra-clear earnings.

**Screen List (14 Core Screens in v1):**
1. Login & Language Picker (same core flow)
2. Onboarding Checklist (Self-serve **or** "Visit Field Camp / Call for Help" banner)
3. Document Capture & Upload (Camera guide overlay for DL, RC, Permit, Insurance, Police Clearance; status badges: Pending/Approved/Rejected w/ reason)
4. Home Duty Dashboard (**Huge ONLINE / OFFLINE switch**, GPS health pill, Today's Earnings, Cash Owed gauge vs limit)
5. **Incoming Job Offer Overlay** (Full-screen bright card with sound: Pickup landmark, Drop landmark, Distance/ETA, **Expected Net Earnings**, Cash/UPI tag, countdown ring, huge **ACCEPT** / **DECLINE**)
6. En Route to Pickup (Navigation deep-link to Google/OSM Maps, Customer first name, Masked Call, `I Have Arrived` slider)
7. Arrived — Enter Customer **4-Digit OTP** (large numeric keypad, waiting timer display)
8. Trip Active (Drop landmark, navigation button, SOS* button, `End Trip` slider)
9. Collect Cash Confirmation (`Confirm ₹X received` — two-step confirmation to prevent mistakes)
10. Trip Complete Summary (Net earned + commission/tax line transparently shown)
11. Earnings & Ledger Wallet Screen (Daily/Weekly history, Cash Owed to Platform, **"Pay Commission via UPI"** button, Payout status)
12. Vehicle & Service Permissions Screen (Doc expiry countdown banners)
13. Provider Academy (Short offline-cached image/audio safety & etiquette guides)
14. Support & SOS Escalation Sheet

### 3.3 Merchant App (Flutter Android — Phase 6)
1. Login & Outlet Selector
2. Live Orders Board (New | Preparing | Ready) — loud chime for incoming orders
3. Incoming Order Detail (Items, modifiers, huge **Accept + Prep Time picker [15/25/35 min]** / **Reject w/ reason**)
4. Menu & Stock Toggle (One-tap In-Stock / Sold-Out switch per item; simple edit)
5. Store Open/Closed & Hours Toggle
6. Sales & Settlement Statements (FSSAI expiry badge)

### 3.4 Admin / Operations Web (Next.js / React)
1. MFA Login & Role-Aware Dashboard Shell
2. **Live Dispatch & Control-Room Board** (Active rides, ageing unassigned jobs > 2 min, online providers on PostGIS map, manual assign modal)
3. **Phone-Assisted Booking Form** (Fast keyboard workflow: Customer Phone → Landmark Autocomplete → Vehicle → Confirm & Send SMS)
4. **Zone Pause & Shutdown Console** (One-click `PAUSE ZONE` with bilingual banner editor + active-trip warning)
5. Provider & Vehicle Verification Queue (Side-by-side doc viewer, approve/reject w/ mandatory reason, expiry dashboard)
6. Merchant Onboarding & FSSAI Gate Console (Phase 6)
7. Landmark Directory Manager (Add/edit pin on map, alternate spellings, pickup tips)
8. Finance & Ledger Console (Read-only journal viewer, balanced adjustment modal, refunds, daily reconciliation mismatch table, settlement batching)
9. Support Tickets & Grievance SLA Queue (3-day countdown indicator)
10. **Safety & SOS Incident Room** (Audio alert on new SOS, live/last-known map trace, evidence locker download — `SAFETY_OFFICER` only)
11. Feature Flags, Fare Rules & Audit Logs Viewer (`SUPER_ADMIN`)

---

## 4. Mandatory Connection & Error UX States

| State | Visual Indicator (Customer & Provider) | Allowed Actions |
|---|---|---|
| **Live** | Subtle green dot (`Live`) | All normal actions |
| **Weak / Retrying** | Amber top strip: *"Weak network — retrying… (Updated 12:14)"* | View cached trip, call helpline, retry button |
| **Offline** | Persistent banner: *"Offline — showing saved info (12:14)"* | Read OTP/plate/phone, dial driver or helpline directly; **booking/payment buttons disabled** so nothing fakes success |
| **Zone Paused (Shutdown)** | Full-width bilingual banner explaining temporary pause | View past orders, call helpline, emergency 112 dial |
| **SOS Hidden** | When `sos_enabled=false`, do **not** show a dead button | Show normal Support / 112 emergency phone link in Help |

---

## 5. Pre-Launch UX Usability Check (Mandatory Before Beta)
Test interactive Figma prototype with **≥ 10 real Imphal users** (at least 5 non-tech-savvy / older users) using:
- Task 1: Switch language to Meitei Mayek and find a landmark pickup.
- Task 2: Identify the upfront fare, Cash vs UPI toggle, and Ride OTP.
- Task 3: Cancel a ride and locate the Helpline call button.
- Pass threshold: **≥ 80% complete tasks unassisted** within 2 minutes; fix confusing copy/icons before Sprint 4 UI freeze.
