# QA, Deployment, Operations & First-30-Days Plan

**Purpose:** Define exact quality gates, deployment/DR procedures, Manipur control-room SOPs, internet-shutdown playbook, and Phase 0 field execution checklist.

---

## 1. QA & Testing Strategy

### 1.1 Automated Test Pyramid
| Layer | Tooling | Coverage Requirement |
|---|---|---|
| **Unit** | Jest (API), `flutter_test` (Mobile) | 100% of fare/tax/multiplier math, state machine transitions, ledger balance invariant (`DR == CR`), OTP hashing |
| **Integration** | Jest + Supertest + Testcontainers (PostgreSQL/PostGIS + Redis) | Every critical API flow, idempotency duplicates, HMAC webhook verification + replay rejection, RBAC negative tests |
| **Concurrency** | Parallel Promise storm test | 10 providers accepting 1 offer → **exactly 1 winner (`200`), 9 losers (`409`)**; double booking submit → **1 row** |
| **E2E / Contract** | OpenAPI schema validation + Playwright (Admin) | Phone-assisted booking, verification approval, zone pause, ledger adjustment |
| **Load** | k6 | 100 concurrent active rides, 500 online providers, p95 quote < 1.5 s, p95 accept < 500 ms |

### 1.2 Mandatory Edge-Case Scenarios
1. Customer double-taps `Book Ride` on laggy network → 1 booking, 1 dispatch batch.
2. Provider declines or ignores offer → expires at 25 s, retries next batch.
3. No providers online → clear localized message + `Call Support` CTA.
4. Customer kills app mid-ride & reopens → `/rides/active` restores exact driver, plate, OTP, status.
5. Late payment webhook arrives 10 min after app closed → backend marks `PAID`, posts ledger, pushes receipt.
6. Driver owes ≥ cash threshold → new cash-only offers blocked until UPI commission settlement verified.
7. Admin pauses zone during active rides → new rides blocked w/ bilingual banner; active rides continue safely.
8. Admin `SUPPORT_AGENT` tries calling `POST /admin/ledger/adjustments` → returns `403 FORBIDDEN` + logs attempt.

### 1.3 Device & Manipur Network Matrix
Test on **physical low-end Android phones** before Beta:
- Android 8.1 / 9 / 10 (2 GB RAM, small 5.5" screen) — **verify Meitei Mayek renders with zero `□` tofu boxes** and 1.3× font scaling does not clip diacritics.
- Android 13 / 14 / 15 (aggressive OEM battery optimization / background location killing).
- Throttled profiles: **2G (100 kbps, 800 ms RTT)**, **30% packet loss**, **complete offline mid-ride → reconnect**.
- Physical route tests in Imphal pilot zone (GPS drift near crowded markets/covered areas, landmark pickup clarity).

### 1.4 Security & Release Hardening
- Independent **VAPT / penetration test** before broad public launch (focus: API IDOR, OTP brute force, JWT/MFA bypass, webhook forgery, S3 bucket exposure).
- Automated CI checks: `npm audit` / Trivy container scan / secret scanning (Gitleaks).
- Verify **CERT-In** log retention (180 days in India region, NTP-synced IST clocks).

---

## 2. CI/CD, Deployment, Backup & Rollback

### 2.1 Environments & Promotion
- `local`: Docker Compose (`postgres/postgis`, `redis`, `minio`, mock SMS/PA).
- `dev`: Auto-deploy on merge to `main`.
- `staging`: Release branch; live sandbox PA & staging DLT SMS; mirrors prod infra.
- `prod`: Manual approval gate + tagged release (`vX.Y.Z`); India region (`ap-south-1`).

### 2.2 Monitoring & Alerts (Sentry + OpenTelemetry)
| Alert | Condition | Channel |
|---|---|---|
| **SOS Triggered** | Any `incidents.type = 'SOS'` | Instant dashboard alarm + SMS/call to on-duty `SAFETY_OFFICER` |
| **API Error Spike** | 5xx > 2% over 5 min | Ops Slack/WhatsApp + Pager |
| **Ageing Unassigned Job** | Ride in `OFFERING` > 2 min | Control-room board highlight + sound |
| **Webhook Failures** | Any signature fail or DLQ > 0 | Tech Lead + Finance alert |
| **Ledger Imbalance** | Automated hourly check `SUM(DR) != SUM(CR)` | **CRITICAL** — freeze payouts & page Tech Lead + Finance |
| **Disk / DB Connections** | > 80% capacity | DevOps alert |

### 2.3 Backups, Restore & Rollback Rehearsal
- **PostgreSQL:** Automated daily snapshots + WAL PITR (RPO ≤ 5 min, RTO ≤ 60 min); stored encrypted in India region.
- **Rehearsal (Mandatory in Sprint 10):** Restore latest prod-like snapshot to clean staging DB and verify row counts + ledger sums.
- **Rollback:** Blue/green or rolling container rollback to previous immutable image tag in < 5 min; all DB migrations must be **backward-compatible** with the previous API version (expand-and-contract pattern).

---

## 3. Local Operations & Control-Room SOP

### 3.1 Daily Operating Rhythm (Pilot Hours e.g. 06:00–22:00 IST)
| Window | Required Actions |
|---|---|
| **Before Opening (05:45)** | Verify ≥ min online drivers, zone status `ACTIVE`, helpline phones working, broadband online, staffing assigned, check local traffic/curfew news |
| **Active Service** | Watch ageing jobs (> 2 min), handle phone-assisted bookings directly in Admin Web (never shadow spreadsheets!), intervene on stuck rides, resolve urgent complaints |
| **Afternoon Check (14:00)** | Review demand/supply gaps, driver acceptance/cancellation anomalies, pending doc verifications |
| **End of Day (22:15)** | Run cash vs digital reconciliation, flag mismatches, log operational/connectivity incidents, publish 1-page daily metrics summary |

### 3.2 Internet-Shutdown & Disruption Playbook (Manipur-Specific)
Because Imphal and neighbouring districts experience periodic **48-hour to 5-day mobile data & VPN bans**:
1. **Trigger:** Official govt order or sudden > 60% simultaneous drop in active mobile heartbeats.
2. **Immediate Action (within 10 min):**
   - Control room switches to **Fixed Broadband + Voice Line Mode**.
   - Evaluate whether safety allows continuing rides; if curfew/unrest exists, click **`PAUSE ZONE`** immediately with clear bilingual message.
   - Notify drivers via **phone call / SMS** (if SMS unrestricted) — never ask drivers to bypass bans or use illegal VPNs.
3. **Resumption:** Verify zone safety with local ops lead & authorities → restore `ACTIVE` → confirm reconciliation of offline cash trips completed during outage.

### 3.3 SOS Escalation SOP *(Required Before Setting `sos_enabled=true`)*
1. On-duty `SAFETY_OFFICER` acknowledges alert **< 60 seconds**.
2. Call rider immediately; check live/last-known GPS + driver identity/plate.
3. Attempt driver contact if safe / escalate simultaneously to **112 / nearest police station** and customer's trusted contacts.
4. Preserve immutable `incident_evidence` snapshot (GPS trace, booking log, call log).
5. Post-incident review within 24 hours; suspend provider pending investigation if misconduct alleged.

---

## 4. First-30-Days Execution Checklist (Phase 0 — Start Immediately)

### Business & Field Research (No Code Dependency)
- [ ] Interview **≥ 25 customers** (students, workers, older/first-time smartphone users) on booking habits, cash vs UPI, trust, Meitei Mayek vs Bengali script preference.
- [ ] Interview **≥ 20 drivers/riders** (auto unions, e-rickshaw, cab, bike) on routes, daily earnings, acceptable commission, phone models.
- [ ] Visit **≥ 10 restaurants** and **≥ 10 local shops** (note existing Swiggy/Zomato/Taste of Imphal/Entiremart pain points & FSSAI status for Phase 6).
- [ ] Map **100+ core Imphal landmarks** (with alternate spellings & pickup instructions) and propose exact Pilot Zone polygon.
- [ ] Run a **2-week Concierge MVP** (phone/WhatsApp + manual assignment to 10–15 verified drivers) tracking real requests, declines, wait times, willingness to pay.

### Legal, Regulatory & Vendors (Start in Week 1 — Longest Lead Time!)
- [ ] Meet **Directorate of Transport, Manipur** to get written copy of Nov 2026 **Manipur MV Aggregator Rules** (fee ₹50k, surety, insurance ₹1L/₹3L vs ₹5L/₹10L, bike taxi eligibility, fare caps).
- [ ] Engage **Manipur CA** to sign off on **Section 9(5) GST (Notif. 09/2026)** invoicing, ledger chart of accounts, and TCS treatment.
- [ ] Engage **legal counsel** on DPDP Rules (deadline **13 May 2027**), partner contracts, Consumer E-Commerce grievance officer, and FSSAI Central License (before Food).
- [ ] Submit **TRAI DLT Principal Entity registration** (~₹5,900 incl. GST) + OTP/booking SMS templates.
- [ ] Apply / pre-qualify with **Payment Aggregator** (Razorpay Route / Cashfree Easy Split) — verify ₹40L turnover underwriting workaround if brand-new entity.
- [ ] Select **primary `GeoAdapter` provider** (Google Maps India-billed vs Ola Maps) & verify offline tile caching licence terms.
- [ ] Arrange **ops office base** in Imphal with reliable **fixed broadband** + dedicated helpline number.

### Product & Tech Prep
- [ ] Confirm open items in [00_DECISIONS_AND_COMPLIANCE_REGISTER.md](./00_DECISIONS_AND_COMPLIANCE_REGISTER.md) (brand name, entity, budget, team model, script toggle, vehicle classes).
- [ ] Hire/assign native Manipuri reviewer for UI copy, legal notices, consent, and recorded audio hints.
- [ ] Run Figma prototype usability test with ≥ 10 Imphal users (≥ 80% unassisted completion).
- [ ] Initialize repo skeleton (`apps/api`, `apps/admin-web`, `apps/customer-app`, `apps/provider-app`, `infra/`) and start Sprint 1.

---

## 5. Public Launch Release Approval Checklist (All Must Be `PASS`)

| Gate | Condition | Status |
|---|---|---|
| Product | Core Customer & Provider workflows pass acceptance tests | `[ ]` |
| Location | Landmark search, GPS, pin-adjust verified physically in Imphal pilot zone | `[ ]` |
| Dispatch | Atomic assign, timeout, retry, manual ops assign pass concurrency tests | `[ ]` |
| Payments | Cash & UPI flows reconcile to ₹0 variance; refunds & reversals tested | `[ ]` |
| Compliance | All `Launch Gate = YES` rows in Register evidenced on file | `[ ]` |
| Safety | Control room staffed; SOS drill < 60 s ack + 112 fallback tested | `[ ]` |
| Support | Trained Manipuri/English helpline active; Grievance Officer published | `[ ]` |
| Infra & Sec | Monitoring, backups/restore drill, rollback rehearsal, MFA, pen-test done | `[ ]` |
| Supply | ≥ 30–50 verified, trained, active drivers covering pilot zone hours | `[ ]` |
| Localization | Native reviewer signed off on UI, fares, cancellation, consent & SOS copy | `[ ]` |

---

## 6. Pilot KPIs & Expansion Gate (Do Not Scale on Downloads Alone!)

- **Fulfilment Rate:** ≥ 85%
- **Repeat Usage:** ≥ 25% of first-time riders repeat within 30 days *(track 7-day repeat too)*
- **Crash-Free Sessions:** ≥ 99.5%
- **Safety:** 0 unresolved critical incidents
- **Economics:** Positive/improving **contribution margin per completed ride** tracked separately from subsidies
- **Supply Health:** Provider monthly churn < 30%; on-time reconciled settlements
