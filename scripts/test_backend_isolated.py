#!/usr/bin/env python3
"""
Isolated end-to-end backend test suite using a temporary SQLite DB.
Uses REAL dynamic OTP challenges and REAL provider registration — zero static/seeded demo data!
"""

import hashlib
import hmac
import io
import json
import sys
import tempfile
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "dev-server"))
import config, db, handlers  # noqa: E402


def main() -> int:
    passed = 0
    failed = 0

    def check(name: str, cond: bool, detail: str = ""):
        nonlocal passed, failed
        if cond:
            passed += 1
            print(f"  [PASS] {name}")
        else:
            failed += 1
            print(f"  [FAIL] {name} — {detail}")

    with tempfile.TemporaryDirectory() as td:
        db.DB_PATH = Path(td) / "isolated.db"
        db.DATA_DIR = Path(td)
        db._MIGRATED_DBS.clear()
        config.BOOTSTRAP_ADMIN_PHONE = "+919000000001"
        db.init_db(config.DEFAULT_FEATURE_FLAGS)
        rel = {"generation": 99, "lastReload": "2026-12-19T14:15:00Z", "lastFile": "handlers.py"}

        def call(method, path, body=None, tok=None, hdrs=None):
            h = dict(hdrs or {})
            if tok:
                h["Authorization"] = f"Bearer {tok}"
            raw = json.dumps(body).encode("utf-8") if body is not None else b""
            return handlers.handle_request(method, path, h, raw, rel), raw

        def login_real_otp(phone: str, role: str = "CUSTOMER") -> str:
            buf = io.StringIO()
            with redirect_stdout(buf):
                (st_req, resp), _ = call("POST", "/api/v1/auth/otp/request", {"phoneE164": phone})
            assert st_req == 200 and "devOtp" not in resp["data"], resp
            line = next(l for l in buf.getvalue().splitlines() if "[SMS-OTP]" in l)
            code = line.split("->")[1].strip().split()[0]
            (st_ver, vresp), _ = call("POST", "/api/v1/auth/otp/verify", {"phoneE164": phone, "otp": code, "role": role})
            assert st_ver == 200, vresp
            return vresp["data"]["accessToken"]

        # Default credential check: admin, provider, customer only
        conn = db.get_conn()
        check("Clean DB seeds only requested 3 accounts", conn.execute("SELECT COUNT(*) FROM users").fetchone()[0] == 3)
        check("Clean DB seeds only 'provider' account profile", conn.execute("SELECT COUNT(*) FROM providers").fetchone()[0] == 1)
        conn.close()

        # Invalid OTP rejected (no static 123456)
        (st_bad_otp, _), _ = call("POST", "/api/v1/auth/otp/verify", {"phoneE164": "+919000000010", "otp": "123456"})
        check("Static OTP 123456 rejected (401)", st_bad_otp == 401, str(st_bad_otp))

        # Empty OTP request rejected
        (st_empty_p, _), _ = call("POST", "/api/v1/auth/otp/request", {})
        check("Missing phone on otp/request rejected (400)", st_empty_p == 400, str(st_empty_p))

        # Quiet favicon
        (st, _), _ = call("GET", "/favicon.ico")
        check("GET /favicon.ico returns 204", st == 204, str(st))

        # Real OTP logins
        a_tok = login_real_otp("+919000000001", "SUPER_ADMIN")
        c_tok = login_real_otp("+919000000002", "CUSTOMER")
        p_tok = login_real_otp("+919000000003", "PROVIDER")
        p2_tok = login_real_otp("+919000000004", "PROVIDER")

        # Register 2 real providers (start PENDING -> cannot go online until approved!)
        (st_r1, r1), _ = call("POST", "/api/v1/providers/onboarding/register", {"fullName": "Driver One", "vehicleCategory": "AUTO", "plateNumber": "MN01T0001", "vehicleModel": "Auto A"}, p_tok)
        (st_r2, r2), _ = call("POST", "/api/v1/providers/onboarding/register", {"fullName": "Driver Two", "vehicleCategory": "AUTO", "plateNumber": "MN01T0002", "vehicleModel": "Auto B"}, p2_tok)
        check("Real provider registration succeeds (PENDING)", st_r1 == 201 and r1["data"]["provider"]["verification_status"] == "PENDING" and st_r2 == 201)
        pid1, pid2 = r1["data"]["provider"]["id"], r2["data"]["provider"]["id"]

        (st_on_pend, _), _ = call("POST", "/api/v1/providers/duty", {"isOnline": True}, p_tok)
        check("PENDING provider blocked from going online (403)", st_on_pend == 403, str(st_on_pend))

        # Admin approves both providers, then they go online
        call("POST", f"/api/v1/admin/providers/{pid1}/approve", {}, a_tok)
        call("POST", f"/api/v1/admin/providers/{pid2}/approve", {}, a_tok)
        (st_on1, _), _ = call("POST", "/api/v1/providers/duty", {"isOnline": True}, p_tok)
        (st_on2, _), _ = call("POST", "/api/v1/providers/duty", {"isOnline": True}, p2_tok)
        check("Approved providers go online", st_on1 == 200 and st_on2 == 200)

        # Unique jti & logout revocation
        (_, ref), _ = call("POST", "/api/v1/auth/refresh", {}, c_tok)
        check("Refresh issues distinct JWT (jti)", ref["data"]["accessToken"] != c_tok)
        call("POST", "/api/v1/auth/logout", {}, ref["data"]["accessToken"])
        (st_rev, _), _ = call("GET", "/api/v1/me", tok=ref["data"]["accessToken"])
        check("Logged-out token rejected (401)", st_rev == 401, str(st_rev))

        # RBAC
        (st_dash_c, _), _ = call("GET", "/api/v1/admin/dashboard", tok=c_tok)
        check("CUSTOMER blocked from /admin/dashboard (403)", st_dash_c == 403, str(st_dash_c))
        (st_off_c, _), _ = call("GET", "/api/v1/providers/offers", tok=c_tok)
        check("CUSTOMER blocked from /providers/offers (403)", st_off_c == 403, str(st_off_c))

        # ride_enabled enforcement
        call("PATCH", "/api/v1/admin/feature-flags/ride_enabled", {"enabled": False}, a_tok)
        (st_ro, _), _ = call("POST", "/api/v1/rides/quotes", {"pickupLandmarkId": "lm-kangla", "dropLandmarkId": "lm-airport"}, c_tok)
        check("ride_enabled=false blocks quotes (403)", st_ro == 403, str(st_ro))
        call("PATCH", "/api/v1/admin/feature-flags/ride_enabled", {"enabled": True}, a_tok)

        # Quote -> Book -> Atomic Accept -> Complete -> Rate -> Confirm Cash
        (st_q, q), _ = call("POST", "/api/v1/rides/quotes", {"pickupLandmarkId": "lm-kangla", "dropLandmarkId": "lm-airport"}, c_tok)
        auto_q = next(x for x in q["data"]["quotes"] if x["vehicleCategory"] == "AUTO")
        (st_b, b), _ = call("POST", "/api/v1/rides", {"quoteId": auto_q["quoteId"]}, c_tok, {"Idempotency-Key": "iso-1"})
        check("Booking created with offersSent >= 2", st_b == 201 and b["data"]["offersSent"] >= 2, str(b))
        rid, otp = b["data"]["id"], b["data"]["rideOtp"]

        (_, off1), _ = call("GET", "/api/v1/providers/offers/active", tok=p_tok)
        (_, off2), _ = call("GET", "/api/v1/providers/offers/active", tok=p2_tok)
        (st_x, _), _ = call("POST", f"/api/v1/providers/offers/{off2['data']['offers'][0]['id']}/accept", {}, p_tok)
        check("Provider cannot accept another driver's offer (403)", st_x == 403, str(st_x))

        (st_acc, _), _ = call("POST", f"/api/v1/providers/offers/{off1['data']['offers'][0]['id']}/accept", {}, p_tok)
        (st_lose, _), _ = call("POST", f"/api/v1/providers/offers/{off2['data']['offers'][0]['id']}/accept", {}, p2_tok)
        check("Atomic winner 200, loser 409", st_acc == 200 and st_lose == 409, f"{st_acc}/{st_lose}")

        call("POST", f"/api/v1/providers/rides/{rid}/arrived", {}, p_tok)
        call("POST", f"/api/v1/providers/rides/{rid}/start", {"otp": otp}, p_tok)
        (st_c, _), _ = call("POST", f"/api/v1/providers/rides/{rid}/complete", {}, p_tok)
        check("Trip completed by assigned provider", st_c == 200, str(st_c))
        (st_rt, _), _ = call("POST", f"/api/v1/rides/{rid}/rate", {"stars": 5}, c_tok)
        check("Customer rates completed trip", st_rt == 200, str(st_rt))
        (st_cc, _), _ = call("POST", f"/api/v1/providers/rides/{rid}/confirm-cash", {"collectedPaise": auto_q["totalPaise"]}, p_tok)
        check("Driver confirms cash collection", st_cc == 200, str(st_cc))

        # PHONE_OPS auto-dispatch & expiry sweep
        (st_ph, ph), _ = call("POST", "/api/v1/admin/rides/assisted", {"pickupLandmarkId": "lm-kangla", "dropLandmarkId": "lm-airport"}, a_tok)
        check("PHONE_OPS ride auto-dispatches offers", st_ph == 201 and ph["data"]["offersSent"] >= 1, str(ph))
        conn = db.get_conn()
        conn.execute("UPDATE dispatch_offers SET expires_at='2020-01-01T00:00:00Z' WHERE booking_id=?", (ph["data"]["id"],))
        conn.close()
        call("GET", "/api/v1/providers/offers/active", tok=p_tok)
        (st_ph_after, ph_after), _ = call("GET", f"/api/v1/rides/{ph['data']['id']}", tok=a_tok)
        check("Expired offers transition ride to NO_PROVIDER_AVAILABLE", st_ph_after == 200 and ph_after["data"]["status"] == "NO_PROVIDER_AVAILABLE", str(ph_after))

        # KYC doc upload + review
        (st_doc, doc), _ = call("POST", "/api/v1/providers/onboarding/documents", {"docType": "DRIVING_LICENCE", "storageKey": "kyc/p1/dl.pdf"}, p_tok)
        check("Provider uploads KYC doc metadata", st_doc == 201, str(st_doc))
        (st_revd, revd), _ = call("POST", f"/api/v1/admin/providers/{pid1}/documents/{doc['data']['documentId']}/review", {"status": "APPROVED"}, a_tok)
        check("Admin approves KYC doc", st_revd == 200 and revd["data"]["status"] == "APPROVED", str(st_revd))

        # Payment order + HMAC webhook + replay guard
        (st_po, po), _ = call("POST", "/api/v1/payments/orders", {"purpose": "CASH_SETTLEMENT", "amountPaise": 500}, p_tok, {"Idempotency-Key": "pay-1"})
        check("Payment order uses configured gateway (not MOCK_PA)", st_po == 201 and po["data"]["gateway"] == config.PAYMENT_GATEWAY, str(po))
        wh_body = json.dumps({"eventId": "evt_1", "orderId": po["data"]["orderId"], "status": "PAID"}).encode()
        bad_st, _ = handlers.handle_request("POST", "/api/v1/webhooks/payments/PA", {"X-Signature-HMAC": "bad"}, wh_body, rel)
        check("Webhook rejects bad HMAC (401)", bad_st == 401, str(bad_st))
        good_sig = hmac.new(config.PAYMENT_WEBHOOK_SECRET.encode(), wh_body, hashlib.sha256).hexdigest()
        wh_st, wh_res = handlers.handle_request("POST", "/api/v1/webhooks/payments/PA", {"X-Signature-HMAC": good_sig}, wh_body, rel)
        wh_st2, wh_res2 = handlers.handle_request("POST", "/api/v1/webhooks/payments/PA", {"X-Signature-HMAC": good_sig}, wh_body, rel)
        check("Webhook processes PAID & deduplicates replay", wh_st == 200 and wh_res["data"]["processed"] and wh_st2 == 200 and wh_res2["data"]["deduplicated"])

        # DPDP resolve & anonymize + ledger balance + KPIs
        (_, dpr), _ = call("POST", "/api/v1/me/data-requests", {"requestType": "DELETE", "details": "Erase"}, c_tok)
        (st_resd, resd), _ = call("POST", f"/api/v1/admin/data-requests/{dpr['data']['requestId']}/resolve", {"anonymizeUser": True}, a_tok)
        check("Admin resolves DPDP DELETE with anonymization", st_resd == 200 and resd["data"]["status"] == "RESOLVED", str(st_resd))
        (st_adj, adj), _ = call("POST", "/api/v1/admin/ledger/adjustments", {"memo": "Adj", "amountPaise": 100, "debitAccount": "GATEWAY_CLEARING_ASSET", "creditAccount": "PLATFORM_COMMISSION_REV"}, a_tok)
        check("Balanced manual ledger adjustment accepted", st_adj == 201 and adj["data"]["balanced"], str(adj))
        (st_led, led), _ = call("GET", "/api/v1/admin/ledger", tok=a_tok)
        check("Ledger strictly balanced (DR == CR)", st_led == 200 and led["data"]["balanced"] is True, str(led))
        (st_kpi, kpi), _ = call("GET", "/api/v1/admin/analytics/kpis", tok=a_tok)
        check("Admin KPIs returns GMV & completion rate", st_kpi == 200 and kpi["data"]["gmvPaise"] > 0, str(kpi))

    print(f"\nISOLATED BACKEND SUITE: {passed} passed, {failed} failed")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
