# Manipur Super-App — Detailed Architecture & Working Guide

This document explains how every part of the **Manipur Super-App** works end-to-end as currently built in [`/home/jpan/manipur`](file:///home/jpan/manipur), covering the backend server, databases, offline vector maps & routing, Customer App, unified Provider App (Delivery + Restaurant Portal), Admin/Merchant Web Console, double-entry ledger, compliance rules, and dev/test scripts.

---

## 1. High-Level System Architecture

```mermaid
flowchart TD
    subgraph Clients["Client Applications (Flutter Linux / Android & Web)"]
        CUST["Customer App<br/>(apps/customer-app)<br/>5 Tabs: Home · Services · Bookings · Activity · Profile"]
        PROV1["Provider App #1 — Delivery<br/>(apps/provider-app, role: PROVIDER)<br/>5 Tabs: Home · Requests · Earnings · Docs · Profile"]
        PROV2["Provider App #2 — Restaurant<br/>(apps/provider-app, role: MERCHANT_OWNER)<br/>3 Tabs: Orders · Menu · Settings"]
        WEB["Admin & Merchant Web Console<br/>(dev-server/public/index.html & control.html)<br/>Ports :8080 / :8000"]
    end

    subgraph Core["Shared Flutter Package"]
        FCORE["packages/flutter-core (manipur_core)<br/>API Client · Models · Theme · UI Kit · l10n · LiveMapCard · LocalGeoMapLayers"]
    end

    subgraph Backend["Hot-Reloadable Python Backend (dev-server/)"]
        SRV["server.py<br/>Dual HTTP (:8080 API/Bench + :8000 Control Room)<br/>Live module hot-reloader & request metrics"]
        CFG["config.py<br/>Fare, GST, Commission, Food JIT, Geo Flags"]
        HND["handlers.py<br/>Auth · Geo · Maps · Routing · Rides · Food · Merchant · Provider · Admin"]
        DBPY["db.py (MIGRATION_VERSION = 9)<br/>Schema · PBKDF2 Auth · Auto-Migrations · Ledger Triggers"]
    end

    subgraph Data["Local SQLite Databases (dev-server/data/)"]
        DEVDB[("manipur_dev.db<br/>28 Operational Tables")]
        MAPDB[("manipur_map.db (23 MB)<br/>46,666 Vector Features · 2,129 Labels<br/>49,238 Nodes · 58,127 Road Edges")]
        PLACEDB[("manipur_places.db (1.8 MB)<br/>4,274 Places + FTS5 + Trigram Index")]
    end

    CUST --> FCORE
    PROV1 --> FCORE
    PROV2 --> FCORE
    FCORE -->|HTTP JSON + Bearer JWT| SRV
    WEB -->|HTTP JSON + Bearer JWT| SRV
    SRV --> CFG
    SRV --> HND
    HND --> DBPY
    DBPY --> DEVDB
    HND --> MAPDB
    HND --> PLACEDB
```

### Key Architectural Principles
- **Zero-restart hot-reload:** Changes to [`config.py`](file:///home/jpan/manipur/dev-server/config.py), [`db.py`](file:///home/jpan/manipur/dev-server/db.py), [`handlers.py`](file:///home/jpan/manipur/dev-server/handlers.py), [`index.html`](file:///home/jpan/manipur/dev-server/public/index.html), and [`control.html`](file:///home/jpan/manipur/dev-server/public/control.html) take effect on the next HTTP request without restarting [`server.py`](file:///home/jpan/manipur/dev-server/server.py).
- **Single source of truth for money:** All amounts are stored and calculated as **integer paise** (`₹1.00 = 100 paise`) to eliminate floating-point rounding drift.
- **Role-aware partner app:** One Flutter codebase ([`apps/provider-app`](file:///home/jpan/manipur/apps/provider-app)) serves both delivery/ride drivers (`PROVIDER`) and restaurants (`MERCHANT_OWNER` / `MERCHANT_STAFF`), routing automatically after login or session restore.
- **Low-memory development:** Designed for a ~7.6 GiB RAM machine — native Linux desktop runners avoid the Android emulator, Gradle, and JVM, and [`scripts/linux_dev.sh`](file:///home/jpan/manipur/scripts/linux_dev.sh) builds apps sequentially with isolated `XDG_DATA_HOME` directories for simultaneous provider sessions.

---

## 2. Authentication, Sessions & Roles

### Supported Roles
| Role | Interface | Purpose |
|---|---|---|
| `CUSTOMER` | Customer App | Search locations, book rides, browse live food outlets, place orders, view receipts, submit support & DPDP requests |
| `PROVIDER` | Provider App (Delivery) | Go online/offline, update GPS pin, accept ride & food delivery offers, verify OTPs, collect cash, track earnings, submit KYC documents |
| `MERCHANT_OWNER` / `MERCHANT_STAFF` | Provider App (Restaurant Portal) & Web Console | Manage restaurant hours, packaging fee, default prep time, menu items (single + CSV bulk upload), stock toggles, and live kitchen orders |
| `SUPER_ADMIN` / `OPS_AGENT` / `FINANCE_ADMIN` / `SAFETY_OFFICER` / `ONBOARDING_AGENT` | Admin Web Console | Server monitoring, feature flags, zone pause/shutdown, manual dispatch, provider KYC approval, restaurant FSSAI verification, DPDP requests, immutable ledger |

### Live Dev Credentials (`manipur_dev.db`)
| Username | Password | Role | Linked Profile |
|---|---|---|---|
| `admin` | `admin` | `SUPER_ADMIN` | Admin Console |
| `customer` | `customer` | `CUSTOMER` | Customer App |
| `provider1` | `provider1` | `PROVIDER` | `drv-provider` (`IMP-DRV-001`, `AUTO`, `APPROVED`, online) |
| `provider2` | `provider2` | `MERCHANT_OWNER` | `out-ima-kitchen` (**Ima Kitchen (Sample)**, `LIVE`, `APPROVED`, 11 menu items) |

### How Auth Works
1. **Password login** (`POST /api/v1/auth/login`): Verifies PBKDF2-SHA256 hashed password (`100,000` iterations with random 16-byte salt).
2. **Dynamic OTP login** (`POST /api/v1/auth/otp/request` + `POST /api/v1/auth/otp/verify`): Generates a 6-digit random OTP stored as a SHA-256 hash in `otp_challenges` with expiry (`OTP_TTL_SECONDS = 300`). In dev, prints `[SMS-OTP]` to server logs; no static hardcoded OTP is accepted.
3. **JWT tokens:** Signed tokens carry `sub` (user ID), `role`, `phone`, `iat`, `exp`, and unique `jti`. Clients store tokens in `SharedPreferences` (Flutter) or `localStorage` (Web).
4. **Refresh & revocation:** `POST /api/v1/auth/refresh` issues a new JWT with a fresh `jti`; `POST /api/v1/auth/logout` revokes the active token server-side.
5. **Self-service restaurant signup:** `POST /api/v1/merchant/signup` creates a `MERCHANT_OWNER` user + a `DRAFT` outlet (with hours, cuisine, address, FSSAI number, default prep time) and immediately returns a JWT so the restaurant can upload its menu and hours with zero admin help.
6. **Provider session isolation:** On Linux desktop, [`linux_dev.sh`](file:///home/jpan/manipur/scripts/linux_dev.sh) launches Provider #1 with `XDG_DATA_HOME=/tmp/manipur_provider1_data` and Provider #2 with `XDG_DATA_HOME=/tmp/manipur_provider2_data` so their saved `SharedPreferences` tokens never overwrite each other.

---

## 3. Feature Flags & Zone Control

Live feature flags stored in `feature_flags` (current state in `manipur_dev.db`):

| Flag | Current Value | Effect |
|---|---|---|
| `ride_enabled` | `1` (ON) | Enables ride quotes & bookings across API and Customer App |
| `food_enabled` | `1` (ON) | Enables `/api/v1/food/*` endpoints and displays Food Delivery in Customer App |
| `parcel_enabled` | `1` (ON) | Shows Parcel Delivery card (server returns empty quotes until courier pricing is built) |
| `bike_taxi_enabled` | `1` (ON) | Includes `BIKE` category in ride quotes & nearby vehicles |
| `sos_enabled` | `1` (ON) | Unlocks `/api/v1/safety/sos` (otherwise returns `403 SOS_NOT_STAFFED`) |
| `upi_online_enabled` | `1` (ON) | Allows `UPI_ONLINE` payment mode (Phase 1 clients default to `CASH`) |

**Zone Pause / Shutdown Mode (`IMPHAL_CORE`):** Admin can toggle `PATCH /api/v1/admin/zones/IMPHAL_CORE/status` between `ACTIVE` and `PAUSED`. When paused, all new ride quotes/bookings return `503 ZONE_PAUSED`, and both Flutter apps + Web Console display a persistent red [`ConnectionBanner`](file:///home/jpan/manipur/packages/flutter-core/lib/src/widgets/connection_banner.dart).

---

## 4. Offline Maps, Place Search & Shortest-Road Routing

The app is built to work reliably in Manipur even with weak or offline internet using three layered sources:

### 4.1 Local GeoPackage Vector Map (`manipur_map.db`)
- **Source:** BBBike OpenStreetMap GeoPackage extract [`planet_93.102,24.137_95.132,25.576.gpkg`](file:///home/jpan/manipur/assets/planet_93.102,24.137_95.132,25.576-geopackage/planet_93.102,24.137_95.132,25.576.gpkg) (38 MB, bbox `24.137..25.576, 93.102..95.132`), imported via [`scripts/import_gpkg_map.py`](file:///home/jpan/manipur/scripts/import_gpkg_map.py).
- **Contents:** **46,666** vector features (water, woods, parks, landuse, buildings, aeroway, amenities, roads, waterways), **2,129** place labels, **49,238** road graph nodes, and **58,127** road edges.
- **API:** `GET /api/v1/map/features?minLat=...&minLng=...&maxLat=...&maxLng=...&zoom=...` returns zoom-filtered, cached vector polygons, lines, and labels.
- **Rendering:** [`local_geo_map_layers.dart`](file:///home/jpan/manipur/packages/flutter-core/lib/src/widgets/local_geo_map_layers.dart) renders cartographic layers natively inside `flutter_map`. [`live_map_card.dart`](file:///home/jpan/manipur/packages/flutter-core/lib/src/widgets/live_map_card.dart) and [`drop_pin_screen.dart`](file:///home/jpan/manipur/apps/customer-app/lib/drop_pin_screen.dart) default to the local map with a one-tap **Local Map / OSM Live** switcher and automatic fallback.

### 4.2 Place Search & Reverse Geocoding (`manipur_places.db`)
- Built with [`scripts/build_manipur_places.py`](file:///home/jpan/manipur/scripts/build_manipur_places.py) and enriched with `+875` GeoPackage entries (**4,274** places total) indexed with both SQLite **FTS5** and **Trigram** tables for typo-tolerant search.
- Search hierarchy (`GET /api/v1/locations/search?q=...`): curated Manipur `landmarks` (with English, Meitei Mayek, alt spellings like `"ema"` → Ima Keithel, and pickup tips) + `manipur_places.db` + optional OSM Nominatim + optional Google Places (when `GOOGLE_MAPS_API_KEY` is set).
- Reverse geocoding (`GET /api/v1/locations/reverse`): resolves dragged map pins to nearest landmark/locality, cached in `geo_cache`.

### 4.3 Shortest-Road Routing
- Controlled by `GPKG_ROUTING_ENABLED`, `GPKG_ROUTING_PRIMARY`, and `OSRM_ENABLED` in [`config.py`](file:///home/jpan/manipur/dev-server/config.py#L30-L36).
- Runs an offline **A\* shortest-road-distance router** directly over the in-memory graph loaded from `manipur_map.db` (cached by file `mtime_ns`), snapping pickup/drop coordinates to the nearest road node within 2,500 m, unpacking exact edge geometries, and falling back to OSRM / straight-line distance when outside bounds.

---

## 5. End-to-End Ride-Hailing Workflow

```mermaid
stateDiagram-v2
    [*] --> QUOTE_REQUESTED: POST /api/v1/rides/quotes
    QUOTE_REQUESTED --> OFFERING: POST /api/v1/rides (Idempotent)
    OFFERING --> NO_PROVIDER_AVAILABLE: No eligible driver / all offers expired
    OFFERING --> ASSIGNED: Driver atomic accept (200 winner, 409 loser)
    OFFERING --> CANCELLED_BY_CUSTOMER: Rider cancels
    ASSIGNED --> DRIVER_ARRIVED: Driver taps "I Have Arrived"
    DRIVER_ARRIVED --> TRIP_STARTED: Driver enters valid 4-digit ride OTP
    TRIP_STARTED --> TRIP_COMPLETED: Driver completes trip (ledger posted)
    TRIP_COMPLETED --> CASH_COLLECTED: Driver confirms cash received
    TRIP_COMPLETED --> RATED: Rider submits 1–5 star rating
```

### Live Availability Filtering (Quotes & Dispatch Match 100%)
- Both `POST /api/v1/rides/quotes` (with `availableOnly` defaulting to `true`) and `POST /api/v1/rides` dispatch check the **exact same eligibility SQL**:
  - `verification_status = 'APPROVED'`
  - `is_online = 1`
  - `current_status = 'IDLE'`
  - `cash_owed_paise < MAX_CASH_OWED_PAISE` (`₹1,000`)
- Each quote returns `availableCount`, and the Customer App shows **only ride categories that currently have an online driver** (with `• N online` badge), or a clean empty-state card when none are available.

### Vehicle Fare Table (`config.py`, integer paise)
| Category | Base Fare | Base Dist | Per km | Min Fare |
|---|---|---|---|---|
| `AUTO` | ₹35 | 1.5 km | ₹14/km | ₹35 |
| `E_RICKSHAW` | ₹25 | 1.5 km | ₹11/km | ₹25 |
| `HATCHBACK` | ₹60 | 2.0 km | ₹18/km | ₹60 |
| `SEDAN` | ₹80 | 2.0 km | ₹22/km | ₹80 |
| `BIKE` | ₹20 | 1.5 km | ₹9/km | ₹20 |

- **MVAG 2025 surge clamp:** Multiplier strictly clamped between **`0.50×` and `2.00×`**.
- **Commission & GST:** `15.00%` platform commission (`COMMISSION_BPS = 1500`) + `5.00%` Section 9(5) deemed-supplier GST (`GST_9_5_BPS = 500`, no ITC).
- **Idempotency:** Booking requires/respects `Idempotency-Key` — duplicate requests return the same booking ID (`201`); reusing the same key with a different payload returns `409`.
- **Atomic race protection:** Concurrent driver accepts execute inside `BEGIN IMMEDIATE` — only one driver wins (`200`), all others get `409`.

---

## 6. End-to-End Food Delivery Workflow (JIT Prep-Aware Dispatch)

```mermaid
stateDiagram-v2
    [*] --> PLACED: Customer POST /api/v1/food/orders (Idempotent)
    PLACED --> REJECTED: Restaurant rejects (out of stock / busy)
    PLACED --> CANCELLED: Customer cancels before pickup
    PLACED --> ACCEPTED_PREPARING: Restaurant accepts + confirms prepMinutes
    ACCEPTED_PREPARING --> OFFERING_DRIVER: now >= dispatch_after_at OR "Mark Ready Now"
    OFFERING_DRIVER --> DRIVER_ASSIGNED: Driver atomic accept (200 winner, 409 loser)
    DRIVER_ASSIGNED --> READY_FOR_PICKUP: Restaurant marks bag packed
    READY_FOR_PICKUP --> PICKED_UP: Driver verifies 4-digit pickup OTP
    PICKED_UP --> DELIVERED: Driver marks delivered (ledger DR == CR)
```

### Smart Prep & Just-in-Time (JIT) Dispatch Formulas
1. **Parallel kitchen prep estimate** (does not naively sum items cooked in parallel):
   ```text
   estimated_prep_min = max(item.prep_minutes for items)
                      + ((total_qty - 1) // 3) * 2     # +2m batch overhead per extra 3 items
                      + min(15, active_preparing * 3)  # +3m kitchen load buffer per active order
   ```
2. **When the driver offer actually fires** (prevents drivers sitting idle at the kitchen):
   ```text
   driver_to_outlet_min = travel time from nearest eligible idle driver (default 6m)
   dispatch_after_at    = promised_prep_at - driver_to_outlet_min - FOOD_DISPATCH_BUFFER_MIN (2m)
   ```
   - While cooking and `now < dispatch_after_at`, drivers see a passive `upcomingPreparingCount` heads-up in the **Requests** tab without being locked.
   - Tapping **Mark Ready Now** sets `dispatch_after_at = now` and dispatches immediately.
3. **Food Pricing Rules (`config.py`, Section 9(5) 5% GST, zero TCS):**
   - Delivery fee: `₹25` base (first 2 km) + `₹8/km` extra.
   - Packaging fee: per-outlet (default `₹10`).
   - GST: `5%` on `(subtotal + packaging + delivery_fee)`.
   - Commission: `15%` on food `subtotal`.
   - Driver earnings: full `delivery_fee`.
   - Merchant net: `subtotal + packaging - commission`.
4. **Delivery ledger settlement (strictly balanced `DR == CR`):**
   - `DR` `PROVIDER_CASH_IN_HAND:<provider_id>` = `total_paise`
   - `CR` `MERCHANT_PAYABLE:<outlet_id>` = `merchant_net_paise`
   - `CR` `PROVIDER_PAYABLE:<provider_id>` = `driver_earnings_paise`
   - `CR` `PLATFORM_REVENUE` = `commission_paise`
   - `CR` `GST_9_5_PAYABLE` = `gst_paise`
   - Driver `current_status` returns to `IDLE` and `cash_owed_paise` increments by `total_paise - driver_earnings_paise`.

---

## 7. Application Breakdown (What Each Screen Does)

### 7.1 Customer App ([`apps/customer-app`](file:///home/jpan/manipur/apps/customer-app))
- **Splash & Login ([`main.dart`](file:///home/jpan/manipur/apps/customer-app/lib/main.dart)):** Restores JWT session, bilingual toggle (`English` / `ꯃꯩꯇꯩꯂꯣꯟ`), 18+ & DPDP notice consent recording.
- **Responsive 5-Tab Shell:** Bottom `NavigationBar` on mobile, `NavigationRail` on wide screens (`≥ 760 px`), backed by one 2-second sync loop + `ValueNotifier` feeding the live Ride screen.
  - **Home ([`home_tab.dart`](file:///home/jpan/manipur/apps/customer-app/lib/screens/home_tab.dart)):** Brand logo, greeting, current location selector, unified search bar, active ride resume banner, live-only service cards (Ride always shown; Food/Parcel only shown when backend flag is ON), nearby live vehicle strip, popular Manipur destinations, recent places/trips, honest fare highlight, and quick support.
  - **Services ([`services_tab.dart`](file:///home/jpan/manipur/apps/customer-app/lib/screens/services_tab.dart)):** Shows only live backend-enabled services (zero placeholder cards) + support contact card.
  - **Bookings ([`bookings_activity_tabs.dart`](file:///home/jpan/manipur/apps/customer-app/lib/screens/bookings_activity_tabs.dart)):** Active ride + full ride history from `GET /api/v1/rides`, itemized receipt modal sheet, rating, help, and one-tap **Rebook**.
  - **Activity ([`bookings_activity_tabs.dart`](file:///home/jpan/manipur/apps/customer-app/lib/screens/bookings_activity_tabs.dart)):** Unified chronological feed of real rides, support tickets, and DPDP privacy requests with filter chips (`All`, `Rides`, `Support`, `Privacy`).
  - **Profile ([`profile_tab.dart`](file:///home/jpan/manipur/apps/customer-app/lib/screens/profile_tab.dart)):** Editable display name (`PATCH /api/v1/me`), language switcher, helpline & support, **DPDP Privacy Center** (`ACCESS`, `CORRECT`, `GRIEVANCE`, `DELETE`), and sign-out confirmation.
- **Ride Booking Flow ([`ride_booking_screen.dart`](file:///home/jpan/manipur/apps/customer-app/lib/screens/ride_booking_screen.dart), [`drop_pin_screen.dart`](file:///home/jpan/manipur/apps/customer-app/lib/drop_pin_screen.dart), [`destination_search_sheet.dart`](file:///home/jpan/manipur/apps/customer-app/lib/screens/destination_search_sheet.dart)):** Full-screen map-first booking with local GeoPackage layers, animated center-pin drag, GPS pickup, place search (local + FTS5/trigram + OSM + Google), draggable bottom sheet showing only currently available vehicle classes, and live active ride tracker (OTP, driver info, share link, cancel).
- **Food Delivery Flow ([`food_delivery_screen.dart`](file:///home/jpan/manipur/apps/customer-app/lib/screens/food_delivery_screen.dart)):** Live `LIVE`+`APPROVED` restaurants with opening hours & prep times → categorized menu with veg/non-veg dots, per-item prep times, sold-out states, and quantity controls → floating cart & checkout sheet with live quote breakdown & ETA → active order tracking with pickup OTP & cancel (auto-polls every 4 s).

### 7.2 Provider App ([`apps/provider-app`](file:///home/jpan/manipur/apps/provider-app))
Single codebase that routes dynamically by account role:
- **Delivery / Driver Interface (`PROVIDER`):**
  - **Home ([`dashboard_tab.dart`](file:///home/jpan/manipur/apps/provider-app/lib/screens/dashboard_tab.dart)):** Brand logo, verification chip, big **Online/Offline** duty toggle, today's stats strip (`Today ₹`, `Trips today`, `Rating`), cash-collection confirmation card, step-based **Active Ride** card (`I Have Arrived` → `4-digit OTP` → `Complete Trip`), **Active Food Job** card (`Verify Pickup OTP` → `Mark Delivered`), top live offer preview, and interactive `LiveMapCard` (tap anywhere to move GPS pin).
  - **Requests ([`requests_tab.dart`](file:///home/jpan/manipur/apps/provider-app/lib/screens/requests_tab.dart)):** Unified feed combining both **Ride Booking** and **Food Delivery** offers, with live badge count, terracotta food cards vs cobalt ride cards, and passive heads-up banner for orders still cooking (`upcomingPreparingCount`).
  - **Earnings ([`earnings_tab.dart`](file:///home/jpan/manipur/apps/provider-app/lib/screens/earnings_tab.dart)):** Today's net, all-time total, trips & rating, **Cash Owed Limit** progress bar (`₹1,000` cap with automatic pause), and fare/GST explainer.
  - **Docs ([`documents_tab.dart`](file:///home/jpan/manipur/apps/provider-app/lib/screens/documents_tab.dart)):** Compliance checklist for all 7 backend doc types (`DRIVING_LICENCE`, `RC`, `PERMIT`, `INSURANCE`, `PUCC`, `FITNESS`, `POLICE_CLEARANCE`) with stateful submission modal.
  - **Profile ([`provider_profile_tab.dart`](file:///home/jpan/manipur/apps/provider-app/lib/screens/provider_profile_tab.dart)):** Vehicle info, manual GPS coordinate update, language toggle, docs shortcut, support ticket dialog, emergency number (`112`), and logout.
- **Restaurant Portal (`MERCHANT_OWNER` / `MERCHANT_STAFF`, [`merchant_portal.dart`](file:///home/jpan/manipur/apps/provider-app/lib/screens/merchant_portal.dart)):**
  - **Orders:** Auto-polls every 3 s, badge for `PLACED` orders, prep-time chips (`15 / 20 / 25 / 35 min`) + **Accept / Reject**, **Mark Ready Now**, pickup OTP, assigned driver info.
  - **Menu:** Categorized dishes with veg/non-veg indicator, `₹` price, prep time, **In Stock / Sold Out** switch, inline **Edit** (price & prep time), **Delete**, **Add Item** dialog, and **Import CSV** dialog.
  - **Settings:** **Accepting Orders** Open/Closed switch, FSSAI & outlet status chips, editable **Opening/Closing Hours**, **Default Prep Time (min)**, **Packaging Fee (`₹`)**, language switch, and Sign Out.
  - **Self-Service Signup:** **Register a Restaurant** button directly on the login screen (`_RestaurantSignupScreen`).

### 7.3 Admin & Merchant Web Console ([`index.html`](file:///home/jpan/manipur/dev-server/public/index.html) & [`control.html`](file:///home/jpan/manipur/dev-server/public/control.html))
- **Role-aware:** Admins see all **7 tabs**; Restaurants (`MERCHANT_OWNER`/`MERCHANT_STAFF`) see only the **Restaurants & Food** tab (without admin FSSAI verify/suspend controls).
- **Self-service signup:** **Register Restaurant** toggle right on the sign-in card.
- **Inline embedded logo:** `assets/logo.png` embedded as a base64 data URI (header badge + favicon) because [`server.py`](file:///home/jpan/manipur/dev-server/server.py) serves raw HTML directly without a static image route.
- **Tabs:**
  1. **Monitor & Counters:** RAM, swap, disk, CPU load, uptime, latency, DB/WAL size, GMV, live connected clients, aggregate platform counters.
  2. **Controls & Flags:** Pause/resume `IMPHAL_CORE` zone + live toggle switches for all 6 feature flags.
  3. **Dispatch Board:** Unassigned rides (manual driver assign / cancel) and active trips.
  4. **Live Traffic & Events:** Latest 80 API requests (no payloads/PII), hot-reload/error events, recent audit log summary.
  5. **KYC & DPDP:** Approve/suspend providers, resolve DPDP data requests.
  6. **Restaurants & Food:** Live kitchen order board, register outlets, inline hours/prep editor, FSSAI verify/suspend, single + CSV bulk menu manager, inline price/prep edit, stock toggle, delete.
  7. **Ledger:** Read-only double-entry journal viewer with live `DR == CR` balance verification badge.

---

## 8. Database Schema (`manipur_dev.db` — 28 Tables, Migration v9)

| Domain | Tables |
|---|---|
| **Identity & Privacy** | `users`, `consent_records`, `data_requests`, `otp_challenges` |
| **Zones & Geo** | `service_zones`, `landmarks`, `geo_cache` |
| **Providers & KYC** | `providers`, `provider_documents` |
| **Ride-Hailing** | `fare_quotes`, `ride_bookings`, `dispatch_offers`, `trip_shares` |
| **Food Delivery** | `outlets`, `menu_items`, `food_orders`, `food_order_items`, `food_delivery_offers` |
| **Finance & Ledger** | `ledger_accounts`, `ledger_entries` *(immutable via SQLite triggers)*, `payment_orders`, `webhook_events` |
| **Ops, Safety & Audit** | `feature_flags`, `incidents`, `support_tickets`, `status_events`, `audit_logs`, `idempotency_keys` |

---

## 9. Complete API Surface (`dev-server/handlers.py`)

| Group | Key Endpoints |
|---|---|
| **System / Config** | `GET /api/v1/health`, `GET /api/v1/live-version`, `GET /api/v1/server/status`, `GET /api/v1/config/bootstrap` |
| **Auth** | `POST /api/v1/auth/login`, `POST /api/v1/auth/otp/request`, `POST /api/v1/auth/otp/verify`, `POST /api/v1/auth/refresh`, `POST /api/v1/auth/logout`, `POST /api/v1/merchant/signup` |
| **Profile & DPDP** | `GET /api/v1/me`, `PATCH /api/v1/me`, `POST /api/v1/me/consents`, `GET /api/v1/me/data-requests`, `POST /api/v1/me/data-requests` |
| **Geo & Maps** | `GET /api/v1/zones/resolve`, `GET /api/v1/locations/search`, `GET /api/v1/locations/reverse`, `GET /api/v1/locations/route`, `GET /api/v1/map/features` |
| **Rides (Customer)** | `POST /api/v1/rides/quotes`, `POST /api/v1/rides`, `GET /api/v1/rides/active`, `GET /api/v1/rides`, `GET /api/v1/rides/:id`, `POST /api/v1/rides/:id/cancel`, `POST /api/v1/rides/:id/rate`, `GET /api/v1/providers/nearby` |
| **Rides (Provider)** | `GET /api/v1/providers/me/status`, `POST /api/v1/providers/duty`, `POST /api/v1/providers/location`, `POST /api/v1/providers/location/batch`, `GET /api/v1/providers/earnings/summary`, `GET /api/v1/providers/offers`, `POST /api/v1/providers/offers/:id/accept`, `POST /api/v1/providers/offers/:id/decline`, `POST /api/v1/providers/rides/:id/arrived`, `POST /api/v1/providers/rides/:id/start`, `POST /api/v1/providers/rides/:id/complete`, `POST /api/v1/providers/rides/:id/confirm-cash` |
| **Provider KYC** | `POST /api/v1/providers/onboarding/register`, `GET /api/v1/providers/onboarding/documents`, `POST /api/v1/providers/onboarding/documents` |
| **Food (Customer)** | `GET /api/v1/food/outlets`, `GET /api/v1/food/outlets/:id/menu`, `POST /api/v1/food/quotes`, `POST /api/v1/food/orders`, `GET /api/v1/food/orders`, `GET /api/v1/food/orders/:id`, `POST /api/v1/food/orders/:id/cancel` |
| **Food (Merchant)** | `POST /api/v1/merchant/outlets`, `GET /api/v1/merchant/outlets`, `PATCH /api/v1/merchant/outlets/:id/status`, `GET /api/v1/merchant/outlets/:id/menu`, `POST /api/v1/merchant/outlets/:id/items`, `POST /api/v1/merchant/outlets/:id/items/bulk`, `POST /api/v1/merchant/outlets/:id/items/:itemId/stock`, `DELETE /api/v1/merchant/outlets/:id/items/:itemId`, `GET /api/v1/merchant/orders`, `POST /api/v1/merchant/orders/:id/accept`, `POST /api/v1/merchant/orders/:id/reject`, `POST /api/v1/merchant/orders/:id/ready` |
| **Food (Provider)** | `GET /api/v1/providers/food-offers`, `POST /api/v1/providers/food-offers/:id/accept`, `POST /api/v1/providers/food-offers/:id/decline`, `GET /api/v1/providers/food-jobs/active`, `POST /api/v1/providers/food-jobs/:id/pickup`, `POST /api/v1/providers/food-jobs/:id/deliver` |
| **Payments, Safety & Support** | `POST /api/v1/payments/orders`, `POST /api/v1/webhooks/payments/:gw`, `GET /api/v1/support/tickets`, `POST /api/v1/support/tickets`, `POST /api/v1/safety/share-trip`, `POST /api/v1/safety/sos` |
| **Admin / Ops** | `GET /api/v1/admin/server-condition`, `GET /api/v1/admin/dashboard`, `GET /api/v1/admin/analytics/kpis`, `PATCH /api/v1/admin/zones/:code/status`, `PATCH /api/v1/admin/feature-flags/:key`, `GET /api/v1/admin/dispatch/board`, `POST /api/v1/admin/rides/assisted`, `POST /api/v1/admin/rides/:id/assign-manual`, `POST /api/v1/admin/rides/:id/cancel`, `GET /api/v1/admin/providers/queue`, `POST /api/v1/admin/providers/:id/approve`, `POST /api/v1/admin/providers/:id/suspend`, `POST /api/v1/admin/outlets/:id/verify-fssai`, `GET /api/v1/admin/data-requests`, `POST /api/v1/admin/data-requests/:id/resolve`, `GET /api/v1/admin/ledger`, `POST /api/v1/admin/ledger/adjustments`, `GET /api/v1/admin/audit-logs`, `GET /api/v1/admin/incidents`, `GET /api/v1/admin/consents/export` |

---

## 10. Running, Hot-Reloading & Testing

### Launcher Commands
| Command | What It Starts |
|---|---|
| `./scripts/dev.sh` (or `./scripts/linux_dev.sh`) | API Server (`:8080`) + Control Room (`:8000`) + **Provider #1** (Delivery) + **Provider #2** (Restaurant, isolated session) + **Customer App** (built sequentially) |
| `./scripts/dev.sh fresh` | Stops previous processes, wipes & re-seeds DB cleanly, starts all services |
| `./scripts/dev.sh customer` | Server + Customer App only |
| `./scripts/dev.sh provider` | Server + Provider #1 (Delivery) only |
| `./scripts/dev.sh provider2` *(or `merchant` / `restaurant`)* | Server + Provider #2 (Restaurant) only |
| `./scripts/dev.sh test-iso` | Runs the 30-check isolated backend suite (`scripts/test_backend_isolated.py`) |
| `./scripts/dev.sh test-tax` | Runs the tax/GST matrix check (`scripts/test_tax_matrix.py`) |
| `./scripts/dev.sh test` | Runs live API integration tests against `:8080` (`scripts/test_api.py`) |

### Rebuild Offline Map / Places Databases
- **Places (`manipur_places.db`):** `python3 scripts/build_manipur_places.py`
- **Vector Map & Road Graph (`manipur_map.db`):** `python3 scripts/import_gpkg_map.py`

### Notable Current Status / Limitations
- **Parcel delivery** is feature-flagged and has a UI empty state, but server-side parcel quote/order creation is not yet implemented (`POST /api/v1/parcels/quotes` returns `[]`).
- **Online UPI gateway** webhook verification (HMAC-SHA256 + replay guard) and `payment_orders` exist, while client checkout flows currently default to `CASH`.
- **Uncommitted workspace changes:** The local GeoPackage import, UI redesigns, JIT food delivery, self-service Restaurant Portal, `provider1`/`provider2` logins, and updated launcher scripts are currently in your working tree on branch `main` (HEAD `8f312dc day-3`).

---

## 11. Internal Step-by-Step Execution Mechanics

### 11.1 Startup & Dual Hot-Reload Pipeline
1. **Launcher ([`scripts/linux_dev.sh`](file:///home/jpan/manipur/scripts/linux_dev.sh)):**
   - Parses mode (`both`, `fresh`, `customer`, `provider`, `provider2`). With `--fresh`, kills old PIDs from `/tmp/flutter_linux_*.pid`, kills `dev-server/server.py`, removes stale FIFOs/logs/isolated data dirs, and passes `--reset-db`.
   - Checks `GET http://127.0.0.1:8080/api/v1/health`; starts `dev-server/server.py` if not already running and waits until healthy.
   - Verifies each app's `linux/` desktop runner and `package_config.json` (running `flutter pub get` only when missing or outdated).
   - Starts a background **Python Dart file watcher** polling `packages/flutter-core/lib` and each active app's `lib/` every `0.25s`. After a `0.35s` debounce (staggered `0.35s` per app to limit CPU/RAM spikes), sends `SIGUSR1` to each running app PID for live hot-reload.
   - Builds and launches sequentially so Gradle/compilers never contend for RAM:
     1. **Provider #1 (`provider1`)** with `XDG_DATA_HOME=/tmp/manipur_provider1_data`, stdin FIFO `/tmp/manipur_driver_linux_in.fifo`, log `/tmp/manipur_driver_linux.log` (`[DRIVER]` prefix). Waits until Flutter logs readiness (`Flutter run key commands` / `A Dart VM Service` / `Syncing files to device`).
     2. **Provider #2 (`provider2`)** with `XDG_DATA_HOME=/tmp/manipur_provider2_data`, stdin FIFO `/tmp/manipur_provider2_linux_in.fifo`, log `/tmp/manipur_provider2_linux.log` (`[RESTAURANT]` prefix). Waits for startup.
     3. **Customer App** in the foreground with PID `/tmp/flutter_linux_customer.pid`.
   - On `EXIT`/`INT`/`TERM`, `cleanup()` closes FIFOs `8` & `9`, kills all background PIDs, and deletes temp PID/FIFO files.
2. **Backend hot-reloader ([`dev-server/server.py`](file:///home/jpan/manipur/dev-server/server.py)):**
   - Captures initial `mtime` of hot-reloadable files (`config.py`, `db.py`, `handlers.py`, `public/index.html`, `public/control.html`).
   - Background watcher thread polls `snapshot_mtimes()` continuously; when a file changes, reloads the Python module under `RELOAD_STATE["lock"]`, increments `generation`, records `last_reload`/`last_file`, and appends a `HOT_RELOAD` (or `HOT_RELOAD_ERROR`) event to `SERVER_EVENTS`.
   - Web Console compares `reload.generation` on each poll and calls `location.reload()` automatically when `index.html` or `control.html` changes.

### 11.2 HTTP Request Lifecycle (Every API Call)
1. `server.py` receives the HTTP request on `:8080` (API/Workbench) or `:8000` (Control Room).
2. `OPTIONS` immediately returns `204` with CORS headers (`Access-Control-Allow-Origin: *`, allowing `Authorization`, `Content-Type`, `Idempotency-Key`, `Accept-Language`, `X-App-Version`).
3. `GET /`, `/index.html`, `/control`, `/control.html`, `/workbench` read the HTML file **fresh from disk** with `Cache-Control: no-store`.
4. `GET /api/v1/server/status` builds live metrics directly from `build_server_status()` (memory/swap/disk, uptime, DB size, ride/provider/offer/ledger counts, recent requests, audit summary).
5. All other routes acquire the current `handlers` module reference and `reload_info`, increment `REQ_STATS["inFlight"]`, call `handlers.handle_request(method, raw_path, headers, raw_body, reload_info)`, serialize the JSON response, decrement `inFlight`, and push a metadata-only entry (`ts`, `port`, `method`, `path`, `status`, `ms` — zero payloads/PII) into `RECENT_REQUESTS`.
6. Inside `handlers.handle_request`:
   - Public routes (health, bootstrap, auth, geo/maps, food outlet/menu browse, payment webhook) run without JWT.
   - Protected routes verify the Bearer JWT signature, expiry, and revocation status, extracting `uid`, `role`, and `phone`.
   - Role checks enforce RBAC (`403 FORBIDDEN` on unauthorized roles) before touching records.
   - Responses are always wrapped in `{ "data": ..., "meta": { "serverTime": ..., "reload": ... } }` or `{ "error": { "code": ..., "message": ... } }`.

### 11.3 Real-Time Polling & Offline Caching Loop
| Client / Screen | Interval | Calls Made | Re-Entrancy / Efficiency Guard |
|---|---|---|---|
| Customer App (`main.dart`) | `2s` | `bootstrap()`, `searchLandmarks` (initial/empty), `getActiveRide()`, `getNearbyVehicles()` | `_syncing` flag; signature diff (`_lastBootstrapSig`, `_rideChanged`, `_nearbyListChanged`) skips redundant `setState` & cache writes |
| Customer Food Screen | `4s` | `getFoodOrders()` | Silent poll; only refreshes active orders |
| Provider App — Delivery (`main.dart`) | `2s` | `getProviderStatus()`, `getOffers()`, `getActiveFoodJob()`, `getFoodOffers()`, `getEarningsSummary()` | `_syncing` flag; skips `getOffers()` / `getFoodOffers()` when busy on an active ride or food job |
| Provider App — Restaurant (`merchant_portal.dart`) | `3s` | `getMerchantOrders(outletId)` | `_syncing` flag; menu loaded on demand & after edits |
| Admin / Merchant Web Console | `3s` | Admin: 8 parallel `Promise.all` calls; Merchant: `outlets` + `orders` | `state.busy` flag; auto-toggleable via `Auto: ON/OFF` button |

**Local `SharedPreferences` keys (Flutter):**
- Saved JWT token (`loadSavedToken` / `saveToken` / `clearToken`)
- `cached_bootstrap` (zone status, feature flags, geo flags, helpline)
- `cached_landmarks` (full offline landmark directory for weak-network startup)
- `recent_destinations` (up to 6 most recently chosen destinations)

### 11.4 Native GPS Platform Channel & Fallbacks
- [`device_location_service.dart`](file:///home/jpan/manipur/apps/customer-app/lib/device_location_service.dart) invokes `MethodChannel('com.manipur.superapp/location')` → `'getCurrentLocation'` with a `15s` timeout.
- On **Android**, returns `{ lat, lng, accuracyM }`, which the Customer App immediately reverse-geocodes via `GET /api/v1/locations/reverse`.
- On **Linux desktop** (no native GPS plugin), catches `MissingPluginException` and throws `DeviceLocationException('UNSUPPORTED', ...)`: silent on auto-startup, shows a friendly banner on manual tap so users can tap/drag the map or search instead.

### 11.5 Database Immutability Triggers (8 SQLite Triggers)
Enforced directly in SQLite inside [`dev-server/db.py`](file:///home/jpan/manipur/dev-server/db.py) so even direct SQL mutations cannot alter compliance or accounting history:
- `consent_records`: `trg_consent_no_update`, `trg_consent_no_delete`
- `ledger_entries`: `trg_ledger_no_update`, `trg_ledger_no_delete`
- `status_events`: `trg_status_no_update`, `trg_status_no_delete`
- `audit_logs`: `trg_audit_no_update`, `trg_audit_no_delete`

### 11.6 Edge Cases, Concurrency & Security Guards
- **Idempotency (`POST /api/v1/rides`, `POST /api/v1/food/orders`, `POST /api/v1/payments/orders`):** Stores `Idempotency-Key` + SHA-256 request hash in `idempotency_keys`. Exact retry replays original `201`; reused key with different body returns `409`.
- **Concurrent accept races (Rides & Food):** Both run inside `BEGIN IMMEDIATE` transactions with conditional `UPDATE ... WHERE provider_id IS NULL`. Only one driver wins (`200`), all competing offers become `CANCELLED`, and losers receive `409`.
- **Expired offer sweep:** Polls automatically sweep `SENT` offers past `expires_at` → `EXPIRED`; rides with no remaining offers/driver transition to `NO_PROVIDER_AVAILABLE`.
- **Cash-owed auto-pause:** Both ride and food dispatch exclude drivers with `cash_owed_paise >= MAX_CASH_OWED_PAISE` (`₹1,000`), and `POST /api/v1/providers/duty` blocks going online (`403 PAUSED_CASH_LIMIT`).
- **Pending/unapproved drivers & outlets:** Providers with `verification_status != 'APPROVED'` cannot go online (`403`) or receive offers. Restaurants with `fssai_status != 'APPROVED'` or `status != 'LIVE'` cannot appear in customer listings or accept orders.
- **Payment webhook safety (`POST /api/v1/webhooks/payments/:gw`):** Validates `X-Signature-HMAC` with constant-time `hmac.compare_digest` (`401` on mismatch) and deduplicates `eventId` in `webhook_events` to prevent replay double-crediting.
- **Geo caching:** Reverse-geocode and route responses cache both in memory (TTL) and persistently in SQLite `geo_cache`, while the GeoPackage graph caches in memory keyed by `manipur_map.db`'s `mtime_ns`.
- **Auth failure recovery:** Any `401` response in the Web Console calls `logoutAdmin()` automatically; Flutter session restore clears invalid tokens on startup and returns cleanly to Login.

