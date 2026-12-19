-- Manipur Super-App — Production PostgreSQL 16 + PostGIS Baseline Migration
-- Mirrors docs/03_DATABASE_ERD_AND_DATA_DICTIONARY.md
-- Money rule: ALL currency stored as BIGINT in integer paise.

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Immutability guard for append-only audit / ledger / consent / status tables
CREATE OR REPLACE FUNCTION prevent_mutation_on_immutable_tables()
RETURNS TRIGGER AS $$
BEGIN
  RAISE EXCEPTION 'Table % is immutable: % is forbidden. Use reversal/adjustment entries.', TG_TABLE_NAME, TG_OP;
END;
$$ LANGUAGE plpgsql;

-- 1. Identity & DPDP
CREATE TABLE IF NOT EXISTS users (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  phone_e164        VARCHAR(16) UNIQUE,
  full_name         VARCHAR(120),
  email             VARCHAR(180) UNIQUE,
  preferred_locale  VARCHAR(16) NOT NULL DEFAULT 'en',
  is_adult_declared BOOLEAN NOT NULL DEFAULT FALSE,
  status            VARCHAR(24) NOT NULL DEFAULT 'ACTIVE'
                    CHECK (status IN ('ACTIVE','SUSPENDED','DELETED_ANONYMIZED')),
  mfa_enabled       BOOLEAN NOT NULL DEFAULT FALSE,
  mfa_totp_secret   TEXT,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS roles (
  id          SMALLSERIAL PRIMARY KEY,
  code        VARCHAR(32) UNIQUE NOT NULL,
  description TEXT
);

INSERT INTO roles (code, description) VALUES
  ('CUSTOMER', 'End user'),
  ('PROVIDER', 'Driver / delivery partner'),
  ('MERCHANT_OWNER', 'Restaurant / shop owner'),
  ('MERCHANT_STAFF', 'Outlet operator'),
  ('OPS_AGENT', 'Control-room & manual dispatch'),
  ('ONBOARDING_AGENT', 'Field verification staff'),
  ('SUPPORT_AGENT', 'Customer support (no ledger writes)'),
  ('SAFETY_OFFICER', 'SOS & incident evidence'),
  ('FINANCE_ADMIN', 'Ledger, refunds & settlements'),
  ('SUPER_ADMIN', 'System admin & zone controls')
ON CONFLICT (code) DO NOTHING;

CREATE TABLE IF NOT EXISTS user_roles (
  user_id     UUID NOT NULL REFERENCES users(id),
  role_id     SMALLINT NOT NULL REFERENCES roles(id),
  assigned_by UUID REFERENCES users(id),
  assigned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, role_id)
);

CREATE TABLE IF NOT EXISTS consent_records (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        UUID NOT NULL REFERENCES users(id),
  purpose_code   VARCHAR(40) NOT NULL,
  notice_version VARCHAR(24) NOT NULL,
  locale         VARCHAR(16) NOT NULL,
  granted        BOOLEAN NOT NULL,
  ip_inet        INET,
  recorded_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

DROP TRIGGER IF EXISTS trg_consent_immutable ON consent_records;
CREATE TRIGGER trg_consent_immutable
BEFORE UPDATE OR DELETE ON consent_records
FOR EACH ROW EXECUTE FUNCTION prevent_mutation_on_immutable_tables();

-- 2. Service Zones & Landmarks
CREATE TABLE IF NOT EXISTS service_zones (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code                VARCHAR(32) UNIQUE NOT NULL,
  name                VARCHAR(120) NOT NULL,
  district            VARCHAR(80) NOT NULL,
  boundary            GEOGRAPHY(MULTIPOLYGON, 4326),
  status              VARCHAR(16) NOT NULL DEFAULT 'ACTIVE'
                      CHECK (status IN ('ACTIVE','PAUSED','PLANNED')),
  pause_message_jsonb JSONB NOT NULL DEFAULT '{}'::jsonb,
  enabled_services    TEXT[] NOT NULL DEFAULT ARRAY['RIDE'],
  enabled_vehicles    TEXT[] NOT NULL DEFAULT ARRAY['AUTO','E_RICKSHAW','HATCHBACK','SEDAN'],
  max_cash_owed_paise BIGINT NOT NULL DEFAULT 100000,
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_service_zones_boundary ON service_zones USING GIST (boundary);

CREATE TABLE IF NOT EXISTS landmarks (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  zone_id             UUID NOT NULL REFERENCES service_zones(id),
  district            VARCHAR(80) NOT NULL,
  locality            VARCHAR(120) NOT NULL,
  primary_name        VARCHAR(160) NOT NULL,
  localized_names     JSONB NOT NULL DEFAULT '{}'::jsonb,
  alt_spellings       TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  pickup_instructions JSONB NOT NULL DEFAULT '{}'::jsonb,
  location            GEOGRAPHY(POINT, 4326) NOT NULL,
  category            VARCHAR(32) NOT NULL,
  is_verified         BOOLEAN NOT NULL DEFAULT FALSE,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_landmarks_location ON landmarks USING GIST (location);
CREATE INDEX IF NOT EXISTS idx_landmarks_name_trgm ON landmarks USING GIN (primary_name gin_trgm_ops);

-- 3. Providers & Vehicles
CREATE TABLE IF NOT EXISTS providers (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id             UUID UNIQUE NOT NULL REFERENCES users(id),
  provider_code       VARCHAR(24) UNIQUE NOT NULL,
  verification_status VARCHAR(24) NOT NULL DEFAULT 'DRAFT',
  is_online           BOOLEAN NOT NULL DEFAULT FALSE,
  current_status      VARCHAR(24) NOT NULL DEFAULT 'OFFLINE',
  last_location       GEOGRAPHY(POINT, 4326),
  last_location_at    TIMESTAMPTZ,
  cash_owed_paise     BIGINT NOT NULL DEFAULT 0,
  rating_avg          NUMERIC(3,2) NOT NULL DEFAULT 5.00,
  rating_count        INT NOT NULL DEFAULT 0,
  home_zone_id        UUID REFERENCES service_zones(id),
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_providers_loc ON providers USING GIST (last_location);

-- 4. Pricing & Fare Rules (MVAG 2025 multiplier clamp 0.5x - 2.0x)
CREATE TABLE IF NOT EXISTS fare_rules (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  zone_id              UUID NOT NULL REFERENCES service_zones(id),
  service_type         VARCHAR(16) NOT NULL DEFAULT 'RIDE',
  vehicle_category     VARCHAR(24) NOT NULL,
  base_fare_paise      BIGINT NOT NULL,
  base_distance_m      INT NOT NULL DEFAULT 2000,
  per_km_paise         BIGINT NOT NULL,
  per_min_wait_paise   BIGINT NOT NULL DEFAULT 200,
  free_wait_min        INT NOT NULL DEFAULT 3,
  min_fare_paise       BIGINT NOT NULL,
  commission_bps       INT NOT NULL CHECK (commission_bps BETWEEN 0 AND 2000),
  gst_9_5_bps          INT NOT NULL DEFAULT 500,
  cancel_fee_bps       INT NOT NULL DEFAULT 1000,
  cancel_fee_cap_paise BIGINT NOT NULL DEFAULT 10000,
  min_multiplier       NUMERIC(3,2) NOT NULL DEFAULT 0.50 CHECK (min_multiplier >= 0.50),
  max_multiplier       NUMERIC(3,2) NOT NULL DEFAULT 2.00 CHECK (max_multiplier <= 2.00),
  is_active            BOOLEAN NOT NULL DEFAULT TRUE,
  effective_from       TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 5. Double-Entry Immutable Financial Ledger
CREATE TABLE IF NOT EXISTS ledger_accounts (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code         VARCHAR(80) UNIQUE NOT NULL,
  owner_type   VARCHAR(24) NOT NULL,
  owner_id     UUID,
  account_type VARCHAR(16) NOT NULL CHECK (account_type IN ('ASSET','LIABILITY','REVENUE','EXPENSE')),
  name         VARCHAR(160) NOT NULL,
  currency     CHAR(3) NOT NULL DEFAULT 'INR'
);

CREATE TABLE IF NOT EXISTS ledger_entries (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  journal_id        UUID NOT NULL,
  account_id        UUID NOT NULL REFERENCES ledger_accounts(id),
  direction         CHAR(2) NOT NULL CHECK (direction IN ('DR','CR')),
  amount_paise      BIGINT NOT NULL CHECK (amount_paise > 0),
  entry_type        VARCHAR(32) NOT NULL,
  booking_type      VARCHAR(24),
  booking_id        UUID,
  reverses_entry_id UUID REFERENCES ledger_entries(id),
  created_by        UUID,
  memo              TEXT,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_ledger_account_time ON ledger_entries (account_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_ledger_booking ON ledger_entries (booking_type, booking_id);

DROP TRIGGER IF EXISTS trg_ledger_immutable ON ledger_entries;
CREATE TRIGGER trg_ledger_immutable
BEFORE UPDATE OR DELETE ON ledger_entries
FOR EACH ROW EXECUTE FUNCTION prevent_mutation_on_immutable_tables();

-- 6. Idempotency & Audit
CREATE TABLE IF NOT EXISTS idempotency_keys (
  key_hash            VARCHAR(64) NOT NULL,
  scope_user_id       UUID NOT NULL,
  endpoint            VARCHAR(160) NOT NULL,
  request_hash        VARCHAR(64) NOT NULL,
  response_status     INT NOT NULL,
  response_body_jsonb JSONB NOT NULL,
  expires_at          TIMESTAMPTZ NOT NULL,
  PRIMARY KEY (key_hash, scope_user_id, endpoint)
);

CREATE TABLE IF NOT EXISTS audit_logs (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id      UUID,
  actor_role    VARCHAR(32),
  action        VARCHAR(80) NOT NULL,
  resource_type VARCHAR(40) NOT NULL,
  resource_id   TEXT,
  diff_jsonb    JSONB,
  ip_inet       INET,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

DROP TRIGGER IF EXISTS trg_audit_immutable ON audit_logs;
CREATE TRIGGER trg_audit_immutable
BEFORE UPDATE OR DELETE ON audit_logs
FOR EACH ROW EXECUTE FUNCTION prevent_mutation_on_immutable_tables();

-- 7. Feature Flags (Safe Pilot Defaults)
CREATE TABLE IF NOT EXISTS feature_flags (
  key                  VARCHAR(64) PRIMARY KEY,
  enabled              BOOLEAN NOT NULL DEFAULT FALSE,
  zone_overrides_jsonb JSONB NOT NULL DEFAULT '{}'::jsonb,
  description          TEXT,
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO feature_flags (key, enabled, description) VALUES
  ('ride_enabled', true, 'Phase 1 Ride-Hailing'),
  ('food_enabled', false, 'Phase 6 Food Ordering (requires FSSAI Central License)'),
  ('parcel_enabled', false, 'Phase 6 Parcel Delivery'),
  ('bike_taxi_enabled', false, 'Requires written Manipur Transport confirmation'),
  ('sos_enabled', false, 'Enable only after staffed escalation drill passes'),
  ('upi_online_enabled', false, 'Enable after authorized PA KYB/underwriting clears')
ON CONFLICT (key) DO NOTHING;
