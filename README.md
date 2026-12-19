# Manipur Super-App (Android-First)

Phased hyperlocal **Android-first** services platform for Manipur (**Ride booking first**, followed by **Food delivery** and **Parcel/courier** on one shared platform), backed by one shared API + Admin/Ops web panel, built directly inside this project directory.

## Project Structure
- `apps/customer-app/` — **Flutter Android App (Customer)** (English + Meitei Mayek, DPDP consent, landmark picker, quotes, active ride OTP, offline/zone-pause banner)
- `apps/provider-app/` — **Flutter Android App (Driver / Delivery Partner)** (Duty toggle, incoming offers, atomic accept, arrived, OTP start, complete trip)
- `packages/flutter-core/` — Shared Dart API client, models, theme (`NotoSansMeeteiMayek`), bilingual strings, offline banner
- `dev-server/` — Local PC backend API server (zero-install Python 3 + SQLite mirroring `/api/v1`, immutable ledger, atomic dispatch, hot-reload). *Note: `dev-server/public/index.html` is only an optional API debug console — **the product is the Android app**, not a web app.*
- `scripts/` — `linux_dev.sh` (low-RAM Linux desktop runner, default — no emulator/Gradle), `android_dev.sh` (Android device/emulator runner + auto hot-reload), `dev.sh` (wrapper for Linux / Android / server / tests)
- `infra/` — Production-target PostgreSQL 16 + PostGIS + Redis 7 + MinIO Docker Compose & SQL migration
- `docs/` — Full 8-document engineering & compliance specification suite

## Source Plan Documents
- [manipur_super_app_execution_blueprint.pdf](./manipur_super_app_execution_blueprint.pdf) — Primary product, engineering & operations execution blueprint (17 Dec 2026)
- [deep-research-report.md](./deep-research-report.md) — Manipur market research, UX principles & pilot context

## Engineering & Specification Suite (`docs/`)

| # | Document | Purpose |
|---|---|---|
| 0 | [00_DECISIONS_AND_COMPLIANCE_REGISTER.md](./docs/00_DECISIONS_AND_COMPLIANCE_REGISTER.md) | Locked baseline decisions, open confirmations, late-2026 regulatory/market updates & compliance launch gates |
| 1 | [01_MASTER_PRD.md](./docs/01_MASTER_PRD.md) | Full product requirements across all 4 interfaces, 3 service domains, offline/shutdown & DPDP requirements |
| 2 | [02_SYSTEM_ARCHITECTURE.md](./docs/02_SYSTEM_ARCHITECTURE.md) | NestJS modular monolith (10 modules), Flutter/Next.js repo layout, atomic dispatch, double-entry ledger, security |
| 3 | [03_DATABASE_ERD_AND_DATA_DICTIONARY.md](./docs/03_DATABASE_ERD_AND_DATA_DICTIONARY.md) | PostgreSQL 16 + PostGIS schema, Mermaid ERD, immutable ledger, partitions & indexes |
| 4 | [04_API_SPECIFICATION.md](./docs/04_API_SPECIFICATION.md) | `/api/v1` REST contracts, WebSocket events, idempotency, webhooks, offline sync & DLT SMS templates |
| 5 | [05_UI_UX_SPECIFICATION.md](./docs/05_UI_UX_SPECIFICATION.md) | Design system, Meitei Mayek/Bengali/English typography, audio hints, screen inventories & shutdown UX |
| 6 | [06_DEVELOPMENT_BACKLOG_AND_SPRINT_PLAN.md](./docs/06_DEVELOPMENT_BACKLOG_AND_SPRINT_PLAN.md) | Epics, 10 two-week sprints, DoR/DoD & team allocation |
| 7 | [07_QA_DEPLOYMENT_AND_OPS_PLAN.md](./docs/07_QA_DEPLOYMENT_AND_OPS_PLAN.md) | Test strategy, CI/CD, DR/rollback, Control-Room SOP, Internet-Shutdown Playbook, First-30-Days checklist & Release Gates |

## Target Stack (Baseline)
- **Mobile:** Flutter (Android first — Customer, Provider, Merchant apps + shared `flutter-core`)
- **Admin / Ops Web:** Next.js / React (role-based, MFA enforced)
- **Backend:** NestJS / TypeScript modular monolith + BullMQ workers
- **Data & Infra:** PostgreSQL 16 + PostGIS, Redis 7, private S3-compatible storage, Docker, India region (`ap-south-1`), Sentry + OpenTelemetry

## Run on Your PC (Android-First + Live Hot-Reload)

Already detected on this PC:
- **Flutter:** `/home/jpan/flutter` (`3.50.3` stable, Dart `3.14.3`)
- **JDK:** `/home/jpan/Android/jdk` (OpenJDK 21 LTS)
- **Android SDK:** `/home/jpan/Android/Sdk` (`android-35`, `android-36`, AVD: `control_pixel`)

`./scripts/android_dev.sh` auto-loads those paths, starts your PC backend API (`:8080`), boots `control_pixel` if no phone is plugged in, runs the Android app, and **auto hot-reloads on every `.dart` save** (zero restarts!):

```bash
# Default (LOW RAM): starts server (:8080 API/workbench + :8000 Control Room)
# + Driver/Provider app + Customer app as native Linux windows (built sequentially; no emulator/Gradle)
./scripts/dev.sh

# Start FRESH: stop old server/apps, clear stale logs/FIFOs, wipe & re-seed DB, launch all 3
./scripts/dev.sh fresh

# Or launch just one app alongside the server (add --fresh to reset)
./scripts/dev.sh customer
./scripts/dev.sh provider

# Android emulator / physical phone (heavier — use only when testing Android-specific behavior)
./scripts/dev.sh android-customer http://10.0.2.2:8080
./scripts/dev.sh android-provider http://10.0.2.2:8080
./scripts/dev.sh android            # Server + emulator + both apps (high RAM)

# Physical Android phone on same Wi-Fi
./scripts/dev.sh android http://<YOUR_PC_LAN_IP>:8080
```

### Local PC Backend Test Server & API Tests (Runs Right Now, Zero Install)
```bash
# 1. Start your PC backend API server (live hot-reload ON — no restart needed!)
./scripts/dev.sh start

# 2. Run the full 30-check automated API test suite (in another terminal)
./scripts/dev.sh test

# 3. Live edit + auto-test watcher (re-runs all 30 tests every time you save a file!)
./scripts/dev.sh watch

# 4. Reset & re-seed the local SQLite database
./scripts/dev.sh reset
```
*(An optional API debug inspector is also served at `http://localhost:8080/` strictly for poking endpoints while developing — the product UI is in `apps/customer-app/` and `apps/provider-app/`.)*

**Live-edit backend files (save → applies immediately without restarting the server):**
- [dev-server/config.py](./dev-server/config.py) — fares, commission %, GST 9(5) %, multiplier bounds, helpline, feature flags
- [dev-server/handlers.py](./dev-server/handlers.py) — API routes, dispatch, ledger, pricing, zone logic

## Production-Target Infra (`infra/`)
- [infra/docker-compose.yml](./infra/docker-compose.yml) — PostgreSQL 16 + PostGIS, Redis 7, MinIO (for once Docker Compose v2 is enabled)
- [infra/db/001_init_schema.sql](./infra/db/001_init_schema.sql) — Production PostgreSQL/PostGIS baseline schema with immutable ledger/audit/consent triggers

## Current Status
- [x] Source plan reviewed & late-2026 regulatory/market verification completed
- [x] Complete specification suite (`docs/00` – `docs/07`) drafted
- [x] Production PostgreSQL/PostGIS schema & Docker Compose infra scaffolded (`infra/`)
- [x] Zero-install hot-reloading PC backend API server + 30-check automated test suite & watcher (`30/30 passed`, live reload verified)
- [x] Flutter Android & Linux apps scaffolded (`packages/flutter-core`, `apps/customer-app`, `apps/provider-app`) + low-RAM `scripts/linux_dev.sh` auto hot-reload runner
- [x] Flutter `3.50.3` + OpenJDK `21` + Android SDK detected on PC
- [x] Git repo initialized + `.gitignore` configured
- [x] Phase 1 backend hardened (RBAC/ownership, `ride_enabled`, `PHONE_OPS` auto-dispatch, offer-expiry sweep, KYC queue, payment orders + HMAC webhooks, DPDP resolve/export, KPIs, ledger adjustments)
- [x] Unified light-blue tabbed Admin Server Console (`:8080` & `:8000`)
- [x] Isolated backend test suite (`scripts/test_backend_isolated.py`) + MVAG/GST tax matrix (`scripts/test_tax_matrix.py`)
- [ ] Download & bundle `NotoSansMeeteiMayek-Regular.ttf` in `assets/fonts/` for Android 8–10 devices
- [ ] Founder confirmation of open `[ASSUMPTION — CONFIRM]` items in [00_DECISIONS_AND_COMPLIANCE_REGISTER.md](./docs/00_DECISIONS_AND_COMPLIANCE_REGISTER.md)
- [ ] Phase 0 discovery, concierge MVP, Manipur Transport/CA/DLT/PA onboarding
- [ ] Production NestJS / Next.js Admin build (once Node.js & pnpm are installed)
