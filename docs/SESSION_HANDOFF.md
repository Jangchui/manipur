# Manipur Super-App — Session Handoff (Road Routing, Offline Manipur Places & Map UX)

**Date:** 2026-12-21  
**Commit:** `day-3` (following `day-2` / `d3f7ccd` and `day-1` / `e3e27e8`)  
**Scope:** Shortest-road-route pathway optimization (replacing straight lines), ₹0 offline detailed Manipur places database (OpenStreetMap + Wikidata + India Post PIN codes), phonetic/fuzzy/PIN search & offline reverse geocoding, OpenStreetMap tile fix (avoiding CARTO API-key watermark), and pin-locking UX after drop selection.

---

## 1. Summary of Changes Made (Day 3)

### A. Shortest Road-Route Optimization (Not Straight-Line / Not Fastest-Only)
All backend changes are in **hot-reloadable** files (`dev-server/config.py`, `dev-server/handlers.py`):

- **Config (`dev-server/config.py`)**
  - Added `OSRM_ENABLED` (`1`), `OSRM_BASE_URL` (`https://router.project-osrm.org`), `OSRM_PROFILE` (`driving`), and `OSRM_TIMEOUT_S` (`4.0`).
- **Backend routing adapter (`dev-server/handlers.py`)**
  - Added `get_shortest_road_route(p_lat, p_lng, d_lat, d_lng, store, conn)`:
    - Optional Google Directions tier (`GOOGLE_MAPS_API_KEY`, disabled/empty by default — ₹0).
    - **OSRM** tier (`alternatives=true&geometries=geojson&overview=full&steps=false`): always selects the route with **minimum road distance** (`min(candidates, key=lambda c: c[0])`), **not** fastest duration and **not** straight-line distance.
    - Flips OSRM `[lng, lat]` GeoJSON coordinates to `[lat, lng]`; includes Google encoded polyline decoder.
    - Caches verified road routes in memory and SQLite `geo_cache` (fallback responses are never persisted). Includes a `15 s` upstream failure backoff so offline tests fail fast.
  - Added public endpoint `GET /api/v1/locations/route?pickupLat=...&pickupLng=...&dropLat=...&dropLng=...` with numeric & range validation.
  - Exposed `geo.osrmRoutingEnabled` in `GET /api/v1/config/bootstrap`.
  - Updated `POST /api/v1/rides/quotes` and `POST /api/v1/admin/rides/assisted` to use shortest road route distance (and road ETA on quotes), returning `straightDistanceM`, `distanceSource`, and `isRoadRoute`.
- **Shared Flutter client & map rendering**
  - Added `RoutePathModel` in `packages/flutter-core/lib/src/models.dart`.
  - Added `ManipurApiClient.getRoadRoute(...)` in `packages/flutter-core/lib/src/api_client.dart`.
  - Updated `LiveMapCard` in `packages/flutter-core/lib/src/widgets/live_map_card.dart` with nullable `apiClient` and `routeFetcher` props (and nullable state fields for hot-reload safety):
    - Debounces (`180 ms`), caches verified road routes in memory, and drops stale async responses.
    - Draws a crisp white-bordered road polyline and fits camera bounds (`fit_screen`) to the full road path.
    - Never draws a solid straight line disguised as a road route while loading or on error; renders a dashed line only on explicit backend fallback (`isRoadRoute: false`) with a compact status pill (`<km> km road • ~<min> min`, `Finding shortest road route…`, `~<km> km est. (offline)`, or `Road route unavailable`).
  - Wired `apiClient: widget.api` in `apps/customer-app/lib/main.dart` and `apiClient: _api` in `apps/provider-app/lib/main.dart`.

### B. ₹0 Detailed Offline Manipur Places Database (`3,399` Places)
- Added reusable zero-dependency builder script `scripts/build_manipur_places.py` (pure-Python streaming `.osm.pbf` parser + Wikidata merger + India Post PIN enricher).
- Built `dev-server/data/manipur_places.db` (**1.52 MB**, gitignored under `dev-server/data/*.db`) merging:
  - **OpenStreetMap Manipur** (`manipur-latest.osm.pbf`, clipped strictly to Manipur `OSM relation/2027869` polygon — 6,335 vertices).
  - **Wikidata Manipur** (hierarchy + bounding-box SPARQL exports, adding **633** verified places plus official **Meitei Mayek** `mni` labels and alternate spellings).
  - **India Post Manipur** (**703** official `795xxx` PIN code & district enrichments only — placeholder/centroid coordinates in public CSVs were intentionally skipped).
  - Normalized obvious OSM locality typos (e.g., `Impal` → `Imphal`) during build.
- Breakdown: `1,598` villages/hamlets, `353` hospitals/clinics/pharmacies, `332` other named places, `260` roads, `244` landmarks/lakes/peaks/bridges, `141` govt/military offices, `95` localities/colonies, `69` temples/churches/mosques, `61` schools/colleges/universities, `51` transit stations/stops, `45` food spots, `42` hotels, `36` towns, `15` banks, `15` shops, `14` markets, `12` fuel stations, `9` airports/helipads, `7` cities.
- Indexed with **SQLite FTS5 (`unicode61 remove_diacritics 2`) + trigram FTS5 + phonetic key + `idx_places_lat_lng`**.

### C. Search Optimization & Offline Reverse Geocoding
- **Backend (`dev-server/handlers.py`)**
  - Multi-stage offline search over `manipur_places.db` (**~6–16 ms/query**): FTS5 prefix + phonetic → trigram substring → broad OR FTS → major-hub (`CITY`/`TOWN`/`AIRPORT`) typo pool → bounded edit-distance fuzzy scan.
  - Added Manipuri/Indian transliteration normalization (`ch/j`, `kh/k`, `ph/f`, `sh/s`, `bazaar/bazar`, `keithel/keithal`, `ei/ai/ee/oo`, double letters).
  - Ranked scoring (exact > base name without parentheses > prefix > word prefix > phonetic > bounded fuzzy > locality, with curated landmark and city/airport/town boosts).
  - Kept free Photon / Nominatim online fallback for missing spots (capped at 35 ranked, deduplicated results).
  - Added offline reverse geocoding (`_reverse_manipur_places_db`) in `GET /api/v1/locations/reverse` (220 m snap + 1.5 km `Near ...` fallback).
  - Exposed `geo.offlinePlacesEnabled` and `geo.placesDbCount` in `GET /api/v1/config/bootstrap` and search responses.
- **Customer app (`packages/flutter-core`, `apps/customer-app/lib/main.dart`)**
  - Added nullable `altSpellings` on `LandmarkModel` and preserved it in offline landmark cache (`api_client.dart`).
  - Upgraded `_DestinationSearchSheet` with tokenized/ranked instant local filtering (including `altSpellings`), `220 ms` debounce, category icons (`ROAD`, `CITY`, `TOWN`, `LOCALITY`, `TEMPLE`, `BANK`, `FUEL`, `FOOD`, `SHOP`, etc.), and header badge showing `placesDbCount + landmarks.length`.

### D. Map Tiles Fix (CARTO Watermark Removed — 100% Free OSM)
- Verified that CARTO (`basemaps.cartocdn.com`) now serves an **`API KEY REQUIRED`** (`carto.com/basemaps/apikey`) watermark PNG with HTTP 200 (2,049 bytes).
- Reverted both `LiveMapCard` (`packages/flutter-core/lib/src/widgets/live_map_card.dart`) and `DropPinScreen` (`apps/customer-app/lib/drop_pin_screen.dart`) to **OpenStreetMap standard tiles** (`https://tile.openstreetmap.org/{z}/{x}/{y}.png`, `maxNativeZoom: 19`, **₹0, no API key**).
- Visually verified a live Imphal/Singjamei tile (`14/12467/7027.png`, 27 KB, full streets/labels, no watermark).
- Confirmed zero remaining `cartocdn` / `CARTO` references in app/package source files.

### E. Map Pin-Locking UX After Drop Point Is Set
- `apps/customer-app/lib/main.dart`:
  - Added nullable `_pinEditUnlocked` (hot-reload safe) plus `_hasDrop` and `_isCenterPinActive`.
  - Once a drop point is set (via search, full map picker, or pin drop), center-pin drag mode turns off so panning/zooming moves the map freely without altering pickup or drop.
  - Added guards in `_handleHomeCenterChanged` so late/in-flight drag callbacks cannot overwrite pins while locked or after mode switches.
  - Tapping the **Pickup** or **Drop** pill on the map (`_switchHomePinMode`)—or clearing Pickup (`×`)—unlocks center-pin dragging manually.
  - Setting Pickup via GPS, dropdown, or full map while drop is already set keeps panning locked.
- `packages/flutter-core/lib/src/widgets/live_map_card.dart`:
  - Cancels pending `_centerDebounce` and resets `_isDraggingMap = false` whenever `centerPinMode` transitions from `true` to `false`.

---

## 2. Modified & Added Files (Day 3)

- `scripts/build_manipur_places.py` *(new)*
- `dev-server/config.py`
- `dev-server/handlers.py`
- `dev-server/data/manipur_places.db` *(generated locally, gitignored)*
- `packages/flutter-core/lib/src/models.dart`
- `packages/flutter-core/lib/src/api_client.dart`
- `packages/flutter-core/lib/src/widgets/live_map_card.dart`
- `apps/customer-app/lib/drop_pin_screen.dart`
- `apps/customer-app/lib/main.dart`
- `apps/provider-app/lib/main.dart`
- `docs/SESSION_HANDOFF.md`

---

## 3. Earlier Foundations (Day 2 Summary)

- Nearby available vehicle markers + overlap separation + `_NearbyVehiclesBar`.
- Native Android `MethodChannel("com.manipur.superapp/location")` GPS auto-detection (`device_location_service.dart`, `MainActivity.kt`).
- Uber/Rapido fixed center-pin interaction + `_DestinationSearchSheet` + 75 curated Manipur landmarks + SQLite `geo_cache`.
- Custom brand logo (`packages/flutter-core/assets/logo.png`) + Android launcher icons (all 5 densities for both apps).
- Debounced/staggered Linux hot-reload watcher (`scripts/linux_dev.sh`) and idle CPU/disk write optimizations.

---

## 4. Crucial Gotchas & Rules

1. **Zero-cost stack:** Keep `GOOGLE_MAPS_API_KEY` empty (everything active is ₹0/month with no API key: OSM tiles, OSRM routing, Photon/Nominatim fallback, local `manipur_places.db`). Do **not** use `basemaps.cartocdn.com` (requires API key watermark) or scrape `mt*.google.com` tiles (violates ToS).
2. **Rebuilding `manipur_places.db`:** Because `dev-server/data/*.db` is gitignored, regenerate it on a new machine using `scripts/build_manipur_places.py --pbf <manipur-latest.osm.pbf> --boundary <manipur_boundary.json> [--wikidata ...] [--post-csv ...] --out dev-server/data/manipur_places.db`. (Fast Manipur-only OSM PBF host: `https://download.openstreetmap.fr/extracts/asia/india/manipur-latest.osm.pbf`, ~6.6 MB.)
3. **Google Maps caching note:** If a paid `GOOGLE_MAPS_API_KEY` is ever enabled in production, disable persistent SQLite `geo_cache` writes for Google Directions (`groute`) to comply with Google Maps Platform caching terms.
4. **Flutter hot-reload safety:** Always keep newly added fields on already-mounted `StatefulWidget`s / `State`s (like `LiveMapCard`, `_CustomerHomeScreenState`) **nullable**.
5. **Low-RAM machine (~7.6 GiB):** Do not launch the Android emulator unless explicitly requested; run `flutter analyze` / `flutter build` one app at a time.
6. **Analyzing `packages/flutter-core`:**
   ```bash
   /home/jpan/flutter/bin/dart analyze --packages=apps/customer-app/.dart_tool/package_config.json packages/flutter-core/lib
   ```

---

## 5. Verification Completed (Day 3)

- **Backend isolated suite:** `python3 scripts/test_backend_isolated.py` → **30 passed, 0 failed**.
- **Shortest road-route unit tests:** **14 passed, 0 failed** (mocked OSRM & Google multi-route selection picking shorter road distance over faster duration, GeoJSON `[lng,lat]` flip, Google polyline decoding, RAM + SQLite caching, fallback not persisted, coord validation, quotes integration, bootstrap flag).
- **Live `dev-server` checks (`http://127.0.0.1:8080`):**
  - `bootstrap.geo` → `provider: 'osm+local'`, `googlePlacesEnabled: false`, `osmSearchEnabled: true`, `osrmRoutingEnabled: true`, `offlinePlacesEnabled: true`, `placesDbCount: 3399`, `landmarkCount: 75`.
  - `/api/v1/locations/route` (Kangla → Airport) → `provider: 'osrm'`, `isRoadRoute: true`, `distanceM: 8718`, `straightDistanceM: 6912`, `etaMin: 11`, `115` road points.
- **Offline search verification (`GEO_PROVIDER=local`, `3,399` places, ~6–16 ms/query):**
  - Typos & transliteration: `impal` → `Imphal`, `airpot` → `Imphal International Airport`, `ukhrl` → `Ukhrul`, `senapti` → `Senapati`, `kakchng` → `Kakching`, `churachandpr` → `Churachandpur`, `keisampat` → `Keishampat Junction`, `nagaching` → `Nagajeng (Nagacheng Village)`, `porompt` → `JNIMS Hospital Porompat`, `singjmei` → `Singjamei Chingamakha`.
  - PIN codes: `795001` → `Imphal`, `795138` → `Thoubal`, `795142` → `Ukhrul`.
  - Wikidata/OSM additions: `wangoi`, `loktak`, `shirui`, `tiddim road` all ranked #1.
- **Map tiles:** Visually verified live OSM tile `https://tile.openstreetmap.org/14/12467/7027.png` (27 KB, Singjamei/Imphal, no watermark).
- **Static analysis:**
  - `dart analyze packages/flutter-core/lib`: **0 errors, 0 warnings** (3 pre-existing `package:flutter/material.dart` infos).
  - `flutter analyze apps/customer-app`: **0 errors, 0 warnings** (8 pre-existing infos).
  - `flutter analyze apps/provider-app`: **0 errors** (1 pre-existing `_providerId` warning, 2 pre-existing infos).

---

## 6. Recommended Next Steps

1. **End-to-end visual check:** Do a Hot Restart (`R`) in both running apps and verify live OSM tiles, shortest road route polyline/distance pill, PIN/typo search, and locked pins after drop selection.
2. **Android device test:** Verify GPS auto-pickup (`MainActivity.kt`), permissions, launcher icons, and routing on a physical Android phone.
3. **Production routing:** For high traffic, replace the public `OSRM_BASE_URL` demo server with a self-hosted OSRM/Valhalla instance loaded with `manipur-latest.osm.pbf`.
4. **Optional cleanups:**
   - Remove the unused optional Google Maps code paths if staying permanently 100% open-source.
   - Add Saved Places (Home / Work) and recent searches in `SharedPreferences`.
   - Clean up the pre-existing `_providerId` warning (`apps/provider-app/lib/main.dart`) and `DropdownButtonFormField.value` → `initialValue` deprecation infos.
