# Database ERD & Data Dictionary

**Engine:** PostgreSQL 16 + PostGIS 3.4  
**Conventions:**
- Primary keys: `UUID` (generated via `gen_random_uuid()` / UUIDv7 at app layer for index locality)
- Timestamps: `TIMESTAMPTZ` (stored in UTC; rendered in `Asia/Kolkata`)
- Money: `BIGINT` in **paise** (never `FLOAT` / `DOUBLE`)
- Soft deletion: `deleted_at TIMESTAMPTZ NULL` on mutable master data; **never** soft-delete or mutate `ledger_entries`, `audit_logs`, or `status_events`
- Migrations: Versioned forward-only migrations (Prisma/TypeORM/node-pg-migrate)

---

## 1. High-Level Entity Relationship Diagram

```mermaid
erDiagram
  users ||--o{ user_roles : has
  users ||--o{ devices : uses
  users ||--o{ sessions : owns
  users ||--o{ consent_records : grants
  users ||--o| providers : becomes
  users ||--o{ merchants : owns

  providers ||--o{ provider_documents : submits
  providers ||--o{ vehicles : registers
  providers ||--o{ service_permissions : holds
  providers ||--o{ dispatch_offers : receives

  merchants ||--o{ outlets : operates
  outlets ||--o{ menu_categories : organizes
  menu_categories ||--o{ menu_items : contains

  service_zones ||--o{ landmarks : contains
  service_zones ||--o{ fare_rules : governs
  fare_quotes ||--o| ride_bookings : converts_to
  fare_quotes ||--o| delivery_jobs : converts_to

  users ||--o{ ride_bookings : books
  providers ||--o{ ride_bookings : fulfills
  ride_bookings ||--o{ dispatch_offers : triggers
  ride_bookings ||--o{ payments : settled_by

  users ||--o{ food_orders : places
  outlets ||--o{ food_orders : prepares
  food_orders ||--o{ order_items : includes

  users ||--o{ delivery_jobs : sends
  payments ||--o{ ledger_entries : posts
  ledger_accounts ||--o{ ledger_entries : holds
  settlements ||--o{ settlement_items : batches

  users ||--o{ support_tickets : files
  users ||--o{ incidents : reports
  incidents ||--o{ incident_evidence : attaches
```

---

## 2. Data Dictionary by Group

### 2.1 Identity & DPDP Group

#### `users`
| Column | Type | Constraints / Notes |
|---|---|---|
| `id` | `UUID` | PK |
| `phone_e164` | `VARCHAR(16)` | `UNIQUE NOT NULL` (e.g., `+919876543210`; nullable only after DPDP erasure anonymization) |
| `full_name` | `VARCHAR(120)` | Nullable on initial OTP login |
| `email` | `VARCHAR(180)` | Nullable, unique if present (required for admin staff) |
| `preferred_locale` | `VARCHAR(16)` | Default `'en'` (`en`, `mni-Mtei`, `mni-Beng`) |
| `is_adult_declared` | `BOOLEAN` | `NOT NULL DEFAULT false` (DPDP age gate) |
| `status` | `VARCHAR(24)` | `ACTIVE`, `SUSPENDED`, `DELETED_ANONYMIZED` |
| `mfa_totp_secret_enc` | `TEXT` | Encrypted secret (admin roles only) |
| `mfa_enabled` | `BOOLEAN` | `NOT NULL DEFAULT false` |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` |

#### `roles` & `user_roles`
- `roles(id, code UNIQUE, description)` — seeded: `CUSTOMER`, `PROVIDER`, `MERCHANT_OWNER`, `MERCHANT_STAFF`, `OPS_AGENT`, `ONBOARDING_AGENT`, `SUPPORT_AGENT`, `SAFETY_OFFICER`, `FINANCE_ADMIN`, `SUPER_ADMIN`.
- `user_roles(user_id FK, role_id FK, assigned_by FK, assigned_at)` — PK `(user_id, role_id)`.

#### `devices` & `sessions`
- `devices(id, user_id FK, platform, os_version, app_name, app_version, fcm_token, device_fingerprint, last_seen_at)`
- `sessions(id, user_id FK, device_id FK, refresh_token_hash UNIQUE, ip_inet, expires_at, revoked_at, created_at)`

#### `consent_records` & `data_subject_requests` (DPDP)
- `consent_records(id, user_id FK, purpose_code, notice_version, locale, granted BOOL, ip_inet, recorded_at)` — append-only history (`CORE_SERVICE`, `LOCATION_TRACKING`, `MARKETING_SMS`, `ANALYTICS`).
- `data_subject_requests(id, user_id FK, type ENUM('ACCESS','CORRECT','DELETE','GRIEVANCE'), status, due_at, resolved_by FK, resolution_note, created_at, resolved_at)` — enforces ≤90-day DPDP SLA.

---

### 2.2 Providers & Vehicles Group

#### `providers`
| Column | Type | Constraints / Notes |
|---|---|---|
| `id` | `UUID` | PK |
| `user_id` | `UUID` | `UNIQUE NOT NULL FK -> users(id)` |
| `provider_code` | `VARCHAR(24)` | `UNIQUE` (human-readable ID e.g., `IMP-DRV-00042`) |
| `photo_object_key` | `TEXT` | Private S3 key |
| `verification_status` | `VARCHAR(24)` | `DRAFT`, `SUBMITTED`, `UNDER_REVIEW`, `APPROVED`, `REJECTED`, `SUSPENDED` |
| `training_completed_at` | `TIMESTAMPTZ` | Tracks MVAG induction completion |
| `is_online` | `BOOLEAN` | `NOT NULL DEFAULT false` |
| `current_status` | `VARCHAR(24)` | `OFFLINE`, `IDLE`, `ON_OFFER`, `BUSY`, `PAUSED_CASH_LIMIT` |
| `last_location` | `GEOGRAPHY(POINT, 4326)` | GiST indexed (hot path also in Redis GEO) |
| `last_location_at` | `TIMESTAMPTZ` | Staleness indicator |
| `cash_owed_paise` | `BIGINT` | `NOT NULL DEFAULT 0` (cached projection; reconciled against ledger) |
| `rating_avg` | `NUMERIC(3,2)` | `NOT NULL DEFAULT 5.00` |
| `rating_count` | `INT` | `NOT NULL DEFAULT 0` |
| `active_vehicle_id` | `UUID` | Nullable FK -> `vehicles(id)` |
| `home_zone_id` | `UUID` | FK -> `service_zones(id)` |

#### `provider_documents` & `vehicle_documents`
- Columns: `id, owner_id FK, doc_type` (`AADHAAR_MASKED_REF`, `DL`, `POLICE_CLEARANCE`, `RC`, `COMMERCIAL_PERMIT`, `FITNESS`, `PUCC`, `INSURANCE`, `PAN`), `doc_number_masked, storage_key, expires_at DATE, status` (`PENDING`, `APPROVED`, `REJECTED`, `EXPIRED`), `reviewed_by FK, rejection_reason, reviewed_at`.
- **Constraint:** Partial unique/active check + nightly job marking docs `EXPIRED` and auto-suspending affected `service_permissions`.

#### `vehicles`
- `id, provider_id FK, ownership_type` (`OWN`, `FLEET`), `category` (`AUTO`, `E_RICKSHAW`, `BIKE`, `HATCHBACK`, `SEDAN`, `SUV`, `GOODS_MINI`), `plate_number UNIQUE, make_model, color, passenger_capacity INT, is_ev BOOL, is_accessible BOOL, permit_type` (`COMMERCIAL`, `PRIVATE`), `status`.

#### `service_permissions` & `verifications`
- `service_permissions(id, provider_id FK, service_code, status, approved_by FK, approved_at)` — `service_code`: `RIDE_AUTO`, `RIDE_E_RICKSHAW`, `RIDE_CAB`, `RIDE_BIKE`, `FOOD_DELIVERY`, `PARCEL_DELIVERY`.
- `verifications(id, entity_type, entity_id, reviewer_id FK, decision, notes, created_at)` — immutable audit of approvals/rejections.

---

### 2.3 Merchants & Catalogue Group (Phase 6)

- **`merchants`**: `id, owner_user_id FK, legal_name, pan_masked, gstin, bank_account_ref, fssai_agg_status, status, created_at`.
- **`outlets`**: `id, merchant_id FK, zone_id FK, name, fssai_number, fssai_expires_at DATE, address_text, location GEOGRAPHY(POINT,4326), landmark_id FK, is_open BOOL, prep_time_minutes INT, commission_rule_id FK, status` (`DRAFT`, `LIVE`, `PAUSED`, `SUSPENDED`).
  - **Check Constraint / Service Gate:** `status = 'LIVE'` requires non-null `fssai_number` AND `fssai_expires_at > CURRENT_DATE`.
- **`merchant_documents`**, **`menu_categories(id, outlet_id, name_jsonb, sort_order, is_active)`**, **`menu_items(id, category_id, name_jsonb, desc_jsonb, price_paise, is_veg BOOL, image_key, in_stock BOOL, prep_minutes_override)`**, **`menu_item_options(id, item_id, group_name_jsonb, option_name_jsonb, delta_paise, is_required)`**, **`operating_hours(id, outlet_id, day_of_week, open_time, close_time)`**.

---

### 2.4 Locations & Pricing Group

#### `service_zones`
- `id, code UNIQUE, name, district, boundary GEOGRAPHY(MULTIPOLYGON, 4326) GiST, status` (`ACTIVE`, `PAUSED`, `PLANNED`), `pause_message_jsonb, enabled_services TEXT[], enabled_vehicles TEXT[], operating_hours_jsonb, max_cash_owed_paise BIGINT`.

#### `landmarks` (Curated Manipur Directory)
- `id, zone_id FK, district, town_village, locality, primary_name, localized_names JSONB, alt_spellings TEXT[], pickup_instructions JSONB, location GEOGRAPHY(POINT, 4326) GiST, category` (`MARKET`, `HOSPITAL`, `SCHOOL`, `JUNCTION`, `AIRPORT`, `GOVT`, `LOCALITY`), `is_verified BOOL, search_tsv TSVECTOR` (GIN indexed for fast fuzzy/prefix search on low-bandwidth typing).

#### `addresses` & `saved_locations`
- `saved_locations(id, user_id FK, label, landmark_id FK, custom_note, location GEOGRAPHY(POINT,4326))`.

#### `fare_rules`, `promotions`, `fare_quotes`
- `fare_rules(id, zone_id FK, service_type, vehicle_category, base_fare_paise, base_distance_m, per_km_paise, per_min_wait_paise, free_wait_min, min_fare_paise, commission_bps INT, tax_rule_code, cancel_fee_bps INT, cancel_fee_cap_paise BIGINT, min_multiplier NUMERIC(3,2) CHECK >= 0.50, max_multiplier NUMERIC(3,2) CHECK <= 2.00, effective_from, effective_to, is_active)`.
- `fare_quotes(id, user_id FK, service_type, vehicle_category, zone_id FK, pickup_point GEOGRAPHY, drop_point GEOGRAPHY, pickup_landmark_id FK, drop_landmark_id FK, distance_m INT, duration_s INT, fare_rule_id FK, multiplier NUMERIC(3,2), breakdown_jsonb, total_paise BIGINT, expires_at TIMESTAMPTZ, consumed_at TIMESTAMPTZ)`.

---

### 2.5 Transactions Group (Separate Domain Tables!)

#### `ride_bookings`
| Column | Type | Notes |
|---|---|---|
| `id` | `UUID` | PK |
| `booking_code` | `VARCHAR(20)` | `UNIQUE` (e.g., `MR-261219-0042`) |
| `customer_id` | `UUID` | FK -> `users(id)` |
| `provider_id` | `UUID` | Nullable FK -> `providers(id)` |
| `vehicle_id` | `UUID` | Nullable FK -> `vehicles(id)` |
| `zone_id` | `UUID` | FK -> `service_zones(id)` |
| `quote_id` | `UUID` | FK -> `fare_quotes(id)` |
| `source` | `VARCHAR(16)` | `APP`, `PHONE_OPS` |
| `created_by_agent_id` | `UUID` | Nullable FK -> `users(id)` (set when `PHONE_OPS`) |
| `status` | `VARCHAR(32)` | Enumerated state machine values |
| `vehicle_category` | `VARCHAR(24)` | `AUTO`, `E_RICKSHAW`, `BIKE`, `HATCHBACK`, `SEDAN` |
| `pickup_point`, `drop_point` | `GEOGRAPHY(POINT,4326)` | Actual pin |
| `pickup_label`, `drop_label`, `pickup_note` | `TEXT` | Snapshot so history never breaks |
| `ride_otp_hash` | `TEXT` | Hashed 4-digit start OTP (masked outside customer/SMS) |
| `payment_mode` | `VARCHAR(16)` | `CASH`, `UPI_ONLINE` |
| `payment_status` | `VARCHAR(24)` | `PENDING`, `AUTHORIZED`, `PAID`, `CASH_COLLECTED`, `REFUNDED`, `FAILED` |
| `estimated_fare_paise`, `final_fare_paise` | `BIGINT` | `NOT NULL` |
| `fare_breakdown_jsonb` | `JSONB` | Immutable snapshot of base/dist/wait/tax/discount |
| `cancel_reason_code`, `cancelled_by` | `VARCHAR` | Nullable |
| `assigned_at`, `arrived_at`, `started_at`, `completed_at`, `cancelled_at` | `TIMESTAMPTZ` | Lifecycle timestamps |
| `customer_rating`, `provider_rating` | `SMALLINT` | Check `1..5` |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` |

#### `food_orders` & `order_items` *(Phase 6)*
- `food_orders(id, order_code UNIQUE, customer_id FK, outlet_id FK, provider_id FK, zone_id FK, status, fulfillment_type ENUM('DELIVERY','SELF_PICKUP'), payment_mode, payment_status, subtotal_paise, packaging_paise, delivery_fee_paise, platform_fee_paise, tax_paise, discount_paise, total_paise, promised_prep_at, dispatch_after_at, accepted_at, picked_up_at, delivered_at, reject_reason_code, created_at)`.
- `order_items(id, food_order_id FK, menu_item_id FK, item_name_snapshot, qty INT, unit_price_paise BIGINT, options_snapshot_jsonb, line_total_paise BIGINT)`.

#### `delivery_jobs` *(Phase 6)*
- `delivery_jobs(id, job_code UNIQUE, customer_id FK, provider_id FK, zone_id FK, quote_id FK, status, parcel_category, weight_tier, prohibited_goods_accepted BOOL, recipient_name, recipient_phone_e164, pickup_point, drop_point, pickup_note, drop_note, delivery_otp_hash, pod_photo_key, failure_reason_code, fare_paise, payment_mode, payment_status, picked_up_at, delivered_at, returned_at, created_at)`.

#### `status_events` & `idempotency_keys`
- `status_events(id, entity_type, entity_id, from_status, to_status, actor_id, actor_role, reason_code, metadata_jsonb, created_at)` — append-only, indexed on `(entity_type, entity_id, created_at)`.
- `idempotency_keys(key_hash, scope_user_id, endpoint, request_hash, response_status, response_body_jsonb, expires_at)` — PK `(key_hash, scope_user_id, endpoint)`.

---

### 2.6 Dispatch & Tracking Group

- **`dispatch_offers`**: `id, booking_type, booking_id, provider_id FK, batch_no INT, eta_seconds INT, distance_m INT, offered_earnings_paise BIGINT, status` (`SENT`, `ACCEPTED`, `DECLINED`, `TIMED_OUT`, `SUPERSEDED`), `expires_at TIMESTAMPTZ, responded_at`.
  - **Partial Unique Index:** Enforce at most **one `ACCEPTED`** row per `(booking_type, booking_id)`.
- **`assignment_history`**: `id, booking_type, booking_id, provider_id FK, assignment_mode` (`AUTO`, `MANUAL_OPS`), `assigned_by_user_id FK, reason, created_at`.
- **`provider_location_events`**: **Monthly partitioned** time-series table `(provider_id, booking_id NULL, location GEOGRAPHY(POINT,4326), speed_mps, heading, accuracy_m, battery_pct, recorded_at TIMESTAMPTZ)`. Retention: **90 days** auto-drop unless copied to `incident_evidence`.

---

### 2.7 Finance & Double-Entry Immutable Ledger Group

#### `payments` & `payment_events`
- `payments(id, booking_type, booking_id, customer_id FK, method` (`CASH`, `UPI`, `CARD`, `NETBANKING`), `gateway_name, gateway_order_id UNIQUE, gateway_payment_id UNIQUE, amount_paise BIGINT, status` (`CREATED`, `AUTHORIZED`, `CAPTURED`, `FAILED`, `CASH_PENDING`, `CASH_COLLECTED`, `REFUNDED`, `PARTIALLY_REFUNDED`), `captured_at, created_at)`.
- `payment_events(id, payment_id FK, source` (`WEBHOOK`, `POLL`, `RECON`, `ADMIN`), `external_event_id UNIQUE, signature_valid BOOL, payload_jsonb, received_at)` — `external_event_id UNIQUE` enforces replay protection!

#### `ledger_accounts`
- `id, code UNIQUE, owner_type` (`PLATFORM`, `PROVIDER`, `MERCHANT`, `TAX_AUTHORITY`, `GATEWAY_ESCROW`, `CUSTOMER`), `owner_id UUID NULL, account_type` (`ASSET`, `LIABILITY`, `REVENUE`, `EXPENSE`), `name, currency` (`'INR'`).
- Standard seeded accounts: `PLATFORM_COMMISSION_REV`, `PLATFORM_DISCOUNT_EXP`, `GST_9_5_PAYABLE`, `GST_FEE_PAYABLE`, `TCS_0_5_PAYABLE`, `GATEWAY_CLEARING_ASSET`, `GATEWAY_FEE_EXP`, `REFUND_RESERVE`. Per-provider accounts: `PROVIDER_PAYABLE:{id}`, `PROVIDER_CASH_IN_HAND:{id}`.

#### `ledger_entries` (Append-Only — `UPDATE`/`DELETE` Blocked by Trigger)
| Column | Type | Notes |
|---|---|---|
| `id` | `UUID` | PK |
| `journal_id` | `UUID` | Groups balanced debit/credit rows (`SUM(debit) == SUM(credit)`) |
| `account_id` | `UUID` | FK -> `ledger_accounts(id)` |
| `direction` | `CHAR(2)` | `DR` or `CR` |
| `amount_paise` | `BIGINT` | `CHECK (amount_paise > 0)` |
| `entry_type` | `VARCHAR(32)` | `FARE_GROSS`, `COMMISSION`, `GST_9_5`, `GST_FEE`, `TCS`, `CASH_COLLECTED`, `INCENTIVE`, `REFUND`, `ADJUSTMENT`, `REVERSAL`, `PAYOUT`, `PENALTY` |
| `booking_type`, `booking_id` | `VARCHAR`, `UUID` | Source transaction link |
| `reverses_entry_id` | `UUID` | Nullable FK -> `ledger_entries(id)` |
| `created_by` | `UUID` | System or `FINANCE_ADMIN` user |
| `memo` | `TEXT` | Mandatory for manual adjustments |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT now()` |

#### `refunds`, `commission_records`, `settlements`, `reconciliation_runs`, `reconciliation_mismatches`
- `refunds(id, payment_id FK, amount_paise, reason, gateway_refund_id, status, initiated_by FK, approved_by FK, created_at, completed_at)`.
- `settlements(id, beneficiary_type, beneficiary_id, period_start, period_end, gross_paise, adjustments_paise, net_payout_paise, payout_method, external_ref, status` (`PENDING`, `PROCESSING`, `PAID`, `FAILED`, `ON_HOLD`), `paid_at)`.
- `reconciliation_runs(id, run_date DATE, source, total_records, matched_count, mismatch_count, status, created_at)`.
- `reconciliation_mismatches(id, run_id FK, ref_type, ref_id, expected_paise, actual_paise, status, resolved_by FK, resolution_note)`.

---

### 2.8 Operations, Safety & Audit Group

- **`support_tickets`**: `id, ticket_code UNIQUE, user_id FK, booking_type, booking_id, category, priority, status, assigned_to FK, sla_due_at, resolution_note, created_at, resolved_at`.
- **`incidents`**: `id, incident_code UNIQUE, reporter_id FK, booking_type, booking_id, type` (`SOS`, `ACCIDENT`, `HARASSMENT`, `FRAUD`, `PARCEL_LOSS`, `DISRUPTION`), `severity` (`LOW`, `MEDIUM`, `HIGH`, `CRITICAL`), `status` (`OPEN`, `ACKNOWLEDGED`, `ESCALATED`, `RESOLVED`, `CLOSED`), `last_location GEOGRAPHY, acknowledged_by FK, acknowledged_at, resolved_at`.
- **`incident_evidence`**: `id, incident_id FK, kind` (`GPS_SNAPSHOT`, `AUDIO`, `PHOTO`, `CHAT_EXPORT`, `CALL_LOG`), `storage_key` (isolated bucket), `sha256_hash`, `captured_at`.
- **`audit_logs`**: Append-only (`id, actor_id, actor_role, action, resource_type, resource_id, diff_jsonb, ip_inet, user_agent, created_at`). Retention: **≥ 3 years** (financial/safety), **≥ 180 days** (CERT-In operational logs).
- **`notification_logs`**: `id, user_id, channel` (`PUSH`, `SMS`, `WHATSAPP`, `CALL`), `template_code, dlt_template_id, provider_ref, status, error_code, created_at`.
- **`feature_flags`**: `key PK, enabled BOOL, zone_overrides_jsonb, description, updated_by, updated_at`. Seeded: `ride_enabled=true`, `food_enabled=false`, `parcel_enabled=false`, `bike_taxi_enabled=false`, `sos_enabled=false`, `upi_online_enabled=false` *(until PA approved)*.

---

## 3. Critical Indexes & Constraints Summary

1. **Spatial (GiST):** `service_zones.boundary`, `landmarks.location`, `providers.last_location`, `outlets.location`.
2. **Lookup / Composite B-Tree:** `ride_bookings(status, zone_id, created_at DESC)`, `ride_bookings(customer_id, created_at DESC)`, `ride_bookings(provider_id, status)`, `dispatch_offers(provider_id, status, expires_at)`, `ledger_entries(account_id, created_at DESC)`, `ledger_entries(booking_type, booking_id)`.
3. **Full-Text Search (GIN):** `landmarks.search_tsv` + `pg_trgm` trigram index on `landmarks.primary_name` for typo-tolerant Imphal landmark queries.
4. **Integrity Trigger:** `prevent_mutation_on_immutable_tables()` attached to `ledger_entries`, `status_events`, `audit_logs`, `consent_records`.
