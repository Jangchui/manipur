# System Architecture Document

**Project:** Manipur Super-App  
**Style:** Modular Monolith (Clean Domain Boundaries, Single Deployable Core API + Workers)  
**Date:** 19 December 2026

---

## 1. Architectural Overview

A **modular monolith** in NestJS/TypeScript gives us strong domain isolation, atomic PostgreSQL transactions (crucial for double-entry ledger & atomic dispatch), and low operational overhead for a lean team. Modules communicate via typed internal interfaces and an in-process domain event bus (with transactional outbox for async/BullMQ jobs). Any module can later be extracted into a microservice if scale justifies it.

```mermaid
flowchart TB
  subgraph Clients["Client Layer"]
    CA["Customer App (Flutter Android)"]
    PA["Provider App (Flutter Android)"]
    MA["Merchant App (Flutter / Tablet)"]
    AW["Admin & Ops Web (Next.js / React + MFA)"]
  end

  subgraph Edge["Edge & Gateway (India Region)"]
    CF["TLS / WAF / Rate Limiter / CDN"]
  end

  subgraph Core["Backend Core (NestJS Modular Monolith)"]
    API["REST API (/api/v1) + WebSocket Gateway"]
    WRK["Background Workers (BullMQ)"]
  end

  subgraph Data["State & Storage (Private VPC)"]
    PG[("PostgreSQL 16 + PostGIS")]
    RD[("Redis 7 (Presence, Locks, Queues)")]
    S3[("Private S3 Storage (KYC, Photos, Evidence)")]
  end

  subgraph Ext["External Adapters (Swappable Interfaces)"]
    MAP["GeoAdapter (OSM + Google/Ola Maps)"]
    PAY["PaymentAdapter (Razorpay / Cashfree)"]
    SMS["NotificationAdapter (DLT SMS / FCM / WhatsApp)"]
    CALL["CallMaskingAdapter (Exotel / Knowlarity)"]
  end

  CA & PA & MA & AW --> CF --> API
  API <--> PG
  API <--> RD
  API <--> S3
  WRK <--> PG
  WRK <--> RD
  API --> Ext
  WRK --> Ext
```

---

## 2. Recommended Repository Structure (Directly Inside `/home/jpan/manipur`)

When implementation begins, organize directly in this project folder (no extra wrapper directory):

```text
/home/jpan/manipur/
├── README.md
├── docs/                       # This specification suite
├── deep-research-report.md     # Source research
├── manipur_super_app_execution_blueprint.pdf
├── infra/                      # Docker Compose, Terraform/IaC, Nginx, observability configs
├── apps/
│   ├── api/                    # NestJS modular monolith (REST + WS + BullMQ worker entrypoint)
│   ├── admin-web/              # Next.js (App Router) role-based Operations, Finance & Safety portal
│   ├── customer-app/           # Flutter Android app (Customer)
│   ├── provider-app/           # Flutter Android app (Driver / Delivery Partner)
│   └── merchant-app/           # Flutter Android app (Restaurant / Shop — Phase 6)
└── packages/
    ├── api-contracts/          # OpenAPI-generated TS/Dart client schemas
    ├── flutter-core/           # Shared Dart pkg: auth, API client, offline cache, l10n, fonts, theme
    └── ts-shared/              # Shared enums, money helpers (paise integer math), validation
```

---

## 3. Ten Backend Domain Modules (`apps/api/src/modules/`)

| Module | Core Responsibilities | Owned Tables (prefix/group) | Dependencies |
|---|---|---|---|
| **1. `identity`** | Phone OTP auth, JWT/refresh rotation, device binding, RBAC, admin MFA (TOTP), DPDP consent & erasure requests | `users`, `roles`, `user_roles`, `devices`, `sessions`, `consent_records`, `data_subject_requests` | NotificationAdapter |
| **2. `providers`** | Provider profile, KYC/vehicle docs (signed S3 upload), verification workflow, service permissions, vehicle categories, expiry jobs, online availability | `providers`, `provider_documents`, `vehicles`, `vehicle_documents`, `service_permissions`, `verifications` | Identity, S3, Audit |
| **3. `merchants`** *(Phase 6)* | Merchant/outlet onboarding, FSSAI verification gate, operating hours, prep time, menus/categories/items/options | `merchants`, `outlets`, `merchant_documents`, `menu_categories`, `menu_items`, `menu_item_options`, `operating_hours` | Identity, S3, Audit |
| **4. `locations`** | Curated Manipur landmark directory (alternate spellings, pickup tips), PostGIS service zones/geofences, zone pause state, geocoding/ETA adapters | `service_zones`, `landmarks`, `saved_locations`, `addresses` | GeoAdapter, Redis |
| **5. `pricing`** | Versioned fare/fee rules, MVAG-clamped dynamic multiplier `[0.5, 2.0]`, promotions/coupons, tax calculator (Section 9(5) 5% / fee GST / 0.5% TCS), expiring quotes | `fare_rules`, `promotions`, `promotion_redemptions`, `fare_quotes` | Locations |
| **6. `bookings`** | Separate state-machine workflows for `ride_bookings`, `food_orders`, `delivery_jobs`; idempotency enforcement; phone-assisted booking; status event log | `ride_bookings`, `food_orders`, `order_items`, `delivery_jobs`, `status_events`, `idempotency_keys` | Pricing, Locations, Outbox |
| **7. `dispatch`** | Eligible candidate filter (PostGIS + Redis GEO), ETA ranking, expiring offer batches, atomic lock on accept, retry/escalation, live/last-known GPS tracking, food prep-delay timer | `dispatch_offers`, `assignment_history`, `provider_location_events` | Providers, Locations, Bookings, Redis, WS |
| **8. `payments`** | Cash collection records, Payment Aggregator orders, HMAC webhook verification + replay guard, double-entry immutable ledger, refunds, reversal entries | `payments`, `payment_events`, `ledger_accounts`, `ledger_entries`, `refunds`, `commission_records` | PaymentAdapter, Outbox |
| **9. `settlements`** | Daily provider/merchant payable calculation, cash-owed threshold pause check, payout batching, bank/UPI transfer status, daily mismatch reconciliation report | `settlements`, `settlement_items`, `reconciliation_runs`, `reconciliation_mismatches` | Payments, Providers, Merchants |
| **10. `operations`** | Support tickets, complaints, SOS & safety incidents, access-controlled evidence vault, feature flags, audit logs, notification logs, analytics views | `support_tickets`, `incidents`, `incident_evidence`, `audit_logs`, `notification_logs`, `feature_flags`, `outbox_events` | All (read/event sink) |

---

## 4. Critical Architecture Patterns

### 4.1 Money & Immutable Double-Entry Ledger
- **Integer Paise Only:** Never store or calculate currency in floating point. Every amount is `BIGINT` in **paise** (`₹200.50` = `20050`).
- **Double-Entry Balance Invariant:** Every financial transaction posts a balanced journal group where `SUM(debits) == SUM(credits)` inside the same PostgreSQL transaction.
- **No Updates / No Deletes:** `ledger_entries` is append-only (enforced via DB trigger blocking `UPDATE`/`DELETE`). Errors and refunds are corrected via **explicit reversal/adjustment entries**.
- **Explicit Split Line Items (Example Ride — ₹200.00 Cash Collected):**
  - `DR` Provider Cash-in-Hand Receivable (₹200.00)
  - `CR` Provider Earnings Payable (₹160.00 — 80% floor verified)
  - `CR` Platform Commission Revenue (₹30.48)
  - `CR` GST Section 9(5) Liability (₹9.52 — 5% tax-inclusive example; *exact tax treatment verified by CA!*)
  - *(Note: Exact formula is parameterized by `fare_rules` + `tax_rules`, never hard-coded!)*

### 4.2 Atomic Dispatch & Race-Condition Prevention

```mermaid
sequenceDiagram
  participant C as Customer App
  participant API as Bookings / Dispatch
  participant PG as PostgreSQL (TX)
  participant RD as Redis (GEO/Locks)
  participant P1 as Provider 1
  participant P2 as Provider 2

  C->>API: POST /rides (Idempotency-Key)
  API->>PG: INSERT ride_bookings (REQUESTED) + outbox
  API->>RD: GEORADIUS online eligible providers
  API->>PG: INSERT dispatch_offers (P1, P2, expires +25s)
  API-->>P1: WS + Push Offer Card
  API-->>P2: WS + Push Offer Card
  P1->>API: POST /offers/:id/accept
  P2->>API: POST /offers/:id/accept (50ms later)
  API->>PG: SELECT ... FOR UPDATE on ride_bookings
  Note over API,PG: P1 wins atomically! status -> ASSIGNED
  API->>PG: Mark P1 ACCEPTED, P2 EXPIRED/SUPERSEDED
  API-->>P1: 200 OK (Assignment + Pickup Info)
  API-->>P2: 409 CONFLICT (Offer already taken)
  API-->>C: WS + Push + SMS fallback (Driver + Plate + OTP)
```

### 4.3 Transactional Outbox & Reliable Messaging
Every state transition that triggers push notifications, SMS, webhooks, or analytics writes an `outbox_events` row **inside the same DB transaction**. A lightweight BullMQ poller dispatches events with exponential backoff & dead-letter queue (DLQ), guaranteeing **at-least-once delivery** without losing notifications if Redis blips.

### 4.4 Weak-Network & Shutdown Resilience Design
- **Client Sync:** Every app caches active booking JSON + landmarks in local SQLite/Hive (`flutter-core`). On reconnect, app calls `GET /bookings/active` to reconcile authoritative server state (never trusts stale local state).
- **WebSocket Fallback:** Socket.IO / native WS over TLS with heartbeat + reconnect backoff. If WS drops, client falls back to adaptive HTTP polling (10–30 s) and server sends critical transitions via FCM push + DLT SMS.
- **Shutdown Mode:** `service_zones.status` cached in Redis; toggling `PAUSED` via Admin Web propagates within **< 2 s**, blocking new bookings while preserving helpline CTA and allowing active trips to finish safely.

### 4.5 Adapter Interfaces (No Vendor Lock-In)
- `GeoAdapter`: `geocode()`, `reverseGeocode()`, `routeEta()` — primary paid API (Google Maps India-billed or Ola Maps) + **PostGIS local landmark table first** (cuts paid API calls by >60%!) + Haversine-terrain fallback.
- `PaymentAdapter`: `createOrder()`, `verifyWebhookSignature()`, `fetchPaymentStatus()`, `initiateRefund()`, `executeTransfer()`.
- `NotificationAdapter`: `sendPush()` (FCM), `sendSms()` (DLT-registered CPaaS), `sendWhatsApp()` (optional fallback).
- `StorageAdapter`: S3-compatible presigned PUT/GET URLs (short TTL, private bucket, zero public URLs for KYC/evidence).

---

## 5. Security, Privacy (DPDP) & CERT-In Architecture

- **Zero Direct DB Access:** Mobile & web apps communicate solely via versioned HTTPS/WSS APIs (`/api/v1`).
- **Authentication:** Short-lived JWT Access Token (15 min) + opaque Rotating Refresh Token (stored hashed in `sessions`, bound to device ID). Admin accounts require **TOTP MFA** + optional IP allowlist for Finance/Super-Admin.
- **Object-Level Authorization:** Every endpoint validates tenant/owner (`customer_id === user.id` or assigned `provider_id === provider.id`) — prevents IDOR attacks.
- **Encryption:** TLS 1.3 in transit; AES-256 at rest on PostgreSQL, S3, and backups; KMS-managed secrets (never committed to Git).
- **Document & Evidence Isolation:** KYC docs (`provider_documents`) and safety evidence (`incident_evidence`) live in **separate private S3 buckets/prefixes** with distinct IAM roles; every read is logged in `audit_logs`.
- **CERT-In Compliance:** Synchronized NTP servers (IST), centralized immutable log sink in **India region (`ap-south-1`)** with **180-day hot/warm retention**, documented **6-hour incident reporting runbook**.
- **DPDP Readiness (by 13 May 2027):** Separate `users` PII table from transactional records so account deletion can pseudonymize/erase PII while keeping tax/ledger/safety records compliant. Automated retention job purges raw GPS breadcrumbs after configured window (e.g., 90 days unless linked to open dispute/incident).

---

## 6. Deployment & Scaling Topology

- **Environments:** `local` (Docker Compose) → `dev` → `staging` (mirrors prod, sandbox PA/SMS) → `prod` (India region `ap-south-1`).
- **Pilot Footprint (Cost-Optimized, ~₹15k–35k/mo cloud baseline):**
  - 2× small API containers (stateless, rolling deploys, autoscaling-ready)
  - 1× Worker container (BullMQ jobs + Outbox relay)
  - 1× Next.js Admin Web container
  - Managed PostgreSQL + PostGIS (automated daily snapshots + PITR, Multi-AZ when revenue justifies)
  - Managed Redis (persistence enabled for queues; volatile keys separated by DB/prefix)
  - Object Storage (private S3) + Sentry + OpenTelemetry / Grafana Stack
- **Growth Path (Extraction Triggers):**
  - Extract `dispatch/location-ingest` first when active online providers exceed ~5,000 (high write QPS on GPS pings).
  - Add PostgreSQL read replica for Admin analytics & reporting before splitting databases.
