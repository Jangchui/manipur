#!/usr/bin/env python3
"""
Automated end-to-end test suite for Manipur Super-App local PC server.
Zero external dependencies — uses Python standard library only!
Run: python3 scripts/test_api.py [http://localhost:8080]
"""

import concurrent.futures
import json
import sqlite3
import sys
import urllib.error
import urllib.request
import uuid
from pathlib import Path

BASE_URL = (sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8080").rstrip("/")
DB_PATH = Path(__file__).resolve().parent.parent / "dev-server" / "data" / "manipur_dev.db"
LOCAL_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))

PASSED = 0
FAILED = 0


def req(method: str, path: str, body: dict | None = None, token: str | None = None, headers: dict | None = None):
    hdrs = {"Content-Type": "application/json", **(headers or {})}
    if token:
        hdrs["Authorization"] = f"Bearer {token}"
    data = json.dumps(body).encode("utf-8") if body is not None else None
    request = urllib.request.Request(f"{BASE_URL}{path}", data=data, headers=hdrs, method=method)
    try:
        with LOCAL_OPENER.open(request, timeout=10) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8")
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, {"raw": raw}


def check(name: str, condition: bool, detail: str = ""):
    global PASSED, FAILED
    if condition:
        PASSED += 1
        print(f"  [PASS] {name}")
    else:
        FAILED += 1
        print(f"  [FAIL] {name} — {detail}")


def main() -> int:
    print(f"Testing Manipur Super-App API at {BASE_URL}\n")

    # 1. Health & Bootstrap
    st, d = req("GET", "/api/v1/health")
    check("Health returns 200 ok", st == 200 and d["data"]["status"] == "ok", str(d))
    check("Health exposes hot-reload metadata", "reload" in d["meta"] and d["meta"]["reload"]["generation"] >= 1, str(d))

    st, d = req("GET", "/api/v1/config/bootstrap")
    check("Bootstrap lists English + Meitei Mayek", st == 200 and len(d["data"]["supportedLocales"]) == 2, str(d))

    # 2. Auth & OTP
    st, d = req("POST", "/api/v1/auth/otp/verify", {"phoneE164": "+919862111111", "otp": "000000"})
    check("Wrong OTP rejected (401)", st == 401, str(st))

    st, d = req("POST", "/api/v1/auth/otp/verify", {"phoneE164": "+919862111111", "otp": "123456", "role": "CUSTOMER"})
    check("Customer OTP login succeeds", st == 200 and "accessToken" in d["data"], str(d))
    cust_token = d["data"]["accessToken"]

    st, d = req("POST", "/api/v1/auth/otp/verify", {"phoneE164": "+919862999999", "otp": "123456", "role": "SUPER_ADMIN"})
    admin_token = d["data"]["accessToken"]
    check("Admin login succeeds", st == 200, str(d))

    st, d = req("POST", "/api/v1/auth/otp/verify", {"phoneE164": "+919862888888", "otp": "123456", "role": "SUPPORT_AGENT"})
    support_token = d["data"]["accessToken"]
    check("Support agent login succeeds", st == 200, str(d))

    # 3. DPDP Consent
    st, d = req("POST", "/api/v1/me/consents", {"purposeCode": "CORE_SERVICE", "granted": True, "locale": "mni-Mtei"}, cust_token)
    check("DPDP consent recorded (201)", st == 201 and d["data"]["recorded"] is True, str(d))

    # 4. Landmark Search
    st, d = req("GET", "/api/v1/locations/search?q=ema")
    check("Landmark alias search ('ema' -> Ima Keithel)", st == 200 and any("Ima Keithel" in x["primaryName"] for x in d["data"]["landmarks"]), str(d))

    # 5. Phase 6 & SOS Feature Flags
    st, d = req("GET", "/api/v1/food/outlets")
    check("Food gated OFF until FSSAI (403 FEATURE_DISABLED)", st == 403 and d["error"]["code"] == "FEATURE_DISABLED", str(d))

    st, d = req("POST", "/api/v1/parcels/quotes", {})
    check("Parcel gated OFF in Phase 1 (403 FEATURE_DISABLED)", st == 403 and d["error"]["code"] == "FEATURE_DISABLED", str(d))

    st, d = req("POST", "/api/v1/safety/sos", {}, cust_token)
    check("SOS gated OFF until staffed (403 SOS_NOT_STAFFED)", st == 403 and d["error"]["code"] == "SOS_NOT_STAFFED", str(d))

    # 6. Quotes & MVAG 2025 Multiplier Clamp
    st, d = req("POST", "/api/v1/rides/quotes", {"pickupLandmarkId": "lm-kangla", "dropLandmarkId": "lm-airport", "multiplier": 5.0}, cust_token)
    auto_quote = next(q for q in d["data"]["quotes"] if q["vehicleCategory"] == "AUTO")
    check("MVAG surge multiplier clamped at 2.0x max", st == 200 and auto_quote["breakdown"]["multiplierApplied"] == 2.0, str(auto_quote))
    check("Bike taxi hidden while bike_taxi_enabled=false", all(q["vehicleCategory"] != "BIKE" for q in d["data"]["quotes"]), str(d["data"]["quotes"]))

    st, d = req("POST", "/api/v1/rides/quotes", {"pickupLandmarkId": "lm-kangla", "dropLandmarkId": "lm-airport", "multiplier": 1.0}, cust_token)
    auto_quote = next(q for q in d["data"]["quotes"] if q["vehicleCategory"] == "AUTO")

    # 7. Idempotent Ride Booking
    idem = str(uuid.uuid4())
    payload = {"quoteId": auto_quote["quoteId"], "paymentMode": "CASH", "pickupNote": "West gate"}
    st1, b1 = req("POST", "/api/v1/rides", payload, cust_token, {"Idempotency-Key": idem})
    st2, b2 = req("POST", "/api/v1/rides", payload, cust_token, {"Idempotency-Key": idem})
    check("Booking created (201) with offers sent", st1 == 201 and b1["data"]["offersSent"] >= 2, str(b1))
    check("Idempotency duplicate returns SAME booking ID", st2 == 201 and b1["data"]["id"] == b2["data"]["id"], f"{b1} vs {b2}")

    st_conflict, _ = req("POST", "/api/v1/rides", {**payload, "pickupNote": "DIFFERENT"}, cust_token, {"Idempotency-Key": idem})
    check("Idempotency key reused with different payload returns 409", st_conflict == 409, str(st_conflict))

    ride_id = b1["data"]["id"]
    ride_otp = b1["data"]["rideOtp"]

    # 8. Concurrent Atomic Driver Accept Storm (2 drivers race!)
    st, p1 = req("POST", "/api/v1/auth/otp/verify", {"phoneE164": "+919862000001", "otp": "123456", "role": "PROVIDER"})
    st, p2 = req("POST", "/api/v1/auth/otp/verify", {"phoneE164": "+919862000002", "otp": "123456", "role": "PROVIDER"})
    p1_token = p1["data"]["accessToken"]
    p2_token = p2["data"]["accessToken"]
    st, offers_resp = req("GET", "/api/v1/providers/offers", token=admin_token)
    ride_offers = [o for o in offers_resp["data"]["offers"] if o["booking_id"] == ride_id]
    check("Multiple AUTO driver offers fanned out", len(ride_offers) >= 2, str(ride_offers))

    def try_accept(pair):
        oid, ptok = pair
        return req("POST", f"/api/v1/providers/offers/{oid}/accept", {}, ptok)

    tok_map = {"drv-1": p1_token, "drv-2": p2_token}
    race_pairs = [(o["id"], tok_map.get(o["provider_id"], admin_token)) for o in ride_offers]
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(race_pairs)) as ex:
        results = list(ex.map(try_accept, race_pairs))
    statuses = sorted(r[0] for r in results)
    check("Atomic dispatch: exactly 1 driver wins (200), rest get 409", statuses.count(200) == 1 and statuses.count(409) == len(ride_offers) - 1, str(statuses))

    # 9. Trip Lifecycle + OTP Check + Double-Entry Ledger
    winner_tok = next(pair[1] for pair, r in zip(race_pairs, results) if r[0] == 200)
    st, _ = req("POST", f"/api/v1/providers/rides/{ride_id}/arrived", {}, winner_tok)
    check("Driver arrived -> DRIVER_ARRIVED", st == 200, str(st))

    st_bad, _ = req("POST", f"/api/v1/providers/rides/{ride_id}/start", {"otp": "0000"}, winner_tok)
    check("Wrong ride start OTP blocked (400)", st_bad == 400, str(st_bad))

    st_ok, d_start = req("POST", f"/api/v1/providers/rides/{ride_id}/start", {"otp": ride_otp}, winner_tok)
    check("Valid ride start OTP -> TRIP_STARTED", st_ok == 200 and d_start["data"]["status"] == "TRIP_STARTED", str(d_start))

    st_done, d_done = req("POST", f"/api/v1/providers/rides/{ride_id}/complete", {}, winner_tok)
    check("Complete ride posts ledger journalId", st_done == 200 and bool(d_done["data"].get("journalId")), str(d_done))

    # 10. RBAC & Ledger Balance Check
    st_sup, _ = req("GET", "/api/v1/admin/ledger", token=support_token)
    check("RBAC blocks SUPPORT_AGENT from financial ledger (403)", st_sup == 403, str(st_sup))

    st_led, d_led = req("GET", "/api/v1/admin/ledger", token=admin_token)
    check("Double-entry ledger strictly balanced (DR == CR)", st_led == 200 and d_led["data"]["balanced"] is True and d_led["data"]["debitTotalPaise"] > 0, str(d_led))

    # 11. Phone-Assisted Booking (Broadband Control Desk)
    st_ph, d_ph = req("POST", "/api/v1/admin/rides/assisted", {"customerPhone": "+919862555555", "pickupLandmarkId": "lm-rims", "dropLandmarkId": "lm-mu"}, admin_token)
    check("Phone-assisted booking creates real ride record", st_ph == 201 and d_ph["data"]["source"] == "PHONE_OPS", str(d_ph))
    req("POST", f"/api/v1/rides/{d_ph['data']['id']}/cancel", {"reasonCode": "TEST_CLEANUP"}, admin_token)

    # 12. Zone Pause / Manipur Shutdown Mode
    st_pz, _ = req("PATCH", "/api/v1/admin/zones/IMPHAL_CORE/status", {"status": "PAUSED"}, admin_token)
    check("Admin pauses Imphal zone", st_pz == 200, str(st_pz))
    st_blk, d_blk = req("POST", "/api/v1/rides/quotes", {"pickupLandmarkId": "lm-kangla", "dropLandmarkId": "lm-airport"}, cust_token)
    check("Paused zone blocks new quotes (503 ZONE_PAUSED)", st_blk == 503 and d_blk["error"]["code"] == "ZONE_PAUSED", str(d_blk))
    st_res, _ = req("PATCH", "/api/v1/admin/zones/IMPHAL_CORE/status", {"status": "ACTIVE"}, admin_token)
    check("Admin resumes Imphal zone", st_res == 200, str(st_res))

    # 13. Immutability DB Trigger Check (directly on SQLite)
    if DB_PATH.exists():
        conn = sqlite3.connect(str(DB_PATH))
        try:
            blocked = False
            try:
                conn.execute("DELETE FROM ledger_entries")
            except sqlite3.DatabaseError:
                blocked = True
            check("DB trigger blocks DELETE on ledger_entries", blocked, "DELETE unexpectedly succeeded!")
        finally:
            conn.close()

    print(f"\n========================================\nRESULTS: {PASSED} passed, {FAILED} failed\n========================================")
    return 0 if FAILED == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
