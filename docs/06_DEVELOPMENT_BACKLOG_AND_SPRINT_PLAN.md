# Development Backlog & Sprint Plan

**Planning Horizon:** 24 weeks from Phase 0 kickoff to Controlled Public Pilot (Ride-Hailing in 1 Imphal Zone)  
**Cadence:** 2-week sprints with working demo at the end of every sprint  
**DPDP Full-Compliance Target:** **13 May 2027** (built into Sprint 1–9, not deferred!)

---

## 1. Master Phase Timeline

```mermaid
flowchart LR
  P0["Phase 0: Discovery & Legal (Wks 1-4)"] --> P1["Phase 1: Design & Specs (Wks 5-6)"]
  P1 --> P2["Phase 2: Eng Foundation (Wks 7-9)"]
  P2 --> P3["Phase 3: Core MVP Build (Wks 10-16)"]
  P3 --> P4["Phase 4: Closed Beta (Wks 17-19)"]
  P4 --> P5["Phase 5: Controlled Public Pilot (Wks 20-24)"]
  P5 --> P6["Phase 6: Food & Parcel Gates (Mo 6-9)"]
  P6 --> P7["Phase 7: District Expansion (Mo 9-18+)"]
```

---

## 2. Epic Map

| Epic ID | Epic Name | Domain(s) | Priority | Target Window |
|---|---|---|---|---|
| **EP-00** | Field Discovery, Concierge MVP, Regulatory & DLT/PA Onboarding | Ops, Legal | P0 (Blocker) | Wks 1–4 |
| **EP-01** | Monorepo, CI/CD, Infra, Observability & Migrations | Platform | P0 | Sprints 1–2 |
| **EP-02** | Identity, OTP Auth, RBAC, Admin MFA & DPDP Consent/Rights | Backend, Apps, Web | P0 | Sprint 1 |
| **EP-03** | Provider & Vehicle Onboarding, Private S3 KYC & Expiry Jobs | Backend, Provider, Web | P0 | Sprint 2 |
| **EP-04** | Manipur Landmark Directory, Service Zones & Zone Pause Control | Backend, Apps, Web | P0 | Sprint 3 |
| **EP-05** | Pricing Engine, Section 9(5) Tax Calculator & Fare Quotes | Backend, Customer | P0 | Sprint 4 |
| **EP-06** | Ride Booking State Machine, Idempotency & Phone-Assisted Booking | Backend, Customer, Web | P0 | Sprint 4 |
| **EP-07** | Dispatch Engine, Atomic Offer Lock, Redis GEO & Tracking | Backend, Provider, WS | P0 | Sprints 5–6 |
| **EP-08** | Payments, Cash Control, Double-Entry Immutable Ledger & Recon | Backend, Apps, Web | P0 | Sprint 7 |
| **EP-09** | Admin Control Room, Support SLA & Staffed SOS Workflow | Backend, Web, Apps | P0 | Sprint 8 |
| **EP-10** | Weak-Network/Offline Caching, Localization (Meitei Mayek) & Audio Hints | Flutter Apps | P0 | Sprint 9 |
| **EP-11** | Security Hardening, Load/Field Testing & Release Gate | QA, DevOps, Ops | P0 | Sprint 10 |
| **EP-12** | Food Ordering & Merchant App (FSSAI-Gated) | Full Stack | P1 (Phase 6) | Post-Pilot |
| **EP-13** | Parcel Delivery & Dual-OTP Handover | Full Stack | P1 (Phase 6) | Post-Pilot |

---

## 3. Ten-Sprint Build Plan (2 Weeks / Sprint)

*(Sprints 1–10 span Engineering Foundation + Core MVP Build + Closed Beta Hardening = 20 weeks total.)*

### Sprint 1 — Foundation, Auth, RBAC & DPDP Baseline
- **Stories:**
  - `S1-01` Initialize `apps/api` (NestJS), `apps/admin-web` (Next.js), `packages/flutter-core`, `infra/docker-compose.yml` (Postgres 16 + PostGIS, Redis 7, MinIO/S3).
  - `S1-02` CI pipeline (lint, typecheck, unit tests, migration dry-run, Docker build).
  - `S1-03` Versioned migration setup + immutable table triggers (`audit_logs`, `consent_records`, `status_events`, `ledger_entries`).
  - `S1-04` Phone OTP flow behind `SmsAdapter` (mock locally, DLT CPaaS staging); JWT + rotating hashed refresh tokens.
  - `S1-05` Admin email/password + TOTP MFA login + RBAC guards + `audit_logs` interceptor.
  - `S1-06` DPDP endpoints (`POST /me/consents`, `POST /me/data-requests`, adult age check) + `GET /config/bootstrap` with feature flags.
- **Demo:** Login via OTP on Flutter stub, login to Admin Web with MFA, record consent & view audit log.

### Sprint 2 — Provider Onboarding, Vehicles & KYC Storage
- **Stories:**
  - `S2-01` Provider profile, vehicle CRUD, `service_permissions` model.
  - `S2-02` Private S3 presigned upload/view URLs with audit logging on admin document reads.
  - `S2-03` Admin Verification Queue UI: approve/reject doc w/ mandatory reason, approve/suspend provider, training completion toggle.
  - `S2-04` Nightly BullMQ job flagging expiring/expired documents (`30d/7d/0d`) and auto-suspending affected permissions.
  - `S2-05` Provider Flutter App: Onboarding checklist + camera doc upload + status badges.
- **Demo:** Field agent creates/verifies provider + auto-rickshaw end-to-end; expired doc blocks going online.

### Sprint 3 — Landmarks, Service Zones & Shutdown Pause Controls
- **Stories:**
  - `S3-01` `service_zones` PostGIS multipolygon CRUD + zone resolver (`ST_Contains`).
  - `S3-02` `landmarks` directory with `pg_trgm` + `tsvector` search, alternate spellings, pickup tips; bulk CSV import seeded with **initial 100+ Imphal landmarks**.
  - `S3-03` `GeoAdapter` interface (local DB first → licensed API fallback → Haversine terrain fallback).
  - `S3-04` One-click `PAUSE ZONE` in Admin Web with bilingual shutdown banner synced via Redis (< 2 s).
  - `S3-05` Customer Flutter App: Language picker (`en` / `mni-Mtei` with bundled `NotoSansMeeteiMayek`), Pickup/Drop picker (Landmark | Map Pin | Saved Places).
- **Demo:** Search Imphal landmarks offline-fast with typos; pause zone in Admin and watch Customer app switch instantly.

### Sprint 4 — Pricing, Tax Rules, Quotes & Idempotent Ride Booking
- **Stories:**
  - `S4-01` Versioned `fare_rules` engine (base, distance, waiting, cancellation cap 10%/₹100, MVAG `[0.5×, 2.0×]` multiplier clamp).
  - `S4-02` Tax calculator module supporting **Section 9(5) 5% (no ITC)** & configurable fee GST in integer paise.
  - `S4-03` `POST /rides/quotes` (5-min expiry) & `POST /rides` with `idempotency_keys` enforcement + transactional outbox.
  - `S4-04` Ride state machine + `status_events` audit + 4-digit hashed Start OTP.
  - `S4-05` Customer App: Route & Fare Quote screen + Ride Booking + Active Ride resume.
  - `S4-06` Admin Web: Phone-Assisted Booking form (`source='PHONE_OPS'`) creating real ride record + SMS trigger.
- **Demo:** Create quote, double-tap Book (prove single row!), create phone-assisted booking from Admin Web.

### Sprint 5 — Dispatch Engine, Atomic Assignment & Provider Offer Flow
- **Stories:**
  - `S5-01` Redis GEO online presence + candidate eligibility filter (approved, valid docs, zone match, below cash limit, idle).
  - `S5-02` BullMQ expiring offer batches (25 s TTL, retry next batch, no-provider terminal state w/ helpline).
  - `S5-03` Atomic `accept` (`SELECT ... FOR UPDATE` + partial unique index); concurrent loser gets `409 OFFER_SUPERSEDED`.
  - `S5-04` Provider App: Huge Online/Offline toggle + full-screen Job Offer card with chime, ETA, expected net earnings, Accept/Decline.
  - `S5-05` Admin Web: Manual Dispatch override (`assignment_history` + `audit_logs`).
- **Demo:** Two emulators hit Accept simultaneously — exactly one wins, other receives `409`, customer sees winner.

### Sprint 6 — Trip Execution, Live Tracking & Notifications
- **Stories:**
  - `S6-01` WebSocket Gateway (`/ws`) with JWT handshake, reconnect sync, HTTP fallback polling.
  - `S6-02` Adaptive GPS ping ingest + monthly partitioned `provider_location_events` + 90-day purge job.
  - `S6-03` `arrived` → OTP-verified `start` → `complete` workflow + masked-call adapter stub/integration.
  - `S6-04` Outbox relay → FCM push + DLT SMS fallback (`RIDE_ASSIGNED`, `RIDE_CANCELLED`, `ZONE_PAUSED`).
  - `S6-05` Customer & Provider trip-tracking screens with `Updated HH:MM` indicator & mutual rating.
- **Demo:** Complete full simulated ride across network drop; reconnect restores exact live state; SMS sent on assignment.

### Sprint 7 — Payments, Cash Tracking, Immutable Ledger & Reconciliation
- **Stories:**
  - `S7-01` Double-entry ledger posting service (`SUM(DR) == SUM(CR)` assertion inside DB TX; integer paise only).
  - `S7-02` Cash collection flow + `cash_owed_paise` projection + auto-pause at configurable cash threshold.
  - `S7-03` `PaymentAdapter` integration (sandbox Razorpay/Cashfree) + HMAC webhook verification + replay guard (`external_event_id UNIQUE`).
  - `S7-04` Reconciliation BullMQ job comparing gateway settlement reports vs ledger; generates `reconciliation_mismatches`.
  - `S7-05` Provider Earnings & Cash Settlement screen; Admin Finance Ledger viewer, balanced adjustment modal & refund workflow.
- **Demo:** Complete 1 Cash ride & 1 UPI ride (simulated late webhook); prove balanced journal entries & zero variance recon report.

### Sprint 8 — Control Room, Support SLA & Staffed SOS
- **Stories:**
  - `S8-01` Admin Live Control-Room Board (active trips, ageing unassigned > 2 min, zone status, driver map).
  - `S8-02` Support & Grievance Tickets UI with 3-day SLA countdown (support role **blocked** from ledger writes).
  - `S8-03` SOS flow (gated behind `sos_enabled=false`): incident creation, audio alarm in Safety Room, trusted-contact share URL (`/public/trip-share/:token`), 112 dial button, isolated evidence bucket.
  - `S8-04` Daily Ops KPI Dashboard (fulfilment %, cancel reasons, acceptance latency, repeat rate, contribution margin/ride).
- **Demo:** Trigger SOS in staging; control-room alarm fires, evidence snapshot saved, share link opens read-only map.

### Sprint 9 — Low-Bandwidth Hardening, Localization Polish & Security
- **Stories:**
  - `S9-01` Full offline local cache (Hive/SQLite), retry backoff queue, explicit `Live / Weak / Offline` banners.
  - `S9-02` Complete **native-reviewed Manipuri (`mni-Mtei`)** translation ARB + bundled compressed offline audio hints (`🔊`). (Include `mni-Beng` if confirmed.)
  - `S9-03` `POST /providers/location/batch` offline GPS breadcrumb sync.
  - `S9-04` Security pass: IDOR test suite, rate limits, OWASP dependency scan, secrets audit, admin MFA enforcement check.
  - `S9-05` DPDP data export JSON generator & account anonymization workflow.
- **Demo:** Run app in airplane-mode toggle + 2G throttling + 1.3× font scale in Meitei Mayek with zero clipping or tofu boxes.

### Sprint 10 — Field Acceptance, Load Test & Release Hardening
- **Stories:**
  - `S10-01` Execute load test (100 concurrent active rides, 500 online providers, concurrent accept storms).
  - `S10-02` Closed beta in Imphal on **≥ 3 low-cost Android devices** (2 GB RAM, Android 8–10) with 10–20 real drivers.
  - `S10-03` Backup restore drill + deployment rollback rehearsal + SOS timed drill (< 60 s ack).
  - `S10-04` Fix all P0/P1 defects; sign off **Release Approval Checklist** ([07_QA_DEPLOYMENT_AND_OPS_PLAN.md](./07_QA_DEPLOYMENT_AND_OPS_PLAN.md)).
- **Exit Gate:** All Launch Gate = YES compliance rows evidenced → flip to Controlled Public Pilot!

---

## 4. Definition of Ready (DoR) & Definition of Done (DoD)

**DoR (Before Sprint Start):**
- User story links to PRD ID (`FR-*`), has clear acceptance criteria, API/DB impact identified, UI wireframe/copy ready (or flagged for l10n), external dependency confirmed (e.g., DLT/PA sandbox).

**DoD (Before Merging as Done):**
- Code reviewed & merged; automated unit/integration tests pass in CI.
- Idempotency, RBAC, and audit logging verified on state-changing endpoints.
- Forward-only DB migration tested on clean + seeded database.
- Strings extracted to ARB (no hard-coded English in Flutter widgets!).
- Structured logs/Sentry context added (no PII/tokens/OTPs logged in plaintext).
- Demonstrated on staging (or Android device) at Sprint Review.

---

## 5. Indicative Team Allocation (Adaptable if Solo / Smaller Team)

- **Lean Team (10–14 people — Blueprint):** 1 Tech Lead, 2 Backend, 2 Flutter, 1 Next.js Admin, 1 UI/UX (with Manipuri translator), 1 QA, 0.5 DevOps, 1 PM, 1 Ops Manager, 2–3 Driver Onboarding, 2 Support/Control-Room agents, external CA/Legal/Insurance.
- **If building solo/micro-team first:** Cut parallel scope by running **Concierge MVP + Backend/Admin + Customer/Provider Flutter sequentially** before hiring ops staff for pilot launch.
