# API & WebSocket Specification

**Base URL:** `https://api.<domain>/api/v1`  
**Protocol:** HTTPS (TLS 1.3), JSON (UTF-8, gzip/brotli compressed)  
**WebSocket:** `wss://api.<domain>/ws` (Socket.IO / JWT handshake auth)  
**Contract Source:** OpenAPI 3.1 generated from NestJS DTO decorators (`packages/api-contracts`).

---

## 1. Global Conventions

### 1.1 Standard Headers
| Header | Required | Purpose |
|---|---|---|
| `Authorization` | Protected routes | `Bearer <jwt_access_token>` |
| `Idempotency-Key` | **Mandatory** on all booking, payment, refund, payout mutations | UUIDv4; duplicate request with same key returns cached response (`409` if payload hash differs) |
| `Accept-Language` | Optional | `en`, `mni-Mtei`, `mni-Beng` (localized error messages & landmarks) |
| `X-App-Version` | Mobile clients | Force-update gate & diagnostics |
| `X-Device-Id` | Auth routes | Device binding & session management |
| `X-Request-Id` | Optional/echoed | End-to-end OpenTelemetry trace correlation |

### 1.2 Standard Response & Error Envelope

Success:
```json
{
  "data": { ... },
  "meta": { "serverTime": "2026-12-19T12:45:00Z", "requestId": "req_01J..." }
}
```

Error:
```json
{
  "error": {
    "code": "ZONE_PAUSED",
    "message": "Service is temporarily paused in this area.",
    "localizedMessage": "...",
    "details": { "helplinePhone": "+91XXXXXXXXXX" },
    "retryable": false
  },
  "meta": { "requestId": "req_01J..." }
}
```

### 1.3 Pagination
Cursor-based pagination on high-churn lists (`?limit=20&cursor=<opaque>`), returning `meta.nextCursor`.

### 1.4 Rate Limits (Baseline)
- `POST /auth/otp/request`: 3 per phone / 10 min; 10 per IP / 10 min
- `POST /rides/quotes` & `GET /locations/search`: 30 / min / user
- `POST /providers/location`: 1 per 3 s (active trip), 1 per 15 s (idle)
- General API: 120 / min / user (stricter on Admin login + MFA)

---

## 2. Authentication, Identity & DPDP

| Method | Path | Auth | Description |
|---|---|---|---|
| `POST` | `/auth/otp/request` | Public | Sends 6-digit OTP via DLT SMS (`{ phoneE164, appName }`); returns `{ challengeId, expiresInSec, channel }` |
| `POST` | `/auth/otp/verify` | Public | Verifies OTP; returns `{ accessToken, refreshToken, user, isNewUser }` |
| `POST` | `/auth/refresh` | Refresh | Rotates refresh token & issues new access token |
| `POST` | `/auth/logout` | Bearer | Revokes session & unregisters push token |
| `POST` | `/admin/auth/login` | Public | Email + password step 1 → returns `{ mfaChallengeToken }` |
| `POST` | `/admin/auth/mfa/verify` | MFA Challenge | TOTP 6-digit code → returns Admin JWT |
| `GET` | `/me` | Bearer | Profile, roles, active feature flags for user's zone, DPDP consent summary |
| `PATCH` | `/me` | Bearer | Update `fullName`, `preferredLocale`, `isAdultDeclared` |
| `POST` | `/me/consents` | Bearer | Record granular DPDP consent (`purposeCode`, `noticeVersion`, `granted`) |
| `POST` | `/me/data-requests` | Bearer | Submit DPDP `ACCESS`, `CORRECT`, `DELETE`, or `GRIEVANCE` request |
| `POST` | `/me/devices/push-token` | Bearer | Update FCM token |

---

## 3. Locations, Landmarks & Service Zones

| Method | Path | Auth | Description |
|---|---|---|---|
| `GET` | `/config/bootstrap` | Public / Optional | Compact payload: active `feature_flags`, supported locales, helpline phone, min Android version, emergency banners |
| `GET` | `/zones/resolve?lat=&lng=` | Bearer / Public | Returns containing `service_zone` (`status`: `ACTIVE`/`PAUSED`, `pauseMessage`, `enabledServices`, `enabledVehicles`) |
| `GET` | `/locations/search?q=&lat=&lng=` | Bearer | **Local `landmarks` DB first** (trigram + FTS), falls back to `GeoAdapter` only if local matches < 3 |
| `GET` | `/locations/reverse?lat=&lng=` | Bearer | Nearest verified landmark + locality label + pickup tip |
| `GET` | `/me/saved-locations` | Bearer | List saved home/work/custom spots |
| `POST` | `/me/saved-locations` | Bearer | Save landmark/pin |
| `DELETE` | `/me/saved-locations/:id` | Bearer | Delete saved location |

---

## 4. Ride-Hailing Lifecycle (Phase 1 — Active)

| Method | Path | Auth / Role | Idempotent | Description |
|---|---|---|---|---|
| `POST` | `/rides/quotes` | `CUSTOMER` | No | Computes upfront fare quotes for eligible vehicle classes in zone (`pickup`, `drop`, optional landmark IDs). Returns `quotes[]` with `quoteId`, `expiresAt`, itemized `breakdown` (paise), `multiplier` (`0.5–2.0`), `etaSec` |
| `POST` | `/rides` | `CUSTOMER` | **Yes** | Converts valid `quoteId` + `paymentMode` (`CASH`/`UPI_ONLINE`) into durable `ride_bookings` row & starts dispatch |
| `GET` | `/rides/active` | `CUSTOMER` | No | Authoritative active ride state for reconnect/offline reconciliation |
| `GET` | `/rides` | `CUSTOMER` | No | Cursor-paginated ride history |
| `GET` | `/rides/:id` | Owner / Assigned / Ops | No | Full ride details, itemized receipt, last-known driver location + `lastLocationAt` |
| `POST` | `/rides/:id/cancel` | Owner | **Yes** | Cancel with `reasonCode`; computes fee (max 10% / ₹100 per policy) & posts ledger entry if applicable |
| `POST` | `/rides/:id/rate` | Owner | **Yes** | `{ stars: 1..5, tags: [] }` |
| `GET` | `/rides/:id/masked-call` | Owner / Assigned | No | Requests masked-call bridge session (fallback indicator if unavailable) |

**Sample `POST /rides` Request:**
```json
{
  "quoteId": "01941234-abcd-7000-8000-000000000001",
  "paymentMode": "CASH",
  "pickupNote": "Opposite Kangla West Gate blue shed"
}
```

---

## 5. Provider App Endpoints

| Method | Path | Role | Idempotent | Description |
|---|---|---|---|---|
| `POST` | `/providers/onboarding/profile` | `PROVIDER` | No | Submit/update basic profile & home zone |
| `POST` | `/providers/onboarding/documents/upload-url` | `PROVIDER` | No | Returns short-TTL S3 presigned `PUT` URL for KYC/vehicle doc |
| `POST` | `/providers/onboarding/documents` | `PROVIDER` | Yes | Registers uploaded `storageKey`, `docType`, `expiresAt` |
| `POST` | `/providers/onboarding/vehicles` | `PROVIDER` | No | Add vehicle details |
| `GET` | `/providers/me/status` | `PROVIDER` | No | Verification state, expiry alerts, enabled `service_permissions`, `cashOwedPaise`, cash limit |
| `POST` | `/providers/me/availability` | `PROVIDER` | No | `{ isOnline: true/false, lat, lng }` — rejects if unapproved, doc expired, or `PAUSED_CASH_LIMIT` |
| `POST` | `/providers/location` | `PROVIDER` | No | Compact GPS ping (`lat, lng, speed, heading, accuracy, battery, recordedAt`) |
| `GET` | `/providers/offers/active` | `PROVIDER` | No | Poll/recover current pending offer if WS dropped |
| `POST` | `/providers/offers/:offerId/accept` | `PROVIDER` | **Yes** | Atomic assignment (`SELECT ... FOR UPDATE`). Loser receives `409 OFFER_SUPERSEDED` |
| `POST` | `/providers/offers/:offerId/decline` | `PROVIDER` | **Yes** | Declines with optional reason |
| `POST` | `/providers/rides/:id/arrived` | `PROVIDER` | **Yes** | Marks `DRIVER_ARRIVED` & triggers waiting timer + customer push/SMS |
| `POST` | `/providers/rides/:id/start` | `PROVIDER` | **Yes** | Verifies customer 4-digit `otp` → transitions to `TRIP_STARTED` |
| `POST` | `/providers/rides/:id/complete` | `PROVIDER` | **Yes** | Finalizes distance/waiting, computes final fare, posts immutable ledger entries |
| `POST` | `/providers/rides/:id/confirm-cash` | `PROVIDER` | **Yes** | Confirms exact `collectedPaise` → updates `cash_owed_paise` projection |
| `GET` | `/providers/earnings/summary` | `PROVIDER` | No | Today/week/month ledger-derived earnings, cash owed, pending payouts |

---

## 6. Food & Parcel Endpoints (Phase 6 — Behind Feature Flags)

*(Return `403 FEATURE_DISABLED` while `food_enabled` / `parcel_enabled` is `false` for the zone.)*

- **Food (Customer):** `GET /food/outlets`, `GET /food/outlets/:id/menu`, `POST /food/quotes`, `POST /food/orders` *(Idempotent)*, `GET /food/orders/:id`, `POST /food/orders/:id/cancel`.
- **Food (Merchant):** `PATCH /merchant/outlets/:id/status` (`isOpen`), `POST /merchant/outlets/:id/items/:itemId/stock`, `POST /merchant/orders/:id/accept` (`{ prepMinutes }`), `POST /merchant/orders/:id/reject` (`{ reasonCode }`), `POST /merchant/orders/:id/ready`, `GET /merchant/settlements`.
- **Parcel (Customer & Provider):** `POST /parcels/quotes`, `POST /parcels` *(Idempotent; requires `prohibitedGoodsAccepted: true`)*, `POST /providers/parcels/:id/pickup-verify`, `POST /providers/parcels/:id/deliver` (`{ recipientOtp }`), `POST /providers/parcels/:id/fail` (`{ reasonCode }`).

---

## 7. Payments, Webhooks & Reconciliation

| Method | Path | Auth | Idempotent | Description |
|---|---|---|---|---|
| `POST` | `/payments/orders` | `CUSTOMER` / `PROVIDER` | **Yes** | Creates Payment Aggregator order (for online ride payment OR driver cash-commission settlement) |
| `GET` | `/payments/:id/status` | Owner | No | Server-authoritative payment state |
| `POST` | `/webhooks/payments/:gateway` | **HMAC Signature** | Replay-guarded | Verifies raw body HMAC; deduplicates via `external_event_id UNIQUE`; updates payment + posts ledger inside TX |

> **Security invariant:** Never trust client-side SDK success strings (`status: "paid"`). Mobile calls `GET /payments/:id/status` after checkout; webhook or scheduled reconciliation poller is the sole source of truth.

---

## 8. Safety, Support & Emergency

| Method | Path | Auth | Description |
|---|---|---|---|
| `POST` | `/support/tickets` | Bearer | Create complaint/grievance ticket |
| `GET` | `/support/tickets` | Bearer | List user's tickets & SLA status |
| `POST` | `/safety/sos` | Bearer | Triggers `CRITICAL` incident (requires `sos_enabled=true`), returns incident ID + 112 fallback instructions |
| `POST` | `/safety/share-trip` | `CUSTOMER` | Generates signed expiring tracking URL for trusted contacts |
| `GET` | `/public/trip-share/:token` | Signed Token | Read-only live/last-known trip status view (zero PII leak of unrelated data) |

---

## 9. Admin & Operations Endpoints (`/api/v1/admin/...` — MFA Required)

- **Phone-Assisted Booking (`OPS_AGENT`, `SUPER_ADMIN`):** `POST /admin/rides/assisted` *(Idempotent; sets `source='PHONE_OPS'`, triggers SMS with driver + OTP)*
- **Dispatch Intervention (`OPS_AGENT`, `SUPER_ADMIN`):** `GET /admin/dispatch/board`, `POST /admin/rides/:id/assign-manual` *(writes `assignment_history` + `audit_logs`)*, `POST /admin/rides/:id/cancel`
- **Zone & Shutdown Controls (`SUPER_ADMIN`, `OPS_AGENT` for pause):** `PATCH /admin/zones/:id/status` (`ACTIVE`/`PAUSED` + bilingual message), `PATCH /admin/feature-flags/:key`
- **Provider & Merchant Onboarding (`ONBOARDING_AGENT`, `SUPER_ADMIN`):** `GET /admin/providers/queue`, `POST /admin/providers/:id/documents/:docId/review`, `POST /admin/providers/:id/approve`, `POST /admin/providers/:id/suspend`, `POST /admin/outlets/:id/verify-fssai`
- **Landmark Management (`OPS_AGENT`, `ONBOARDING_AGENT`):** `POST /admin/landmarks`, `PATCH /admin/landmarks/:id`
- **Finance & Ledger (`FINANCE_ADMIN`, `SUPER_ADMIN` ONLY):** `GET /admin/ledger/entries`, `POST /admin/ledger/adjustments` *(mandatory `memo` + balanced DR/CR)*, `POST /admin/refunds`, `POST /admin/settlements/run`, `GET /admin/reconciliation/runs/:date`
- **Safety Vault (`SAFETY_OFFICER`, `SUPER_ADMIN` ONLY):** `GET /admin/incidents`, `POST /admin/incidents/:id/ack`, `GET /admin/incidents/:id/evidence/:evId/download-url` *(audit-logged)*
- **Audit & Analytics (`SUPER_ADMIN`):** `GET /admin/audit-logs`, `GET /admin/analytics/kpis?from=&to=&zoneId=`

---

## 10. WebSocket Events (`/ws`)

| Direction | Event | Payload Summary |
|---|---|---|
| Client → Server | `booking:subscribe` | `{ bookingType, bookingId }` (authorized server-side) |
| Server → Customer | `ride:status` | `{ bookingId, status, driver?, vehicle?, lastLocation?, updatedAt }` |
| Server → Provider | `dispatch:offer` | `{ offerId, pickup, drop, distanceM, offeredEarningsPaise, expiresAt }` |
| Server → Provider | `dispatch:offer_cancelled` | `{ offerId, reason }` |
| Server → Admin | `ops:alert` | `{ type: 'AGEING_JOB' | 'SOS' | 'ZONE_PAUSED', refId, severity }` |
| Heartbeat | `ping` / `pong` | Every 15 s; disconnect triggers client HTTP fallback + server push/SMS |

---

## 11. Offline Sync & SMS Fallback Contracts

- **Client-Queued Offline Events:** `POST /providers/location/batch` accepts up to 60 buffered GPS breadcrumbs (`recordedAt` client timestamps + server clock validation) when mobile signal returns.
- **SMS Fallback Templates (Pre-Register on TRAI DLT):**
  1. `OTP_LOGIN` — Login OTP (6 digits, 5-min expiry)
  2. `RIDE_ASSIGNED` — Driver name, vehicle plate, ride start OTP, helpline
  3. `RIDE_CANCELLED` — Cancellation confirmation & reason
  4. `ZONE_PAUSED` — Temporary zone suspension & helpline notice
  5. `SOS_TRUSTED_CONTACT` — Alert + trip share URL (when `sos_enabled=true`)
