"""
SQLite storage layer for local PC testing — mirrors PostgreSQL schema rules:
- Integer paise only for all money
- Append-only triggers on ledger_entries, audit_logs, consent_records, status_events
- Atomic BEGIN IMMEDIATE transactions for dispatch & ledger posting
"""

import hashlib
import hmac
import json
import secrets
import sqlite3
import uuid
from datetime import datetime, timezone
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
DATA_DIR = BASE_DIR / "data"
DB_PATH = DATA_DIR / "manipur_dev.db"


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def new_id() -> str:
    return str(uuid.uuid4())


def get_conn() -> sqlite3.Connection:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(DB_PATH), timeout=10.0, isolation_level=None)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON;")
    conn.execute("PRAGMA journal_mode = WAL;")
    return conn


SCHEMA_SQL = """
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  phone_e164 TEXT UNIQUE NOT NULL,
  full_name TEXT,
  role TEXT NOT NULL DEFAULT 'CUSTOMER',
  preferred_locale TEXT NOT NULL DEFAULT 'en',
  is_adult_declared INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS consent_records (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  purpose_code TEXT NOT NULL,
  notice_version TEXT NOT NULL,
  locale TEXT NOT NULL,
  granted INTEGER NOT NULL,
  recorded_at TEXT NOT NULL
);

CREATE TRIGGER IF NOT EXISTS trg_consent_no_update
BEFORE UPDATE ON consent_records
BEGIN SELECT RAISE(ABORT, 'consent_records is immutable'); END;
CREATE TRIGGER IF NOT EXISTS trg_consent_no_delete
BEFORE DELETE ON consent_records
BEGIN SELECT RAISE(ABORT, 'consent_records is immutable'); END;

CREATE TABLE IF NOT EXISTS service_zones (
  code TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  district TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('ACTIVE','PAUSED','PLANNED')),
  pause_message_en TEXT DEFAULT '',
  pause_message_mni TEXT DEFAULT '',
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS landmarks (
  id TEXT PRIMARY KEY,
  zone_code TEXT NOT NULL REFERENCES service_zones(code),
  locality TEXT NOT NULL,
  primary_name TEXT NOT NULL,
  name_mni TEXT NOT NULL,
  alt_spellings TEXT NOT NULL DEFAULT '[]',
  pickup_tip TEXT NOT NULL DEFAULT '',
  lat REAL NOT NULL,
  lng REAL NOT NULL,
  category TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS providers (
  id TEXT PRIMARY KEY,
  user_id TEXT UNIQUE NOT NULL REFERENCES users(id),
  provider_code TEXT UNIQUE NOT NULL,
  full_name TEXT NOT NULL,
  phone_e164 TEXT NOT NULL,
  vehicle_category TEXT NOT NULL,
  plate_number TEXT UNIQUE NOT NULL,
  vehicle_model TEXT NOT NULL,
  verification_status TEXT NOT NULL DEFAULT 'APPROVED',
  is_online INTEGER NOT NULL DEFAULT 1,
  current_status TEXT NOT NULL DEFAULT 'IDLE',
  lat REAL NOT NULL,
  lng REAL NOT NULL,
  cash_owed_paise INTEGER NOT NULL DEFAULT 0,
  rating_avg REAL NOT NULL DEFAULT 4.9,
  zone_code TEXT NOT NULL REFERENCES service_zones(code),
  provider_type TEXT NOT NULL DEFAULT 'DRIVER'
);

CREATE TABLE IF NOT EXISTS fare_quotes (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  zone_code TEXT NOT NULL,
  vehicle_category TEXT NOT NULL,
  pickup_label TEXT NOT NULL,
  drop_label TEXT NOT NULL,
  pickup_lat REAL NOT NULL,
  pickup_lng REAL NOT NULL,
  drop_lat REAL NOT NULL,
  drop_lng REAL NOT NULL,
  distance_m INTEGER NOT NULL,
  multiplier REAL NOT NULL,
  total_paise INTEGER NOT NULL,
  breakdown_json TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  consumed_at TEXT
);

CREATE TABLE IF NOT EXISTS ride_bookings (
  id TEXT PRIMARY KEY,
  booking_code TEXT UNIQUE NOT NULL,
  customer_id TEXT NOT NULL,
  provider_id TEXT,
  zone_code TEXT NOT NULL,
  quote_id TEXT NOT NULL,
  source TEXT NOT NULL DEFAULT 'APP',
  status TEXT NOT NULL,
  vehicle_category TEXT NOT NULL,
  pickup_label TEXT NOT NULL,
  drop_label TEXT NOT NULL,
  pickup_note TEXT NOT NULL DEFAULT '',
  pickup_lat REAL NOT NULL,
  pickup_lng REAL NOT NULL,
  drop_lat REAL NOT NULL,
  drop_lng REAL NOT NULL,
  distance_m INTEGER NOT NULL,
  ride_otp TEXT NOT NULL,
  payment_mode TEXT NOT NULL,
  payment_status TEXT NOT NULL DEFAULT 'PENDING',
  estimated_fare_paise INTEGER NOT NULL,
  final_fare_paise INTEGER NOT NULL,
  fare_breakdown_json TEXT NOT NULL,
  cancel_reason_code TEXT,
  customer_rating INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS dispatch_offers (
  id TEXT PRIMARY KEY,
  booking_id TEXT NOT NULL REFERENCES ride_bookings(id),
  provider_id TEXT NOT NULL REFERENCES providers(id),
  status TEXT NOT NULL CHECK (status IN ('SENT','ACCEPTED','DECLINED','TIMED_OUT','SUPERSEDED')),
  offered_earnings_paise INTEGER NOT NULL,
  expires_at TEXT NOT NULL,
  created_at TEXT NOT NULL,
  responded_at TEXT
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_one_accepted_offer_per_ride
ON dispatch_offers(booking_id) WHERE status = 'ACCEPTED';

CREATE TABLE IF NOT EXISTS idempotency_keys (
  idem_key TEXT NOT NULL,
  scope_user_id TEXT NOT NULL,
  endpoint TEXT NOT NULL,
  request_hash TEXT NOT NULL,
  response_status INTEGER NOT NULL,
  response_body_json TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (idem_key, scope_user_id, endpoint)
);

CREATE TABLE IF NOT EXISTS ledger_accounts (
  code TEXT PRIMARY KEY,
  owner_type TEXT NOT NULL,
  account_type TEXT NOT NULL,
  name TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS ledger_entries (
  id TEXT PRIMARY KEY,
  journal_id TEXT NOT NULL,
  account_code TEXT NOT NULL REFERENCES ledger_accounts(code),
  direction TEXT NOT NULL CHECK (direction IN ('DR','CR')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  entry_type TEXT NOT NULL,
  booking_id TEXT,
  memo TEXT DEFAULT '',
  created_by TEXT,
  created_at TEXT NOT NULL
);

CREATE TRIGGER IF NOT EXISTS trg_ledger_no_update
BEFORE UPDATE ON ledger_entries
BEGIN SELECT RAISE(ABORT, 'ledger_entries is immutable'); END;
CREATE TRIGGER IF NOT EXISTS trg_ledger_no_delete
BEFORE DELETE ON ledger_entries
BEGIN SELECT RAISE(ABORT, 'ledger_entries is immutable'); END;

CREATE TABLE IF NOT EXISTS status_events (
  id TEXT PRIMARY KEY,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  from_status TEXT,
  to_status TEXT NOT NULL,
  actor_id TEXT,
  reason_code TEXT,
  created_at TEXT NOT NULL
);

CREATE TRIGGER IF NOT EXISTS trg_status_no_update
BEFORE UPDATE ON status_events
BEGIN SELECT RAISE(ABORT, 'status_events is immutable'); END;
CREATE TRIGGER IF NOT EXISTS trg_status_no_delete
BEFORE DELETE ON status_events
BEGIN SELECT RAISE(ABORT, 'status_events is immutable'); END;

CREATE TABLE IF NOT EXISTS audit_logs (
  id TEXT PRIMARY KEY,
  actor_id TEXT,
  actor_role TEXT,
  action TEXT NOT NULL,
  resource_type TEXT NOT NULL,
  resource_id TEXT,
  diff_json TEXT,
  created_at TEXT NOT NULL
);

CREATE TRIGGER IF NOT EXISTS trg_audit_no_update
BEFORE UPDATE ON audit_logs
BEGIN SELECT RAISE(ABORT, 'audit_logs is immutable'); END;
CREATE TRIGGER IF NOT EXISTS trg_audit_no_delete
BEFORE DELETE ON audit_logs
BEGIN SELECT RAISE(ABORT, 'audit_logs is immutable'); END;

CREATE TABLE IF NOT EXISTS feature_flags (
  key TEXT PRIMARY KEY,
  enabled INTEGER NOT NULL DEFAULT 0,
  description TEXT DEFAULT '',
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS incidents (
  id TEXT PRIMARY KEY,
  booking_id TEXT,
  reporter_id TEXT,
  type TEXT NOT NULL,
  severity TEXT NOT NULL,
  status TEXT NOT NULL,
  note TEXT DEFAULT '',
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS support_tickets (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  booking_id TEXT,
  category TEXT NOT NULL DEFAULT 'GENERAL',
  subject TEXT NOT NULL,
  message TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'OPEN',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS data_requests (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  request_type TEXT NOT NULL CHECK (request_type IN ('ACCESS','CORRECT','DELETE','GRIEVANCE')),
  details TEXT DEFAULT '',
  status TEXT NOT NULL DEFAULT 'SUBMITTED',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS trip_shares (
  token TEXT PRIMARY KEY,
  booking_id TEXT NOT NULL,
  created_by TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS provider_documents (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL REFERENCES providers(id),
  doc_type TEXT NOT NULL,
  storage_key TEXT NOT NULL,
  expires_at TEXT,
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','APPROVED','REJECTED')),
  reviewer_id TEXT,
  review_note TEXT DEFAULT '',
  reviewed_at TEXT,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS payment_orders (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  purpose TEXT NOT NULL CHECK (purpose IN ('RIDE_FARE','CASH_SETTLEMENT')),
  reference_id TEXT,
  gateway TEXT NOT NULL DEFAULT 'UNCONFIGURED',
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  status TEXT NOT NULL DEFAULT 'CREATED' CHECK (status IN ('CREATED','PENDING','PAID','FAILED','REFUNDED')),
  external_order_id TEXT,
  external_payment_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS webhook_events (
  external_event_id TEXT PRIMARY KEY,
  gateway TEXT NOT NULL,
  payload_json TEXT NOT NULL,
  processed_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS otp_challenges (
  id TEXT PRIMARY KEY,
  phone_e164 TEXT NOT NULL,
  otp_hash TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  consumed_at TEXT,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS outlets (
  id TEXT PRIMARY KEY,
  owner_user_id TEXT NOT NULL,
  name TEXT NOT NULL,
  cuisine TEXT DEFAULT '',
  description TEXT DEFAULT '',
  address_text TEXT DEFAULT '',
  lat REAL NOT NULL DEFAULT 24.8074,
  lng REAL NOT NULL DEFAULT 93.9410,
  zone_code TEXT NOT NULL DEFAULT 'IMPHAL_CORE',
  fssai_number TEXT DEFAULT '',
  fssai_expires_at TEXT,
  fssai_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (fssai_status IN ('PENDING','APPROVED','REJECTED')),
  is_open INTEGER NOT NULL DEFAULT 1,
  open_time TEXT NOT NULL DEFAULT '09:00',
  close_time TEXT NOT NULL DEFAULT '21:30',
  default_prep_minutes INTEGER NOT NULL DEFAULT 20,
  packaging_paise INTEGER NOT NULL DEFAULT 1000,
  status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','LIVE','SUSPENDED')),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS menu_items (
  id TEXT PRIMARY KEY,
  outlet_id TEXT NOT NULL REFERENCES outlets(id),
  category TEXT NOT NULL DEFAULT 'Main Course',
  name TEXT NOT NULL,
  description TEXT DEFAULT '',
  price_paise INTEGER NOT NULL,
  is_veg INTEGER NOT NULL DEFAULT 0,
  in_stock INTEGER NOT NULL DEFAULT 1,
  prep_minutes INTEGER NOT NULL DEFAULT 15,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS food_orders (
  id TEXT PRIMARY KEY,
  order_code TEXT UNIQUE NOT NULL,
  customer_id TEXT NOT NULL,
  outlet_id TEXT NOT NULL REFERENCES outlets(id),
  provider_id TEXT,
  zone_code TEXT NOT NULL DEFAULT 'IMPHAL_CORE',
  status TEXT NOT NULL,
  delivery_label TEXT NOT NULL,
  delivery_lat REAL NOT NULL,
  delivery_lng REAL NOT NULL,
  delivery_note TEXT DEFAULT '',
  payment_mode TEXT NOT NULL DEFAULT 'CASH',
  payment_status TEXT NOT NULL DEFAULT 'PENDING',
  subtotal_paise INTEGER NOT NULL,
  packaging_paise INTEGER NOT NULL,
  delivery_fee_paise INTEGER NOT NULL,
  gst_paise INTEGER NOT NULL,
  commission_paise INTEGER NOT NULL,
  merchant_net_paise INTEGER NOT NULL,
  driver_earnings_paise INTEGER NOT NULL,
  total_paise INTEGER NOT NULL,
  estimated_prep_min INTEGER NOT NULL DEFAULT 20,
  confirmed_prep_min INTEGER,
  promised_prep_at TEXT,
  dispatch_after_at TEXT,
  pickup_otp TEXT NOT NULL,
  reject_reason TEXT DEFAULT '',
  accepted_at TEXT,
  ready_at TEXT,
  picked_up_at TEXT,
  delivered_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS food_order_items (
  id TEXT PRIMARY KEY,
  food_order_id TEXT NOT NULL REFERENCES food_orders(id),
  menu_item_id TEXT NOT NULL,
  item_name_snapshot TEXT NOT NULL,
  qty INTEGER NOT NULL,
  unit_price_paise INTEGER NOT NULL,
  prep_minutes_snapshot INTEGER NOT NULL,
  line_total_paise INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS food_delivery_offers (
  id TEXT PRIMARY KEY,
  food_order_id TEXT NOT NULL REFERENCES food_orders(id),
  provider_id TEXT NOT NULL REFERENCES providers(id),
  status TEXT NOT NULL CHECK (status IN ('SENT','ACCEPTED','DECLINED','EXPIRED','CANCELLED')),
  offered_earnings_paise INTEGER NOT NULL,
  expires_at TEXT NOT NULL,
  responded_at TEXT,
  created_at TEXT NOT NULL
);
"""

def hash_password(password: str, salt: str | None = None) -> str:
    salt = salt or secrets.token_hex(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("utf-8"), 100000).hex()
    return f"pbkdf2_sha256${salt}${digest}"


def verify_password(password: str, stored: str | None) -> bool:
    if not stored or not stored.startswith("pbkdf2_sha256$"):
        return False
    parts = stored.split("$")
    if len(parts) != 3:
        return False
    _, salt, expected = parts
    computed = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("utf-8"), 100000).hex()
    return hmac.compare_digest(computed, expected)


MIGRATION_VERSION = 11
_MIGRATED_DBS: dict[str, int] = {}


def ensure_default_credentials(conn: sqlite3.Connection) -> None:
    now = utc_now_iso()
    accounts = [
        ("usr-cred-admin", "admin", "admin", "admin", "Admin", "SUPER_ADMIN"),
        ("usr-cred-provider", "provider1", "provider1", "provider1", "Provider 1 (Delivery)", "PROVIDER"),
        ("usr-cred-customer", "customer", "customer", "customer", "Customer", "CUSTOMER"),
    ]
    for uid, phone_key, username, password, full_name, role in accounts:
        row = conn.execute("SELECT id, password_hash FROM users WHERE username=? OR id=?", (username, uid)).fetchone()
        if not row:
            conn.execute(
                """INSERT INTO users (id, phone_e164, username, password_hash, full_name, role, is_adult_declared, created_at)
                   VALUES (?, ?, ?, ?, ?, ?, 1, ?)""",
                (uid, phone_key, username, hash_password(password), full_name, role, now),
            )
        elif not row["password_hash"]:
            conn.execute(
                "UPDATE users SET username=?, password_hash=?, role=? WHERE id=?",
                (username, hash_password(password), role, row["id"]),
            )

    # Ensure the 'provider1' delivery login has a linked APPROVED provider profile & ledger accounts
    prov_user = conn.execute("SELECT id, full_name, phone_e164 FROM users WHERE username='provider1' OR id='usr-cred-provider'").fetchone()
    has_zone = conn.execute("SELECT 1 FROM service_zones WHERE code='IMPHAL_CORE'").fetchone()
    if prov_user and has_zone:
        pid = "drv-provider"
        if not conn.execute("SELECT 1 FROM providers WHERE user_id=?", (prov_user["id"],)).fetchone():
            conn.execute(
                """INSERT INTO providers
                   (id, user_id, provider_code, full_name, phone_e164, vehicle_category, plate_number, vehicle_model, verification_status, is_online, current_status, lat, lng, zone_code)
                   VALUES (?, ?, 'IMP-DRV-001', ?, ?, 'AUTO', 'PROVIDER-01', 'Auto', 'APPROVED', 1, 'IDLE', 24.8074, 93.9410, 'IMPHAL_CORE')""",
                (pid, prov_user["id"], prov_user["full_name"] or "Provider", prov_user["phone_e164"]),
            )
        conn.execute(
            "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, 'PROVIDER', 'LIABILITY', ?)",
            (f"PROVIDER_PAYABLE:{pid}", "Earnings Payable — Provider"),
        )
        conn.execute(
            "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, 'PROVIDER', 'ASSET', ?)",
            (f"PROVIDER_CASH_IN_HAND:{pid}", "Cash Collected by — Provider"),
        )


def ensure_migrations(conn: sqlite3.Connection) -> None:
    key = str(DB_PATH)
    if _MIGRATED_DBS.get(key) == MIGRATION_VERSION:
        return
    conn.executescript("""
      CREATE TABLE IF NOT EXISTS support_tickets (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        booking_id TEXT,
        category TEXT NOT NULL DEFAULT 'GENERAL',
        subject TEXT NOT NULL,
        message TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'OPEN',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS data_requests (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        request_type TEXT NOT NULL CHECK (request_type IN ('ACCESS','CORRECT','DELETE','GRIEVANCE')),
        details TEXT DEFAULT '',
        status TEXT NOT NULL DEFAULT 'SUBMITTED',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS trip_shares (
        token TEXT PRIMARY KEY,
        booking_id TEXT NOT NULL,
        created_by TEXT NOT NULL,
        expires_at TEXT NOT NULL,
        created_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS provider_documents (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL REFERENCES providers(id),
        doc_type TEXT NOT NULL,
        storage_key TEXT NOT NULL,
        expires_at TEXT,
        status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','APPROVED','REJECTED')),
        reviewer_id TEXT,
        review_note TEXT DEFAULT '',
        reviewed_at TEXT,
        created_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS payment_orders (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        purpose TEXT NOT NULL CHECK (purpose IN ('RIDE_FARE','CASH_SETTLEMENT')),
        reference_id TEXT,
        gateway TEXT NOT NULL DEFAULT 'UNCONFIGURED',
        amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
        status TEXT NOT NULL DEFAULT 'CREATED' CHECK (status IN ('CREATED','PENDING','PAID','FAILED','REFUNDED')),
        external_order_id TEXT,
        external_payment_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS webhook_events (
        external_event_id TEXT PRIMARY KEY,
        gateway TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        processed_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS otp_challenges (
        id TEXT PRIMARY KEY,
        phone_e164 TEXT NOT NULL,
        otp_hash TEXT NOT NULL,
        expires_at TEXT NOT NULL,
        consumed_at TEXT,
        created_at TEXT NOT NULL
      );
    """)
    def add_col_if_missing(table: str, col: str, col_def: str) -> None:
        cols = {r[1] for r in conn.execute(f"PRAGMA table_info({table})").fetchall()}
        if col not in cols:
            conn.execute(f"ALTER TABLE {table} ADD COLUMN {col} {col_def}")

    add_col_if_missing("providers", "last_location_at", "TEXT")
    add_col_if_missing("providers", "provider_type", "TEXT NOT NULL DEFAULT 'DRIVER'")
    add_col_if_missing("ride_bookings", "rating_tags_json", "TEXT DEFAULT '[]'")
    add_col_if_missing("ride_bookings", "cash_collected_paise", "INTEGER")
    add_col_if_missing("incidents", "acked_by", "TEXT")
    add_col_if_missing("incidents", "acked_at", "TEXT")
    add_col_if_missing("data_requests", "resolution_note", "TEXT DEFAULT ''")
    add_col_if_missing("data_requests", "resolved_by", "TEXT")
    add_col_if_missing("data_requests", "resolved_at", "TEXT")
    add_col_if_missing("users", "username", "TEXT")
    add_col_if_missing("users", "password_hash", "TEXT")
    add_col_if_missing("outlets", "open_time", "TEXT NOT NULL DEFAULT '09:00'")
    add_col_if_missing("outlets", "close_time", "TEXT NOT NULL DEFAULT '21:30'")
    conn.execute("CREATE UNIQUE INDEX IF NOT EXISTS idx_users_username ON users(username) WHERE username IS NOT NULL")
    conn.executescript("""
      CREATE TABLE IF NOT EXISTS geo_cache (
        cache_key TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS outlets (
        id TEXT PRIMARY KEY,
        owner_user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        cuisine TEXT DEFAULT '',
        description TEXT DEFAULT '',
        address_text TEXT DEFAULT '',
        lat REAL NOT NULL DEFAULT 24.8074,
        lng REAL NOT NULL DEFAULT 93.9410,
        zone_code TEXT NOT NULL DEFAULT 'IMPHAL_CORE',
        fssai_number TEXT DEFAULT '',
        fssai_expires_at TEXT,
        fssai_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (fssai_status IN ('PENDING','APPROVED','REJECTED')),
        is_open INTEGER NOT NULL DEFAULT 1,
        default_prep_minutes INTEGER NOT NULL DEFAULT 20,
        packaging_paise INTEGER NOT NULL DEFAULT 1000,
        status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','LIVE','SUSPENDED')),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS menu_items (
        id TEXT PRIMARY KEY,
        outlet_id TEXT NOT NULL REFERENCES outlets(id),
        category TEXT NOT NULL DEFAULT 'Main Course',
        name TEXT NOT NULL,
        description TEXT DEFAULT '',
        price_paise INTEGER NOT NULL,
        is_veg INTEGER NOT NULL DEFAULT 0,
        in_stock INTEGER NOT NULL DEFAULT 1,
        prep_minutes INTEGER NOT NULL DEFAULT 15,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS food_orders (
        id TEXT PRIMARY KEY,
        order_code TEXT UNIQUE NOT NULL,
        customer_id TEXT NOT NULL,
        outlet_id TEXT NOT NULL REFERENCES outlets(id),
        provider_id TEXT,
        zone_code TEXT NOT NULL DEFAULT 'IMPHAL_CORE',
        status TEXT NOT NULL,
        delivery_label TEXT NOT NULL,
        delivery_lat REAL NOT NULL,
        delivery_lng REAL NOT NULL,
        delivery_note TEXT DEFAULT '',
        payment_mode TEXT NOT NULL DEFAULT 'CASH',
        payment_status TEXT NOT NULL DEFAULT 'PENDING',
        subtotal_paise INTEGER NOT NULL,
        packaging_paise INTEGER NOT NULL,
        delivery_fee_paise INTEGER NOT NULL,
        gst_paise INTEGER NOT NULL,
        commission_paise INTEGER NOT NULL,
        merchant_net_paise INTEGER NOT NULL,
        driver_earnings_paise INTEGER NOT NULL,
        total_paise INTEGER NOT NULL,
        estimated_prep_min INTEGER NOT NULL DEFAULT 20,
        confirmed_prep_min INTEGER,
        promised_prep_at TEXT,
        dispatch_after_at TEXT,
        pickup_otp TEXT NOT NULL,
        reject_reason TEXT DEFAULT '',
        accepted_at TEXT,
        ready_at TEXT,
        picked_up_at TEXT,
        delivered_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS food_order_items (
        id TEXT PRIMARY KEY,
        food_order_id TEXT NOT NULL REFERENCES food_orders(id),
        menu_item_id TEXT NOT NULL,
        item_name_snapshot TEXT NOT NULL,
        qty INTEGER NOT NULL,
        unit_price_paise INTEGER NOT NULL,
        prep_minutes_snapshot INTEGER NOT NULL,
        line_total_paise INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS food_delivery_offers (
        id TEXT PRIMARY KEY,
        food_order_id TEXT NOT NULL REFERENCES food_orders(id),
        provider_id TEXT NOT NULL REFERENCES providers(id),
        status TEXT NOT NULL CHECK (status IN ('SENT','ACCEPTED','DECLINED','EXPIRED','CANCELLED')),
        offered_earnings_paise INTEGER NOT NULL,
        expires_at TEXT NOT NULL,
        responded_at TEXT,
        created_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS parcel_orders (
        id TEXT PRIMARY KEY,
        order_code TEXT UNIQUE NOT NULL,
        customer_id TEXT NOT NULL,
        provider_id TEXT,
        zone_code TEXT NOT NULL DEFAULT 'IMPHAL_CORE',
        status TEXT NOT NULL,
        pickup_label TEXT NOT NULL,
        pickup_lat REAL NOT NULL,
        pickup_lng REAL NOT NULL,
        sender_name TEXT NOT NULL DEFAULT '',
        sender_phone TEXT NOT NULL DEFAULT '',
        pickup_note TEXT DEFAULT '',
        drop_label TEXT NOT NULL,
        drop_lat REAL NOT NULL,
        drop_lng REAL NOT NULL,
        recipient_name TEXT NOT NULL DEFAULT '',
        recipient_phone TEXT NOT NULL DEFAULT '',
        drop_note TEXT DEFAULT '',
        package_size TEXT NOT NULL DEFAULT 'SMALL',
        package_desc TEXT DEFAULT '',
        weight_kg REAL NOT NULL DEFAULT 1.0,
        distance_m INTEGER NOT NULL DEFAULT 1000,
        payment_mode TEXT NOT NULL DEFAULT 'CASH',
        payment_status TEXT NOT NULL DEFAULT 'PENDING',
        base_paise INTEGER NOT NULL,
        distance_paise INTEGER NOT NULL,
        subtotal_paise INTEGER NOT NULL,
        gst_paise INTEGER NOT NULL,
        commission_paise INTEGER NOT NULL,
        driver_earnings_paise INTEGER NOT NULL,
        total_paise INTEGER NOT NULL,
        pickup_otp TEXT NOT NULL,
        delivery_otp TEXT NOT NULL,
        accepted_at TEXT,
        picked_up_at TEXT,
        delivered_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS parcel_delivery_offers (
        id TEXT PRIMARY KEY,
        parcel_order_id TEXT NOT NULL REFERENCES parcel_orders(id),
        provider_id TEXT NOT NULL REFERENCES providers(id),
        status TEXT NOT NULL CHECK (status IN ('SENT','ACCEPTED','DECLINED','EXPIRED','CANCELLED')),
        offered_earnings_paise INTEGER NOT NULL,
        expires_at TEXT NOT NULL,
        responded_at TEXT,
        created_at TEXT NOT NULL
      );
    """)
    if conn.execute("SELECT 1 FROM service_zones WHERE code='IMPHAL_CORE'").fetchone():
        for lm in IMPHAL_LANDMARKS:
            conn.execute(
                """INSERT OR IGNORE INTO landmarks
                   (id, zone_code, locality, primary_name, name_mni, alt_spellings, pickup_tip, lat, lng, category)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (lm[0], lm[1], lm[2], lm[3], lm[4], json.dumps(lm[5]), lm[6], lm[7], lm[8], lm[9]),
            )
    ensure_default_credentials(conn)
    _MIGRATED_DBS[key] = MIGRATION_VERSION

IMPHAL_LANDMARKS = [
    ("lm-kangla", "IMPHAL_CORE", "Kangla", "Kangla Fort (West Gate)", "ꯀꯪꯂꯥ ꯐꯣꯔ꯭ꯇ (ꯅꯣꯡꯆꯨꯞ ꯒꯦꯠ)", ["kangla", "sanakonung", "fort"], "Meet near the main ticket gate parking", 24.8074, 93.9410, "LANDMARK"),
    ("lm-paona", "IMPHAL_CORE", "Paona Bazar", "Paona Bazar Main Entrance", "ꯄꯥꯎꯅꯥ ꯕꯖꯥꯔ", ["paona", "market", "bazaar"], "Opposite Bir Tikendrajit Park side", 24.8039, 93.9377, "MARKET"),
    ("lm-thangal", "IMPHAL_CORE", "Thangal Bazar", "Thangal Bazar Crossing", "ꯊꯥꯡꯒꯥꯜ ꯕꯖꯥꯔ", ["thangal", "bazar", "kakhong"], "Wait outside main corner pharmacy", 24.8091, 93.9369, "MARKET"),
    ("lm-ema", "IMPHAL_CORE", "Khwairamband", "Ima Keithel (Ema Market)", "ꯏꯃꯥ ꯀꯩꯊꯦꯜ", ["ima", "ema", "keithel", "mothers market"], "Pick up on Kasturi crossing lane", 24.8078, 93.9355, "MARKET"),
    ("lm-airport", "IMPHAL_CORE", "Tulihal", "Imphal International Airport", "ꯏꯝꯐꯥꯜ ꯑꯦꯌꯔꯄꯣꯔ꯭ꯇ", ["airport", "bir tikendrajit airport", "tulihal"], "Arrival exit lane Pillar 2", 24.7600, 93.8967, "AIRPORT"),
    ("lm-rims", "IMPHAL_CORE", "Lamphelpat", "RIMS Hospital Main Gate", "ꯔꯤꯝꯁ ꯍꯣꯁ꯭ꯄꯤꯇꯥꯜ", ["rims", "hospital", "lamphel"], "Beside OPD gate auto stand", 24.8170, 93.9228, "HOSPITAL"),
    ("lm-mu", "IMPHAL_CORE", "Canchipur", "Manipur University Gate", "ꯃꯅꯤꯄꯨꯔ ꯌꯨꯅꯤꯚꯔ꯭ꯁꯤꯇꯤ", ["mu", "canchipur", "university"], "Main highway gate bus bay", 24.7537, 93.9288, "SCHOOL"),
    ("lm-keishampat", "IMPHAL_CORE", "Keishampat", "Keishampat Junction", "ꯀꯩꯁꯥꯝꯄꯥꯠ", ["keishampat", "junction", "bus stand"], "Near traffic island south edge", 24.7996, 93.9364, "JUNCTION"),
    ("lm-singjamei", "IMPHAL_CORE", "Singjamei", "Singjamei Chingamakha", "ꯁꯤꯡꯖꯃꯩ", ["singjamei", "bridge", "market"], "Near Singjamei bridge north ramp", 24.7819, 93.9389, "JUNCTION"),
    ("lm-khuman", "IMPHAL_CORE", "Khuman Lampak", "Khuman Lampak Stadium", "ꯈꯨꯃꯟ ꯂꯝꯄꯥꯛ", ["khuman lampak", "stadium", "isbt"], "ISBT road entrance gate", 24.8206, 93.9499, "LANDMARK"),
    ("lm-porompat", "IMPHAL_CORE", "Porompat", "JNIMS Hospital Porompat", "ꯖꯦ.ꯑꯦꯟ.ꯑꯥꯏ.ꯑꯦꯝ.ꯑꯦꯁ.", ["jnims", "porompat", "hospital"], "Emergency gate corner bay", 24.8030, 93.9585, "HOSPITAL"),
    ("lm-babupara", "IMPHAL_CORE", "Babupara", "Secretariat / Babupara", "ꯕꯥꯕꯨꯄꯥꯔꯥ", ["babupara", "secretariat", "raj bhavan"], "Opposite old assembly corner", 24.8005, 93.9422, "GOVT"),
    ("lm-dm", "IMPHAL_CORE", "Thangmeiband", "DM University Campus Gate", "ꯗꯤ.ꯑꯦꯝ. ꯌꯨꯅꯤꯚꯔ꯭ꯁꯤꯇꯤ", ["dm", "dmu", "thangmeiband", "college"], "Main east arch entrance", 24.8195, 93.9351, "SCHOOL"),
    ("lm-sagolband", "IMPHAL_CORE", "Sagolband", "Sagolband Moirang Hanuba", "ꯁꯒꯣꯜꯕꯟꯗ", ["sagolband", "moirang hanuba"], "Main Tiddim road turning", 24.8045, 93.9248, "LOCALITY"),
    ("lm-kwakeithel", "IMPHAL_CORE", "Kwakeithel", "Kwakeithel Bazar", "ꯀ꯭ꯋꯥꯀꯩꯊꯦꯜ", ["kwakeithel", "tiddim road"], "Bazar traffic point", 24.7907, 93.9235, "MARKET"),
    ("lm-urum", "IMPHAL_CORE", "Uripok", "Uripok Canteen Corner", "ꯎꯔꯤꯄꯣꯛ", ["uripok", "canteen"], "Uripok road main crossing", 24.8102, 93.9265, "LOCALITY"),
    ("lm-checkon", "IMPHAL_CORE", "Checkon", "Checkon Crossing", "ꯆꯦꯀꯣꯟ", ["checkon", "wangkei"], "Opposite bank ATM lane", 24.8058, 93.9532, "JUNCTION"),
    ("lm-malom", "IMPHAL_CORE", "Malom", "Malom Bazar", "ꯃꯥꯂꯣꯝ", ["malom", "tiddim"], "Highway fuel station side", 24.7495, 93.8994, "MARKET"),
    ("lm-bt-park", "IMPHAL_CORE", "BT Road", "Bir Tikendrajit Park", "ꯕꯤꯔ ꯇꯤꯀꯦꯟꯗ꯭ꯔꯖꯤꯠ ꯄꯥꯔ꯭ꯛ", ["bt park", "tikendrajit", "park", "bt road"], "Main west gate footpath", 24.8054, 93.9383, "LANDMARK"),
    ("lm-govindajee", "IMPHAL_CORE", "Palace Compound", "Shree Govindajee Temple", "ꯁ꯭ꯔꯤ ꯒꯣꯕꯤꯟꯗꯖꯤ ꯂꯥꯏꯁꯪ", ["govindajee", "temple", "palace compound"], "East parking gate", 24.8052, 93.9502, "LANDMARK"),
    ("lm-sanakonung", "IMPHAL_CORE", "Palace Compound", "Sana Konung", "ꯁꯅꯥ ꯀꯣꯅꯨꯡ", ["sanakonung", "royal palace", "palace"], "Outside main palace arch", 24.8059, 93.9516, "LANDMARK"),
    ("lm-palace-gate", "IMPHAL_CORE", "Palace Gate", "Palace Gate / Konung Mamang", "ꯀꯣꯅꯨꯡ ꯃꯃꯥꯡ", ["palace gate", "konung mamang", "androp"], "Traffic island north corner", 24.8051, 93.9478, "JUNCTION"),
    ("lm-museum", "IMPHAL_CORE", "Kangla", "Manipur State Museum", "ꯃꯅꯤꯄꯨꯔ ꯁ꯭ꯇꯦꯠ ꯃ꯭ꯌꯨꯖꯤꯌꯝ", ["museum", "state museum", "kangla road"], "Main gate near Polo Ground", 24.8065, 93.9388, "LANDMARK"),
    ("lm-classic-grande", "IMPHAL_CORE", "Chingmeirong", "Classic Grande Hotel", "ꯀ꯭ꯂꯥꯁꯤꯛ ꯒ꯭ꯔꯥꯟꯗ", ["classic grande", "hotel", "chingmeirong"], "Main lobby porch entrance", 24.8235, 93.9461, "HOTEL"),
    ("lm-shija", "IMPHAL_CORE", "Langol", "Shija Hospitals & Research Institute", "ꯁꯤꯖꯥ ꯍꯣꯁ꯭ꯄꯤꯇꯥꯜ", ["shija", "hospital", "langol"], "Main reception drop bay", 24.8328, 93.9145, "HOSPITAL"),
    ("lm-sky-hospital", "IMPHAL_CORE", "Lamphelpat", "Sky Hospital & Research Centre", "ꯁ꯭ꯀꯥꯏ ꯍꯣꯁ꯭ꯄꯤꯇꯥꯜ", ["sky hospital", "rims road", "cardiac"], "RIMS road entrance gate", 24.8152, 93.9248, "HOSPITAL"),
    ("lm-lamphel-dc", "IMPHAL_CORE", "Lamphelpat", "DC Office / Lamphelpat Complex", "ꯂꯝꯐꯦꯜꯄꯥꯠ ꯗꯤ.ꯁꯤ. ꯑꯣꯐꯤꯁ", ["dc office", "lamphel", "lamphelpat", "supermarket"], "Lamphel Supermarket turning", 24.8246, 93.9168, "GOVT"),
    ("lm-high-court", "IMPHAL_CORE", "Mantripukhri", "High Court of Manipur", "ꯃꯅꯤꯄꯨꯔ ꯍꯥꯏ ꯀꯣꯔ꯭ꯇ", ["high court", "court", "mantripukhri"], "Visitor parking gate", 24.8415, 93.9419, "GOVT"),
    ("lm-mantripukhri", "IMPHAL_CORE", "Mantripukhri", "Mantripukhri Bazar", "ꯃꯟꯇ꯭ꯔꯤꯄꯨꯈ꯭ꯔꯤ", ["mantripukhri", "lamlongei", "nh2"], "Main highway bus stop", 24.8386, 93.9438, "MARKET"),
    ("lm-koirengei", "IMPHAL_CORE", "Koirengei", "Koirengei Bazar", "ꯀꯣꯏꯔꯦꯡꯒꯩ", ["koirengei", "airfield", "dimapur road"], "Near traffic circle east side", 24.8645, 93.9370, "MARKET"),
    ("lm-chingmeirong", "IMPHAL_CORE", "Chingmeirong", "Chingmeirong Mamang Leikai", "ꯆꯤꯡꯃꯩꯔꯣꯡ", ["chingmeirong", "mamang leikai"], "Corner crossing near bakery", 24.8219, 93.9434, "LOCALITY"),
    ("lm-khurai", "IMPHAL_CORE", "Khurai", "Khurai Lamlong Bazar", "ꯈꯨꯔꯥꯏ ꯂꯝꯂꯣꯡ", ["khurai", "lamlong", "ukhrul road"], "Lamlong bridge approach", 24.8201, 93.9570, "MARKET"),
    ("lm-kongba", "IMPHAL_CORE", "Kongba", "Kongba Bazar", "ꯀꯣꯡꯕꯥ", ["kongba", "kongba bazar"], "Near main market gate", 24.7989, 93.9631, "MARKET"),
    ("lm-wangkei", "IMPHAL_CORE", "Wangkhei", "Wangkhei Bazar", "ꯋꯥꯡꯈꯩ", ["wangkhei", "ayangleima"], "Wangkhei crossing main road", 24.7991, 93.9512, "MARKET"),
    ("lm-bamon-leikai", "IMPHAL_CORE", "Bamon Leikai", "Bamon Leikai", "ꯕꯥꯃꯣꯟ ꯂꯩꯀꯥꯏ", ["bamon leikai", "imphal east"], "Main road turning", 24.8012, 93.9479, "LOCALITY"),
    ("lm-moirangkhom", "IMPHAL_CORE", "Moirangkhom", "Moirangkhom Crossing", "ꯃꯣꯏꯔꯥꯡꯈꯣꯝ", ["moirangkhom", "indo burma"], "Beside bus stop shelter", 24.7947, 93.9403, "JUNCTION"),
    ("lm-pishum", "IMPHAL_CORE", "Pishumthong", "Pishumthong Bazar", "ꯄꯤꯁꯨꯝꯊꯣꯡ", ["pishum", "pishumthong"], "Near bridge junction", 24.7875, 93.9349, "MARKET"),
    ("lm-heirangoithong", "IMPHAL_CORE", "Heirangoithong", "Heirangoithong Crossing", "ꯍꯩꯔꯥꯡꯒꯣꯏꯊꯣꯡ", ["heirangoithong", "mayai lambi"], "Mayai Lambi turning", 24.7777, 93.9344, "JUNCTION"),
    ("lm-kakwa", "IMPHAL_CORE", "Kakwa", "Kakwa Bazar", "ꯀꯥꯀ꯭ꯋꯥ", ["kakwa", "kakwa bazar"], "Main highway side bay", 24.7730, 93.9415, "MARKET"),
    ("lm-lilong", "IMPHAL_CORE", "Lilong", "Lilong Bazar", "ꯂꯤꯂꯣꯡ", ["lilong", "lilong bridge"], "North side of Lilong bridge", 24.7219, 93.9415, "MARKET"),
    ("lm-thoubal", "IMPHAL_CORE", "Thoubal", "Thoubal Bazar", "ꯊꯧꯕꯥꯜ", ["thoubal", "thoubal bazar"], "Main highway bus stand", 24.6392, 94.0005, "MARKET"),
    ("lm-langthabal", "IMPHAL_CORE", "Canchipur", "Langthabal / MU South Gate", "ꯂꯥꯡꯊꯕꯥꯜ", ["langthabal", "mu south", "canchipur"], "South campus entrance road", 24.7491, 93.9245, "SCHOOL"),
    ("lm-patsoi", "IMPHAL_CORE", "Patsoi", "Patsoi Bazar", "ꯄꯥꯠꯁꯣꯏ", ["patsoi", "nh37", "jiribam road"], "Highway market crossing", 24.8129, 93.8935, "MARKET"),
    ("lm-langjing", "IMPHAL_CORE", "Langjing", "Langjing Achouba", "ꯂꯥꯡꯖꯤꯡ", ["langjing", "achouba"], "Main road turning", 24.8075, 93.9061, "LOCALITY"),
    ("lm-naoremthong", "IMPHAL_CORE", "Naoremthong", "Naoremthong Bazar", "ꯅꯥꯎꯔꯦꯝꯊꯣꯡ", ["naoremthong", "takhellambam"], "Near pharmacy corner", 24.8105, 93.9144, "MARKET"),
    ("lm-tera", "IMPHAL_CORE", "Tera", "Tera Bazar", "ꯇꯦꯔꯥ", ["tera", "tera bazar", "keishamthong"], "Tera crossing main corner", 24.8027, 93.9154, "MARKET"),
    ("lm-ghari", "IMPHAL_CORE", "Ghari", "Ghari Bazar", "ꯘꯔꯤ", ["ghari", "tiddim road", "airport"], "Airport road junction", 24.7755, 93.9090, "MARKET"),
    ("lm-sangaiprou", "IMPHAL_CORE", "Sangaiprou", "Sangaiprou / Airport Road", "ꯁꯪꯒꯥꯏꯄ꯭ꯔꯧ", ["sangaiprou", "airport road", "tiddim"], "Near petrol station", 24.7808, 93.9163, "JUNCTION"),
    ("lm-nambol", "IMPHAL_CORE", "Nambol", "Nambol Bazar", "ꯅꯥꯝꯕꯣꯜ", ["nambol", "bishnupur road"], "Main town bus bay", 24.7069, 93.8414, "MARKET"),
    ("lm-bishnupur", "IMPHAL_CORE", "Bishnupur", "Bishnupur Bazar", "ꯕꯤꯁ꯭ꯅꯨꯄꯨꯔ", ["bishnupur", "bpr"], "Town square crossing", 24.6079, 93.7785, "MARKET"),
    ("lm-moirang", "IMPHAL_CORE", "Moirang", "Moirang / Loktak Lake", "ꯃꯣꯏꯔꯥꯡ / ꯂꯣꯛꯇꯥꯛ", ["moirang", "loktak", "lake", "ina"], "INA memorial gate side", 24.4963, 93.7764, "LANDMARK"),
    ("lm-kakching", "IMPHAL_CORE", "Kakching", "Kakching Bazar", "ꯀꯥꯛꯆꯤꯡ", ["kakching", "kakching bazar"], "Main town stand", 24.4981, 93.9806, "MARKET"),
    ("lm-lamsang", "IMPHAL_CORE", "Lamsang", "Lamsang Bazar", "ꯂꯝꯁꯥꯡ", ["lamsang", "lamsang bazar"], "Market gate main road", 24.8531, 93.8780, "MARKET"),
    ("lm-nit-manipur", "IMPHAL_CORE", "Langol", "NIT Manipur Campus", "ꯑꯦꯟ.ꯑꯥꯏ.ꯇꯤ. ꯃꯅꯤꯄꯨꯔ", ["nit", "nit manipur", "langol", "college"], "Main academic gate", 24.8323, 93.9195, "SCHOOL"),
    ("lm-isbt-khuman", "IMPHAL_CORE", "Khuman Lampak", "ISBT Bus Terminus", "ꯑꯥꯏ.ꯑꯦꯁ.ꯕꯤ.ꯇꯤ.", ["isbt", "bus stand", "terminus", "khuman"], "Main departure bay gate", 24.8231, 93.9508, "TRANSIT"),
    ("lm-nagaram", "IMPHAL_CORE", "Nagaram", "Nagaram / Deulahland", "ꯅꯥꯒꯥꯔꯥꯝ", ["nagaram", "deulahland", "north aoc"], "Main junction near North AOC", 24.8178, 93.9412, "LOCALITY"),
    ("lm-thangmeiband", "IMPHAL_CORE", "Thangmeiband", "Thangmeiband Hijam Dewan Leikai", "ꯊꯥꯡꯃꯩꯕꯟꯗ", ["thangmeiband", "hijam dewan"], "Near community hall corner", 24.8147, 93.9331, "LOCALITY"),
    ("lm-minuthong", "IMPHAL_CORE", "Minuthong", "Minuthong Crossing", "ꯃꯤꯅꯨꯊꯣꯡ", ["minuthong", "minu", "bridge"], "North bridge end", 24.8134, 93.9437, "JUNCTION"),
    ("lm-ahallup", "IMPHAL_CORE", "Nilakuthi", "Ahallup / Nilakuthi", "ꯑꯍꯜꯂꯨꯞ / ꯅꯤꯂꯀꯨꯊꯤ", ["ahallup", "nilakuthi"], "Highway turning", 24.8555, 93.9505, "LOCALITY"),
    ("lm-yairipok", "IMPHAL_CORE", "Yairipok", "Yairipok Bazar", "ꯌꯥꯏꯔꯤꯄꯣꯛ", ["yairipok", "yairipok bazar"], "Town crossing bus stand", 24.6641, 94.0604, "MARKET"),
    ("lm-nagajeng", "IMPHAL_CORE", "Haochong, Tamenglong/Noney", "Nagajeng (Nagacheng Village)", "ꯅꯥꯒꯥꯖꯦꯡ / ꯅꯥꯒꯥꯆꯦꯡ", ["nagacheng", "nagacheng village", "nagajeng", "nagaching", "haochong"], "Village main road", 24.9372594, 93.6288786, "VILLAGE"),
    ("lm-haochong", "IMPHAL_CORE", "Haochong Subdivision", "Haochong", "ꯍꯥꯎꯆꯣꯡ", ["haochong", "haochong bazar"], "Subdivision main road", 24.8823883, 93.6845894, "VILLAGE"),
    ("lm-tamenglong", "IMPHAL_CORE", "Tamenglong", "Tamenglong Town", "ꯇꯥꯃꯦꯡꯂꯣꯡ", ["tamenglong", "tml"], "Main town market stand", 24.9858596, 93.5039967, "LOCALITY"),
    ("lm-noney", "IMPHAL_CORE", "Longmei Subdivision", "Noney (Longmei)", "ꯅꯣꯅꯤ / ꯂꯣꯡꯃꯩ", ["noney", "longmei", "noney bazar"], "Main highway market", 24.8599146, 93.6236365, "LOCALITY"),
    ("lm-kangchup", "IMPHAL_CORE", "Imphal West", "Kangchup", "ꯀꯥꯡꯆꯨꯞ", ["kangchup", "kangchup bazar"], "Main hill road junction", 24.8594453, 93.8096823, "VILLAGE"),
    ("lm-ukhrul", "IMPHAL_CORE", "Ukhrul", "Ukhrul Town", "ꯎꯈ꯭ꯔꯨꯜ", ["ukhrul", "phungreitang"], "Town market crossing", 25.0978641, 94.3610713, "LOCALITY"),
    ("lm-senapati", "IMPHAL_CORE", "Senapati", "Senapati Town", "ꯁꯦꯅꯥꯄꯇꯤ", ["senapati", "nh2"], "Main bazar highway bay", 25.2726634, 94.0267486, "LOCALITY"),
    ("lm-ccpur", "IMPHAL_CORE", "Churachandpur", "Churachandpur (Lamka)", "ꯆꯨꯔꯥꯆꯥꯟꯗꯄꯨꯔ / ꯂꯝꯀꯥ", ["churachandpur", "lamka", "ccpur"], "Main town traffic point", 24.3468839, 93.6994143, "LOCALITY"),
    ("lm-chandel", "IMPHAL_CORE", "Chandel", "Chandel Town", "ꯆꯥꯟꯗꯦꯜ", ["chandel", "japhou"], "Main town stand", 24.3312009, 94.0011081, "LOCALITY"),
    ("lm-moreh", "IMPHAL_CORE", "Tengnoupal", "Moreh Town", "ꯃꯣꯔꯦꯍ", ["moreh", "border", "indo myanmar"], "Main bazar crossing", 24.2481189, 94.3028748, "LOCALITY"),
    ("lm-jiribam", "IMPHAL_CORE", "Jiribam", "Jiribam Town", "ꯖꯤꯔꯤꯕꯥꯝ", ["jiribam", "railway"], "Town bazar / station road", 24.8023996, 93.1165145, "LOCALITY"),
    ("lm-kangpokpi", "IMPHAL_CORE", "Kangpokpi", "Kangpokpi Town", "ꯀꯥꯡꯄꯣꯛꯄꯤ", ["kangpokpi", "kpi"], "Highway market stand", 25.1527725, 93.9713691, "LOCALITY"),
    ("lm-wangjing", "IMPHAL_CORE", "Thoubal Subdivision", "Wangjing Bazar", "ꯋꯥꯡꯖꯤꯡ", ["wangjing", "wangjing bazar"], "Main highway market", 24.5983875, 94.0365743, "MARKET"),
    ("lm-kumbi", "IMPHAL_CORE", "Moirang Block", "Kumbi Bazar", "ꯀꯨꯝꯕꯤ", ["kumbi", "kumbi bazar"], "Main town crossing", 24.4323128, 93.8086939, "MARKET"),
    ("lm-sugnu", "IMPHAL_CORE", "Kakching Subdivision", "Sugnu Bazar", "ꯁꯨꯒ꯭ꯅꯨ", ["sugnu", "sugnu bazar"], "Main town stand", 24.2962998, 93.874791, "MARKET"),
]

SEED_PROVIDERS = []  # No demo/placeholder drivers seeded. Register real providers via API.

FLAG_DESCRIPTIONS = {
    "ride_enabled": "Phase 1 Ride-Hailing active",
    "food_enabled": "Phase 6 Food Ordering (needs FSSAI Central License)",
    "parcel_enabled": "Phase 6 Parcel Delivery",
    "bike_taxi_enabled": "Bike taxi (requires written Manipur Transport confirmation)",
    "sos_enabled": "SOS button (enable only after staffed drill passes)",
    "upi_online_enabled": "UPI online gateway (enable after PA KYB/underwriting clears)",
}


def init_db(default_flags: dict) -> None:
    conn = get_conn()
    try:
        conn.executescript(SCHEMA_SQL)
        now = utc_now_iso()

        # Service zone
        conn.execute(
            """INSERT OR IGNORE INTO service_zones (code, name, district, status, pause_message_en, pause_message_mni, updated_at)
               VALUES (?, ?, ?, 'ACTIVE', '', '', ?)""",
            ("IMPHAL_CORE", "Imphal Pilot Zone (East & West)", "Imphal West / East", now),
        )
        ensure_migrations(conn)

        # Landmarks
        for lm in IMPHAL_LANDMARKS:
            conn.execute(
                """INSERT OR IGNORE INTO landmarks
                   (id, zone_code, locality, primary_name, name_mni, alt_spellings, pickup_tip, lat, lng, category)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (lm[0], lm[1], lm[2], lm[3], lm[4], json.dumps(lm[5]), lm[6], lm[7], lm[8], lm[9]),
            )

        # Platform Ledger Accounts (no demo users or fake drivers seeded)
        accounts = [
            ("PLATFORM_COMMISSION_REV", "PLATFORM", "REVENUE", "Platform Commission Revenue"),
            ("GST_9_5_PAYABLE", "TAX_AUTHORITY", "LIABILITY", "GST Section 9(5) Payable (5%)"),
            ("GATEWAY_CLEARING_ASSET", "PLATFORM", "ASSET", "Payment Gateway Clearing"),
        ]
        for code, owner, atype, name in accounts:
            conn.execute(
                "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, ?, ?, ?)",
                (code, owner, atype, name),
            )

        # Feature flags
        for key, enabled in default_flags.items():
            conn.execute(
                "INSERT OR IGNORE INTO feature_flags (key, enabled, description, updated_at) VALUES (?, ?, ?, ?)",
                (key, 1 if enabled else 0, FLAG_DESCRIPTIONS.get(key, ""), now),
            )
    finally:
        conn.close()


def reset_db(default_flags: dict) -> None:
    if DB_PATH.exists():
        DB_PATH.unlink()
    for suffix in ("-wal", "-shm"):
        p = Path(str(DB_PATH) + suffix)
        if p.exists():
            p.unlink()
    init_db(default_flags)
