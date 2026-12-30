"""
Live-editable configuration for the Manipur Super-App server.
EDIT ANY VALUE AND SAVE — the server hot-reloads immediately without restarting!
"""

import os

APP_NAME = os.environ.get("APP_NAME", "Manipur Super-App")
APP_VERSION = os.environ.get("APP_VERSION", "0.1.0")
HELPLINE_PHONE = os.environ.get("HELPLINE_PHONE", "")
OTP_TTL_SECONDS = int(os.environ.get("OTP_TTL_SECONDS", "300"))
DEV_ALLOW_SELF_ROLE_ASSIGN = os.environ.get("DEV_ALLOW_SELF_ROLE_ASSIGN", "0") == "1"
BOOTSTRAP_ADMIN_PHONE = os.environ.get("BOOTSTRAP_ADMIN_PHONE", "").strip()
JWT_SECRET = os.environ.get("JWT_SECRET", "change-me-in-production")
PAYMENT_WEBHOOK_SECRET = os.environ.get("PAYMENT_WEBHOOK_SECRET", "change-me-in-production")
PAYMENT_GATEWAY = os.environ.get("PAYMENT_GATEWAY", "UNCONFIGURED")

# Provider-agnostic GeoAdapter config (docs/02_SYSTEM_ARCHITECTURE.md, D-20).
# Set GOOGLE_MAPS_API_KEY to enable live Google Places Text Search & Geocoding
# on top of the local Imphal/Manipur landmark table.
GOOGLE_MAPS_API_KEY = os.environ.get("GOOGLE_MAPS_API_KEY", "").strip()
GEO_PROVIDER = os.environ.get("GEO_PROVIDER", "auto").strip().lower()  # auto | google | local
IMPHAL_CENTER_LAT = float(os.environ.get("IMPHAL_CENTER_LAT", "24.8074"))
IMPHAL_CENTER_LNG = float(os.environ.get("IMPHAL_CENTER_LNG", "93.9410"))
GOOGLE_GEO_RADIUS_M = int(os.environ.get("GOOGLE_GEO_RADIUS_M", "25000"))
GOOGLE_GEO_TIMEOUT_S = float(os.environ.get("GOOGLE_GEO_TIMEOUT_S", "4.0"))
OSM_NOMINATIM_ENABLED = os.environ.get("OSM_NOMINATIM_ENABLED", "1") == "1"
OSM_NOMINATIM_USER_AGENT = os.environ.get("OSM_NOMINATIM_USER_AGENT", "ManipurSuperApp/1.0 (+local-dev)")
OSM_VIEWBOX_MANIPUR = os.environ.get("OSM_VIEWBOX_MANIPUR", "92.95,25.70,94.80,23.80")
OSRM_ENABLED = os.environ.get("OSRM_ENABLED", "1") == "1"
OSRM_BASE_URL = os.environ.get("OSRM_BASE_URL", "https://router.project-osrm.org").rstrip("/")
OSRM_PROFILE = os.environ.get("OSRM_PROFILE", "driving").strip().lower()
OSRM_TIMEOUT_S = float(os.environ.get("OSRM_TIMEOUT_S", "4.0"))
GPKG_MAP_ENABLED = os.environ.get("GPKG_MAP_ENABLED", "1") == "1"
GPKG_ROUTING_ENABLED = os.environ.get("GPKG_ROUTING_ENABLED", "1") == "1"
GPKG_ROUTING_PRIMARY = os.environ.get("GPKG_ROUTING_PRIMARY", "1") == "1"

# Regulatory & commercial rules (verified late-2026 baseline)
# Edit these to live-test quote / ledger math instantly!
COMMISSION_BPS = 1500          # 15.00% (MVAG 2025 max ceiling on own-vehicle is 2000 = 20%)
GST_9_5_BPS = 500              # 5.00% Section 9(5) deemed-supplier GST (no ITC)
MIN_MULTIPLIER = 0.50          # MVAG 2025 floor
MAX_MULTIPLIER = 2.00          # MVAG 2025 ceiling
CANCEL_FEE_BPS = 1000          # 10% symmetric cap
CANCEL_FEE_CAP_PAISE = 10000   # Max ₹100
MAX_CASH_OWED_PAISE = 100000   # Auto-pause cash offers at ₹1,000 owed
QUOTE_TTL_SECONDS = 300        # 5 minutes
OFFER_TTL_SECONDS = 30         # 30 seconds

# Food delivery rules (Section 9(5) deemed-supplier 5% GST, zero TCS)
FOOD_COMMISSION_BPS = 1500            # 15.00%
FOOD_DELIVERY_BASE_PAISE = 2500       # ₹25 base (first 2 km)
FOOD_DELIVERY_BASE_DIST_M = 2000
FOOD_DELIVERY_PER_KM_PAISE = 800      # ₹8 / km
FOOD_DEFAULT_PACKAGING_PAISE = 1000   # ₹10 default packaging fee
FOOD_DISPATCH_BUFFER_MIN = 2          # Safety buffer before food is ready
FOOD_OFFER_TTL_SECONDS = 45           # 45 seconds for driver to accept food offer

# Parcel / Courier delivery rules (Section 9(5) deemed-supplier 5% GST, zero TCS)
PARCEL_COMMISSION_BPS = 1500          # 15.00%
PARCEL_OFFER_TTL_SECONDS = 45         # 45 seconds for driver to accept parcel offer
PARCEL_BASE_DIST_M = 2000             # First 2 km included in base fee
PARCEL_SIZE_TIERS = {
    "SMALL": {
        "label": "Small Packet",
        "weightHint": "Up to 2 kg (docs, keys, small box)",
        "maxWeightKg": 2.0,
        "base_paise": 3000,           # ₹30 base
        "per_km_paise": 1000,         # ₹10 / km
    },
    "MEDIUM": {
        "label": "Medium Box",
        "weightHint": "2–5 kg (bag, groceries, parcels)",
        "maxWeightKg": 5.0,
        "base_paise": 4500,           # ₹45 base
        "per_km_paise": 1200,         # ₹12 / km
    },
    "LARGE": {
        "label": "Large Parcel",
        "weightHint": "5–15 kg (carton, bulky goods)",
        "maxWeightKg": 15.0,
        "base_paise": 7000,           # ₹70 base
        "per_km_paise": 1600,         # ₹16 / km
    },
}

# Default vehicle fare rules (integer paise — ₹1.00 = 100 paise)
VEHICLE_RATES = {
    "AUTO": {
        "label": "Auto-Rickshaw",
        "label_mni": "ꯑꯣꯇꯣ-ꯔꯤꯛꯁꯥ",
        "base_paise": 3500,     # ₹35 base (first 1.5 km)
        "base_dist_m": 1500,
        "per_km_paise": 1400,   # ₹14 / km
        "min_paise": 3500,
    },
    "E_RICKSHAW": {
        "label": "E-Rickshaw",
        "label_mni": "ꯏ-ꯔꯤꯛꯁꯥ",
        "base_paise": 2500,     # ₹25 base
        "base_dist_m": 1500,
        "per_km_paise": 1100,   # ₹11 / km
        "min_paise": 2500,
    },
    "HATCHBACK": {
        "label": "Hatchback Cab",
        "label_mni": "ꯍꯦꯆꯕꯦꯛ ꯀꯦꯕ",
        "base_paise": 6000,     # ₹60 base
        "base_dist_m": 2000,
        "per_km_paise": 1800,   # ₹18 / km
        "min_paise": 6000,
    },
    "SEDAN": {
        "label": "Sedan Cab",
        "label_mni": "ꯁꯦꯗꯥꯟ ꯀꯦꯕ",
        "base_paise": 8000,     # ₹80 base
        "base_dist_m": 2000,
        "per_km_paise": 2200,   # ₹22 / km
        "min_paise": 8000,
    },
    "BIKE": {
        "label": "Bike Taxi",
        "label_mni": "ꯕꯥꯏꯛ ꯇꯦꯛꯁꯤ",
        "base_paise": 2000,     # ₹20 base (gated by bike_taxi_enabled flag!)
        "base_dist_m": 1500,
        "per_km_paise": 900,    # ₹9 / km
        "min_paise": 2000,
    },
}

DEFAULT_FEATURE_FLAGS = {
    "ride_enabled": True,
    "food_enabled": False,
    "parcel_enabled": False,
    "bike_taxi_enabled": False,
    "sos_enabled": False,
    "upi_online_enabled": False,
}
