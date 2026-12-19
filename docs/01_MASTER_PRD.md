# Master Product Requirements Document (PRD)

**Product:** Manipur Super-App (Working Name)  
**Version:** 1.0 (Planning Baseline)  
**Date:** 19 December 2026  
**Launch Scope:** Phase 1 Ride-Hailing in 1 validated Imphal zone (Food & Parcel architected, feature-flagged OFF until gated launch)

---

## 1. Product Vision & Principles

Connect Manipur residents with verified local drivers, delivery partners, restaurants, and shops through **one reliable, simple, low-bandwidth platform** backed by real local human operations.

| Principle | Product Requirement |
|---|---|
| **Simple first** | First-time smartphone users can complete a core booking in ≤4 taps with minimal typing. |
| **Local first** | Landmark-based locations, Meitei/Manipuri + English (extensible to Bengali script & hill languages), local vehicle types, UPI + cash. |
| **Trust first** | Verified providers with photo/ID/plate shown pre-pickup, transparent upfront fare breakdown, reliable refunds, staffed grievance desk. |
| **Low bandwidth & shutdown-resilient** | Compact payloads, persistent booking state, clear "last updated" timestamps, SMS alerts, broadband-backed phone-assisted booking. |
| **Cash friendly** | Never block cash customers or cash-preferring drivers; digital adoption encouraged via UX, not forced exclusion. |
| **Human support** | Real Manipuri/English helpline and manual dispatch escalation — never chatbot-only support. |
| **Expandable** | Service zones, vehicle classes, languages, and Food/Parcel domains activate via config & feature flags — zero rewrites. |

---

## 2. User Roles & Personas

1. **Customer (`CUSTOMER`):**
   - *Urban Youth (Imphal colleges/offices):* Bilingual, smartphone-native, wants speed, transparent fares, UPI.
   - *Rural / First-Time Smartphone User:* Prefers icons, large buttons, landmark selection, voice prompts, cash, or phone-assisted booking.
   - *Visitors / Out-of-State Travellers:* Needs English UI, airport/landmark pickup, upfront fare, safety tracking.
2. **Provider (`PROVIDER`):**
   - Auto-rickshaw, e-rickshaw, cab/taxi drivers (and bike/delivery riders when permitted).
   - May hold **multiple service permissions** (`ride_auto`, `ride_cab`, `ride_bike`, `food_delivery`, `parcel_delivery`) only after role-specific doc & training approval.
3. **Merchant (`MERCHANT_OWNER` / `MERCHANT_STAFF`) — Phase 6:**
   - Local restaurants, eateries, and neighbourhood shops; needs simple order accept/reject, prep-time control, item availability toggle, settlement visibility.
4. **Operations & Internal Staff (RBAC):**
   - `OPS_AGENT`: Live booking monitoring, phone-assisted booking creation, manual dispatch/reassignment.
   - `ONBOARDING_AGENT`: Field verification of provider/merchant documents, assisted menu upload, training log.
   - `SUPPORT_AGENT`: Grievance/complaint tickets, call masking mediation, non-ledger dispute handling.
   - `SAFETY_OFFICER`: SOS alerts, incident evidence vault, law-enforcement escalation.
   - `FINANCE_ADMIN`: Cash/digital reconciliation, refund approvals, ledger adjustment entries, payouts/settlements.
   - `SUPER_ADMIN`: Service zones, fare/commission rules, feature flags, RBAC role assignments, emergency zone pause.

> **Hard RBAC rule:** Support staff **cannot** alter financial ledger entries. Finance cannot alter safety incident evidence. Every privileged mutation writes an immutable `audit_logs` record.

---

## 3. Platform Structure (4 Interfaces, 1 Shared Backend)

| Interface | Form Factor | Phase 1 (Ride Pilot) | Phase 6 (Food + Parcel) |
|---|---|---|---|
| **Customer App** | Flutter Android (iOS post-validation) | Active: Ride (`Food` & `Delivery` cards shown only if enabled in user's zone — otherwise hidden or "Coming soon" non-interactive if configured) | Food & Parcel enabled per zone |
| **Provider App** | Flutter Android | Active: Ride jobs, cash/UPI tracking, earnings, SOS, assisted onboarding | Multi-service offers by permission |
| **Merchant App** | Flutter Android (+ simple web tablet view) | Built in codebase / not publicly launched | Active: outlet status, menu, orders, settlements |
| **Admin / Ops Web** | Next.js / React (MFA mandatory) | Active: full ops, phone booking, manual dispatch, verification, finance ledger, safety, zone pause | Merchant approvals, menu curation, food/parcel dispatch |

---

## 4. Service Workflows & Business Rules

### 4.1 Ride-Hailing (Phase 1 — Active)

**Lifecycle:**
`QUOTE_CREATED` → `REQUESTED` → `OFFERING` → `ASSIGNED` → `DRIVER_ARRIVING` → `DRIVER_ARRIVED` → `TRIP_STARTED` → `TRIP_COMPLETED` → `PAYMENT_SETTLED` → `RATED`  
*(Terminal branches: `CANCELLED_BY_CUSTOMER`, `CANCELLED_BY_PROVIDER`, `CANCELLED_BY_OPS`, `NO_PROVIDER_AVAILABLE`, `EXPIRED_QUOTE`)*

**Functional Requirements:**
- **FR-R-01 Location Picker (3 methods):** GPS auto-locate, local Landmark/Locality search (with alternate spellings & fuzzy matching), and draggable Map Pin with optional pickup instruction note (e.g., *"Opposite north gate blue shutter"*).
- **FR-R-02 Upfront Fare Quote:** Shows eligible vehicle categories in the zone, ETA range, base + distance + waiting + disclosed taxes/charges, valid for a configurable TTL (default **5 minutes**). Dynamic multiplier strictly clamped to **[0.5×, 2.0×]** per MVAG 2025.
- **FR-R-03 Idempotent Booking:** Client submits `Idempotency-Key`; duplicate taps/retries return the existing booking without double-dispatch or double-charge.
- **FR-R-04 Transparent Dispatch:** Filters approved, online, zone-eligible providers with valid unexpired documents & below cash-debt ceiling. Ranks by road-network pickup ETA (fallback to Haversine + terrain factor if routing API degrades). Sends expiring offer (default **20–30 s**) to limited candidate batch; atomic lock on first accept; retries next batch up to configurable rounds.
- **FR-R-05 No-Provider Path:** Clear message in selected language with **one-tap "Call Support for Help"** button and **Retry**.
- **FR-R-06 Pre-Pickup Identity & OTP:** Customer sees driver photo, name, masked phone call, vehicle plate/model/color, rating, and **4-digit Ride Start OTP**. Driver enters OTP to transition `DRIVER_ARRIVED` → `TRIP_STARTED`.
- **FR-R-07 Cancellation Rules:** Enumerated valid cancellation reasons (e.g., *Driver not moving*, *Wrong pickup*, *Safety concern*, *Emergency*). Unjustified cancellations apply rule-engine penalty capped at **10% / max ₹100** (pilot default: ₹0 during initial trust-building or configurable).
- **FR-R-08 Phone-Assisted Booking:** `OPS_AGENT` creates a ride via Admin Web using customer phone number + landmark + vehicle type; creates the **exact same** `ride_bookings` record (`source = 'PHONE_OPS'`), sends SMS confirmation with driver details & OTP.
- **FR-R-09 Payment & Receipt:** Customer pays **Cash** or **UPI/Digital** (server-verified webhook only). Itemized digital receipt shows base, distance, waiting, GST (Section 9(5) / fee breakdown), discount, total.
- **FR-R-10 Ratings & Feedback:** Mutual 1–5 star rating with simple icon tags (no mandatory typing).

### 4.2 Food Delivery (Phase 6 — Architected, Feature-Flagged OFF)

**Lifecycle:**
`CART` → `PLACED` → `AWAITING_MERCHANT` → `MERCHANT_ACCEPTED` → `PREPARING` → `READY_FOR_PICKUP` → `RIDER_ASSIGNED` → `PICKED_UP` → `DELIVERED` → `SETTLED`  
*(Failure branches: `MERCHANT_REJECTED`, `TIMEOUT_REJECTED`, `CANCELLED`, `FAILED_DELIVERY`, `REFUND_PENDING`, `REFUNDED`)*

**Key Requirements:**
- **FR-F-01 FSSAI Gate:** Outlet **cannot** be set `LIVE` without a verified, non-expired FSSAI number; number is displayed on the outlet screen & invoice (mandatory per FSSAI E-Commerce Regs).
- **FR-F-02 Prep-Time-Aware Dispatch:** Do **not** dispatch a rider immediately on order placement; dispatch triggers based on `merchant.prep_time_minutes - estimated_rider_eta` to minimize rider wait time.
- **FR-F-03 Transparent Checkout:** Item subtotal, packaging charge (if any), delivery fee, platform fee, GST (Section 9(5) 5% no ITC), discount, total.
- **FR-F-04 Merchant Rejection / Stockout:** Full auto-void or refund ledger reversal initiated immediately; customer notified with push + SMS.
- **FR-F-05 Delivery Modes:** `DELIVERY` and `SELF_PICKUP`.

### 4.3 Parcel / Local Courier (Phase 6 — Architected, Feature-Flagged OFF)

**Lifecycle:**
`QUOTE_CREATED` → `REQUESTED` → `ASSIGNED` → `PICKUP_ARRIVED` → `PICKUP_VERIFIED` → `IN_TRANSIT` → `DELIVERED` *(via OTP)*  
*(Failure branches: `CANCELLED`, `RECIPIENT_UNAVAILABLE`, `RETURN_IN_TRANSIT`, `RETURNED_TO_SENDER`, `LOST_DAMAGED_DISPUTE`)*

**Key Requirements:**
- **FR-P-01 Sender Declaration:** Mandatory parcel category/size/weight tier selection + acceptance of **Prohibited Goods List** (flammables, illegal items, cash/high-value unsecured items, weapons, etc.).
- **FR-P-02 Dual Verification:** Pickup confirmation + **Recipient 4-digit OTP** proof-of-delivery (optional purpose-limited, auto-expiring photo proof only for disputes/no-contact handover).
- **FR-P-03 Failed Handover & Return:** Structured failure reasons (*Recipient unreachable*, *Refused*, *Wrong address*), call attempt log, automated return-trip fare rule.

---

## 5. Cross-Cutting Product Requirements

### 5.1 Localization, Scripts & Accessibility
- **FR-L-01:** Runtime language switcher on Onboarding & Home header: **English (`en`)** and **Meitei/Manipuri (`mni-Mtei` — Meitei Mayek)**. Resource layer supports **`mni-Beng` (Bengali script)** and Phase 2 hill languages (`tcz` Thadou, `nmf` Tangkhul, etc.) without code changes.
- **FR-L-02:** All legal notices, consent prompts, fare breakdowns, cancellation rules, and SOS flows **must** be human-reviewed in Manipuri before public launch.
- **FR-L-03:** Minimum **48×48 dp** touch targets, large high-contrast icons paired with short labels, pre-recorded Manipuri voice cues (`audio_hint_id`) for critical screens (*Select pickup*, *Confirm ride*, *Driver arrived*, *SOS*).

### 5.2 Weak-Network, Offline & Internet-Shutdown Resilience
- **FR-N-01:** Persist active booking, assigned driver profile, plate number, OTP, and last-known coordinates locally on device.
- **FR-N-02:** Never display "Booking Confirmed" or "Payment Successful" without server acknowledgement (HTTP 2xx / verified webhook).
- **FR-N-03:** UI shows explicit connection banner (`Live` / `Weak connection — retrying` / `Offline — showing last update HH:MM`).
- **FR-N-04:** **Emergency Shutdown / Curfew Mode:** Admin can flip a `service_zone.status = PAUSED` with bilingual customer banner (*"Service temporarily paused in this zone due to local conditions. Call helpline for urgent queries."*). Existing active trips continue safely to completion/escalation.
- **FR-N-05:** Essential booking confirmations, driver assignment, OTP, and zone-pause notices trigger **SMS fallback** when push/WebSocket fails (when SMS is unrestricted).

### 5.3 Safety, Trust & SOS
- **FR-S-01:** **Feature flag `sos_enabled` stays `false`** until control-room staffing & test drills pass Release Gate.
- **FR-S-02:** Active SOS creates a high-priority `incidents` record, streams GPS pings (if online), alerts `SAFETY_OFFICER` dashboard with audio alarm, shares live/last-known link with up to 2 trusted contacts (SMS/link), and shows a prominent **"Call 112 (Emergency)"** button.
- **FR-S-03:** Number masking via virtual/masked calling bridge where available; clear disclaimer if falling back to direct phone dial in low-network edge cases.
- **FR-S-04:** Access-controlled evidence trail (immutable snapshots of trip trace, timestamps, messages, call metadata).

### 5.4 Payments, Cash Control & DPDP Compliance
- **FR-F-01 Cash Tracking:** Provider confirms exact cash collected at trip end; backend writes `CASH_COLLECTED` and updates `provider_payable_to_platform` balance (ledger entries). Configurable threshold (e.g., ₹500–₹1,000 owed) triggers reminder, then auto-pauses new cash-only offers until settled via UPI.
- **FR-F-02 Digital Payments:** Server creates payment order with Payment Aggregator; **only signed server webhooks + reconciliation jobs** mark `PAID`. Mobile success callbacks merely trigger a status poll.
- **FR-DPDP-01 Consent & Rights (13 May 2027 deadline):** Standalone multilingual privacy notice on signup; granular recorded consents (`consent_records`: core service, location, marketing, optional analytics); in-app **Download My Data**, **Correct Profile**, **Withdraw Consent / Request Account Deletion** (retaining only legally mandated financial/tax/safety records anonymized/isolated per retention policy).
- **FR-DPDP-02 Age Gate:** Self-declaration + age-check step preventing unauthorized minors' data processing.

---

## 6. Non-Functional Requirements (NFRs)

| Category | Target (Pilot Baseline) |
|---|---|
| **Android Device Support** | Android 8.0+ (API 26+), 2 GB RAM, 32-bit/64-bit ARM, APK size target < 35 MB (split per ABI) |
| **Low-Bandwidth Payloads** | Typical API response < 5 KB gzipped; no unnecessary images on Ride booking flow; adaptive GPS ping (5–10 s active trip, 30–60 s idle online, 0 offline) |
| **Availability** | ≥ 99.5% API uptime during active operating hours (pilot) |
| **Crash-Free Sessions** | ≥ 99.5% (Customer & Provider apps) |
| **Dispatch Latency** | Quote response < 1.5 s (p95); booking creation < 800 ms (p95); offer fan-out < 3 s |
| **Concurrency (Pilot)** | Sustain 100 concurrent active trips / 500 online providers without lock contention |
| **Security & Audit** | TLS 1.3 in transit, AES-256 at rest, MFA on all Admin accounts, 180-day CERT-In logs retained in India |
| **Accessibility** | WCAG AA contrast, scalable font support (tested up to 1.3× without clipping Meitei Mayek glyphs) |

---

## 7. Acceptance Criteria Summary (Pilot Exit Gate)

- **Fulfilment:** ≥ 85% of confirmed ride requests completed.
- **Repeat Usage:** ≥ 25% of first-time riders complete a 2nd ride within 30 days (Blueprint) — also track 7-day repeat (Research Report target 30%).
- **Financial Accuracy:** 100% of rides, refunds, cash collections, and digital payouts reconciled to the paisa (`₹0` unexplained ledger variance).
- **Safety:** 0 unresolved critical incidents; SOS drill verified end-to-end with < 60 s control-room acknowledgement.
- **Localization:** Native Manipuri reviewer sign-off on 100% of customer/provider/consent/SOS strings.
- **Compliance:** Written confirmation / approved status on all Launch Gate = YES rows in [00_DECISIONS_AND_COMPLIANCE_REGISTER.md](./00_DECISIONS_AND_COMPLIANCE_REGISTER.md).

---

## 8. Out of Scope for v1 (Explicitly Deferred)
- iOS native release (Flutter codebase kept iOS-compatible; release post-pilot validation)
- Custom stored-value digital wallet / lending / BNPL
- Multi-ride carpooling / shared rides
- Full AI speech-to-text / conversational Manipuri chatbot
- Inter-district highway booking & hotel/grocery vertical
- Complex merchant inventory/ERP sync
