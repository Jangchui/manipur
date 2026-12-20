# Manipur Super-App — Session Handoff (Maps, Location Search & Performance)

**Date:** 2026-12-20  
**Commit:** `day-2` (following `day-1` / `e3e27e8`)  
**Scope:** Customer map experience, nearby available vehicles, current-location pickup, Uber/Rapido center-pin interaction, zero-cost Manipur location search & reverse geocoding (with optional Google Maps adapter), hot-reload performance fixes, and custom app logo & launcher icons.

---

## 1. Summary of Changes Made

### A. Nearby Available Vehicles on Customer Maps
- **Shared model & API client**
  - Added `NearbyVehicleModel` (with `shortLabel` helper) in `packages/flutter-core/lib/src/models.dart`.
  - Added `ManipurApiClient.getNearbyVehicles({required double lat, required double lng, int radiusM = 8000})` in `packages/flutter-core/lib/src/api_client.dart` calling `GET /api/v1/providers/nearby`.
- **Map markers & summary bar**
  - Added `nearbyVehicleIcon`, `nearbyVehicleColor`, and `NearbyVehicleMarkerBadge` in `packages/flutter-core/lib/src/widgets/live_map_card.dart` (category-distinct colors/icons: amber Auto, teal E-Rickshaw, violet Bike, navy Cab).
  - Rendered nearby vehicle markers on `LiveMapCard` with overlap separation (so a vehicle parked at the exact same coordinate as Pickup remains visible and tappable).
  - Added `_NearbyVehiclesBar` below `LiveMapCard` on `CustomerHomeScreen` (`apps/customer-app/lib/main.dart`) showing total count, category breakdown, and nearest ETAs.
  - Updated `DropPinScreen` (`apps/customer-app/lib/drop_pin_screen.dart`) to display and refresh nearby vehicles around the map center with a live count pill.
- **Backend flag alignment**
  - Updated `GET /api/v1/providers/nearby` in `dev-server/handlers.py` to hide `BIKE` vehicles when `bike_taxi_enabled` is false (matching `/api/v1/rides/quotes`).

### B. Current Location as Default Pickup (Zero New Pub/Gradle Dependencies)
- **Native Android GPS handler**
  - Added `ACCESS_COARSE_LOCATION` and `ACCESS_FINE_LOCATION` permissions to `apps/customer-app/android/app/src/main/AndroidManifest.xml`.
  - Implemented `MethodChannel("com.manipur.superapp/location")` in `apps/customer-app/android/app/src/main/kotlin/com/manipur/superapp/manipur_customer_app/MainActivity.kt` using Android `LocationManager`:
    - Requests runtime location permission (`onRequestPermissionsResult`).
    - Checks GPS / Network provider availability.
    - Uses `getCurrentLocation` on API 30+ and `requestSingleUpdate` on older APIs, with a `10 s` timeout and newest last-known-location fallback.
- **Dart service**
  - Created `apps/customer-app/lib/device_location_service.dart` (`DeviceLocationService.getCurrentLocation()`), returning `DeviceLocationFix` or throwing `DeviceLocationException` with clear messages for permission denial, disabled GPS, timeout, or unsupported platforms (e.g., Linux desktop without GeoClue).
- **Customer app integration**
  - Removed pre-selection of `lms.first` (`DM University Campus Gate`) as pickup in `_loadCachedFirst()` and `_loadAll()` in `apps/customer-app/lib/main.dart`.
  - Automatically runs `_useCurrentLocation(silent: true)` once via `WidgetsBinding.instance.addPostFrameCallback` in `initState()`.
  - Displays **`Detecting current location…`** while locating, **`Pickup Landmark (Current Location)`** once resolved, and a GPS button (`Icons.my_location_rounded`) beside Pickup.
  - Updated `DropPinScreen`'s `my_location` button to fetch real device GPS (falling back to the initial pin with a SnackBar when unavailable on Linux desktop).
  - Added nullable `focusVersion`, `focusLat`, and `focusLng` on `LiveMapCard` so GPS/dropdown/mode changes smoothly center the map camera.

### C. Uber / Rapido Fixed Center-Pin Map Interaction
- Replaced **click-to-drop** markers on customer maps with a **fixed animated center pin** (`centerPinMode: true` in `packages/flutter-core/lib/src/widgets/live_map_card.dart`):
  - The pin stays centered while dragging/panning the map underneath; lifts during drag and lands on release.
  - Debounces drag stop (`420 ms`, only when `hasGesture == true`) before calling `onCenterLocationChanged(lat, lng)`.
  - Hides the duplicate static pin for the active mode while keeping the other endpoint marker and connecting route polyline visible.
  - Disabled `FlutterMap` click-to-drop `onTap` and landmark tap jumping in customer home and `DropPinScreen`.
  - Left `provider-app` unchanged (uses `centerPinMode == null`).

### D. Customer Home Layout & High-Visibility Searchable Drop Bar
- Reordered `CustomerHomeScreen` (`apps/customer-app/lib/main.dart`) when no ride is active:
  1. **Ride** service selector bar
  2. **"Where are you going?"** card (Pickup + prominent Drop search bar + **Check Fare Quotes**)
  3. Feedback banners (`_infoMsg` / `_error`)
  4. Available ride quotes (shown immediately without scrolling past the map)
  5. `LiveMapCard` (Uber/Rapido center-pin drag)
  6. `_NearbyVehiclesBar`
- Removed default drop pre-selection (`_drop` starts empty with **`Search drop location…`**).
- Clear (`×`) button on the drop search bar clears both `_dropPin`, `_drop`, and `_quotes`.
- Added `_DestinationSearchSheet` modal bottom sheet:
  - Autofocused search input, immediate search on **Enter** (`onSubmitted`), `350 ms` debounce while typing.
  - Instant local filtering + live backend search (`/api/v1/locations/search`).
  - Proper loading state (**`Searching locations…`** instead of flashing "No matching locations found") and visible error messages (no silent `catch (_)`).
  - Category icons (hospital, market, airport, school, govt, hotel, transit, village, OSM, Google) and source pills (`OSM` / `Google`).
  - Selecting any external place (`source == 'google' || source == 'osm'` or `gplace:` / `osm:` ID) stores exact coords as `_dropPin` so quotes/bookings never fall back to Imphal center.
  - Explicit validation message in `_fetchQuotes()` when pickup or destination is unset.

### E. ₹0/Month Open-Source Location Stack (with Optional Google Maps Adapter)
All backend changes are in **hot-reloadable** files (`dev-server/config.py`, `dev-server/db.py`, `dev-server/handlers.py`):

- **Expanded Manipur dataset (`18 → 75` verified landmarks)** in `dev-server/db.py`:
  - Added Imphal neighborhoods, hospitals (Shija, Sky), High Court, Lamphel DC, temples (Govindajee, Sana Konung), hotels (Classic Grande), ISBT, NIT Manipur, and district HQs/towns (`Tamenglong`, `Noney`, `Haochong`, **`Nagajeng (Nagacheng Village)`**, `Kangchup`, `Ukhrul`, `Senapati`, `Churachandpur`, `Chandel`, `Moreh`, `Jiribam`, `Kangpokpi`, `Wangjing`, `Kumbi`, `Sugnu`, `Thoubal`, `Bishnupur`, `Moirang/Loktak Lake`, `Kakching`, `Lamsang`, `Yairipok`, etc.).
  - Bumped `MIGRATION_VERSION = 7` so existing DBs automatically ingest all 75 landmarks via `INSERT OR IGNORE` without wiping data.
- **Persistent SQLite `geo_cache` table** in `dev-server/db.py`:
  - Persists live search & reverse-geocode results across restarts and enables offline reuse after first lookup.
- **4-tier provider-agnostic `GeoAdapter`** in `dev-server/handlers.py`:
  - **Search order (`GET /api/v1/locations/search`):**
    1. **Local SQLite (75 landmarks)** — multi-word token matching (ignores generic qualifiers like `village`, `bazar`, `leikai`, `colony`, `town`), instant & offline.
    2. **Google Places Text Search** — *only* if `GOOGLE_MAPS_API_KEY` is set (optional).
    3. **Komoot Photon fuzzy OSM search** — free, no API key, diacritic/typo-tolerant, scoped strictly to Manipur (`bbox=92.95,23.80,94.80,25.70`) and biased to Imphal center. Strips trailing qualifiers so **`nagacheng village` → `Nagajeng` (`Haochong Subdivision, Manipur`)**.
    4. **OpenStreetMap Nominatim** — exact-match fallback (rate-limited to 1 req/s).
  - **Reverse geocode order (`GET /api/v1/locations/reverse`):**
    1. Local landmark snap (`<= 120 m`)
    2. Google Geocoding (if key set)
    3. **Komoot Photon reverse** (fast, free, no 1 s cap)
    4. Nominatim reverse fallback
    5. Nearest local landmark within `1.5 km`
  - **Config & metadata:**
    - Added env vars in `dev-server/config.py`: `GOOGLE_MAPS_API_KEY`, `GEO_PROVIDER`, `IMPHAL_CENTER_LAT`, `IMPHAL_CENTER_LNG`, `GOOGLE_GEO_RADIUS_M`, `GOOGLE_GEO_TIMEOUT_S`, `OSM_NOMINATIM_ENABLED`, `OSM_NOMINATIM_USER_AGENT`, `OSM_VIEWBOX_MANIPUR`.
    - `GET /api/v1/config/bootstrap` exposes non-secret `geo` metadata (`provider`, `googlePlacesEnabled`, `osmSearchEnabled`, `landmarkCount`).
  - **Important note on API keys:** Users never need their own API key. If you later add a `GOOGLE_MAPS_API_KEY`, keep it only in your server environment (`GOOGLE_MAPS_API_KEY="YOUR_KEY" ./scripts/linux_dev.sh customer`).
  - **Offline landmark cache** in `packages/flutter-core/lib/src/api_client.dart` now preserves `category` and `source`.

### F. Hot-Reload & Idle CPU Performance Fixes
- **Skipped no-op polling rebuilds & disk writes** in `apps/customer-app/lib/main.dart`:
  - `_loadAll()` now diffs `bootstrap` values, active ride state/driver coordinates, and nearby vehicle positions — skipping both `cacheBootstrap()` (`SharedPreferences` write) and `setState()` when unchanged.
- **Removed 75 heavy `Tooltip` widgets from static map dots** in `packages/flutter-core/lib/src/widgets/live_map_card.dart` and `apps/customer-app/lib/drop_pin_screen.dart`.
- **Cached static landmark `Marker` list** in `_LiveMapCardState` (rebuilt only when `landmarks` or `centerPinMode` changes).
- **Debounced & staggered hot-reload watcher** in `scripts/linux_dev.sh`:
  - Uses `st_mtime_ns`, ignores dotfiles, debounces `0.35 s`, enforces `0.8 s` per-app cooldown, and staggers `SIGUSR1` by `0.35 s` across apps when shared `flutter-core` files change.

### G. Custom Brand Logo & Android Launcher Icons
- Source logo placed at `assets/logo.png` (`500×486` PNG) and copied to `packages/flutter-core/assets/logo.png` (declared under `flutter.assets` in `packages/flutter-core/pubspec.yaml` so both apps share one bundled asset).
- Added reusable `ManipurTheme.brandLogo({size, padding, shadow})` in `packages/flutter-core/lib/src/theme.dart` with a crisp white circular frame so the outer blue ring and side dots never clip.
- Integrated into:
  - **Customer app** (`apps/customer-app/lib/main.dart`): loading splash, login hero badge, and AppBar title.
  - **Provider app** (`apps/provider-app/lib/main.dart`): login hero badge and AppBar title.
- Generated square white-padded Android `ic_launcher.png` files via `ffmpeg` across all 5 densities (`mdpi` 48 px, `hdpi` 72 px, `xhdpi` 96 px, `xxhdpi` 144 px, `xxxhdpi` 192 px) for both `apps/customer-app/android/app/src/main/res/mipmap-*/` and `apps/provider-app/android/app/src/main/res/mipmap-*/`.
- Visually verified `mipmap-xxxhdpi/ic_launcher.png` (sharp, centered, unclipped).

---

## 2. Modified & Added Files

- `assets/logo.png` *(new)*
- `packages/flutter-core/assets/logo.png` *(new)*
- `packages/flutter-core/pubspec.yaml`
- `packages/flutter-core/lib/src/api_client.dart`
- `packages/flutter-core/lib/src/models.dart`
- `packages/flutter-core/lib/src/theme.dart`
- `packages/flutter-core/lib/src/widgets/live_map_card.dart`
- `apps/customer-app/android/app/src/main/AndroidManifest.xml`
- `apps/customer-app/android/app/src/main/kotlin/com/manipur/superapp/manipur_customer_app/MainActivity.kt`
- `apps/customer-app/android/app/src/main/res/mipmap-*/ic_launcher.png` *(5 densities)*
- `apps/customer-app/lib/device_location_service.dart` *(new)*
- `apps/customer-app/lib/drop_pin_screen.dart`
- `apps/customer-app/lib/main.dart`
- `apps/provider-app/android/app/src/main/res/mipmap-*/ic_launcher.png` *(5 densities)*
- `apps/provider-app/lib/main.dart`
- `dev-server/config.py`
- `dev-server/db.py`
- `dev-server/handlers.py`
- `scripts/linux_dev.sh`
- `docs/SESSION_HANDOFF.md` *(new)*

---

## 3. Crucial Gotchas / Rules for Continuing

1. **Flutter hot-reload safety:** Never add a new **non-nullable** field to a `StatefulWidget` that is already mounted (like `LiveMapCard`). Earlier, adding `final int focusVersion = 0;` crashed mounted widgets during hot reload with `_TypeError: type 'Null' is not a subtype of type 'int'`. Always make newly added widget/state fields **nullable** (or do a Hot Restart `R`).
2. **Low-RAM machine (~7.6 GiB):**
   - Do **not** launch the Android emulator unless explicitly requested.
   - Prefer `./scripts/linux_dev.sh customer` when only working on the customer app (halves RAM/CPU vs running both apps).
   - Run `flutter analyze` / `flutter build` for one app at a time.
3. **Analyzing `packages/flutter-core`:** Use customer-app's package config:
   ```bash
   /home/jpan/flutter/bin/dart analyze --packages=apps/customer-app/.dart_tool/package_config.json packages/flutter-core/lib
   ```
4. **Google Maps vs OSM:**
   - Do **not** scrape `mt*.google.com` tiles (violates Google Maps Platform ToS).
   - `google_maps_flutter` does not support Linux desktop (only Android/iOS/Web).

---

## 4. Verification Already Completed

- **Backend isolated suite:** `python3 scripts/test_backend_isolated.py` → **30 passed, 0 failed**.
- **Live API checks (`http://127.0.0.1:8080`):**
  - `bootstrap.geo` → `provider: 'osm+local'`, `landmarkCount: 75`, `googlePlacesEnabled: false`, `osmSearchEnabled: true`.
  - `nagacheng village` → `Nagajeng (Nagacheng Village)` (`local`).
  - `nagaching`, `rims lamphel`, `shija langol`, `moreh`, `jiribam`, `kangchup`, `haochong`, `noney`, `ukhrul`, `khongjom`, `wangjing`, `kumbi`, `sugnu`, `kangpokpi` → verified results.
  - Reverse `24.8250, 93.9300` → `Lamphelpat, Imphal` (`osm`).
  - SQLite `geo_cache` persisted live results.
- **Nearby vehicles tests:** Verified opaque hashed IDs (zero PII), `bike_taxi_enabled` flag filtering, radius check, and offline/BUSY exclusion.
- **Static analysis:**
  - `dart analyze` on `packages/flutter-core/lib`: **0 errors, 0 warnings** (3 pre-existing SDK deprecation infos).
  - `flutter analyze apps/customer-app`: **0 errors, 0 warnings** (8 pre-existing deprecation infos).
  - `flutter analyze apps/provider-app`: **0 errors** (1 pre-existing `_providerId` warning, 2 deprecation infos).
  - `bash -n scripts/linux_dev.sh`: OK.
  - `AndroidManifest.xml`: valid XML.

---

## 5. Not Yet Verified & Recommended Next Steps

1. **Android GPS & launcher icon end-to-end test:** Run on a physical Android device (or emulator when explicitly desired) to verify the Gradle/Kotlin build of `MainActivity.kt`, runtime permission prompt, live GPS pickup auto-detection, and updated launcher icons.
2. **Linux desktop full rebuild:** Stop and restart `./scripts/linux_dev.sh` (or `./scripts/linux_dev.sh customer`) once so Flutter bundles the new `packages/manipur_core/assets/logo.png` asset and activates the debounced hot-reload watcher.
3. **Optional future enhancements:**
   - Add Saved Places (Home / Work) and recent drop searches in `SharedPreferences` (₹0, works offline, cuts live search calls).
   - Add real road-routing geometry (e.g., free OSRM demo only for testing, or self-hosted OSRM/Valhalla/Photon on a small VPS for production traffic).
   - Fix the 2-line pre-existing `unused_field` warning for `_providerId` in `apps/provider-app/lib/main.dart` and migrate `DropdownButtonFormField.value` → `initialValue`.
