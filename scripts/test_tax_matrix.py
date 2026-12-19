#!/usr/bin/env python3
"""
Tax & Regulatory Math Matrix Check (MVAG 2025 + GST Section 9(5) / Notif. 09/2026-CT(R)).
Zero external deps; does not touch live SQLite DB.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "dev-server"))
import config, handlers  # noqa: E402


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

    # 1. MVAG 2025 multiplier clamp
    for vcat in ("AUTO", "E_RICKSHAW", "HATCHBACK", "SEDAN"):
        _, bd_lo, m_lo = handlers.calculate_fare(vcat, 5000, 0.1)
        _, bd_hi, m_hi = handlers.calculate_fare(vcat, 5000, 9.9)
        check(f"{vcat}: multiplier clamped at 0.5x floor", m_lo == config.MIN_MULTIPLIER, str(m_lo))
        check(f"{vcat}: multiplier clamped at 2.0x ceiling", m_hi == config.MAX_MULTIPLIER, str(m_hi))
        total, bd, _ = handlers.calculate_fare(vcat, 5000, 1.0)
        check(f"{vcat}: total == subtotal + GST 9(5)", total == bd["subtotalPaise"] + bd["gst9_5Paise"], str(bd))
        check(f"{vcat}: GST 9(5) is 5% (within rounding)", abs(bd["gst9_5Paise"] - round(bd["subtotalPaise"] * 0.05)) <= 1, str(bd))
        check(f"{vcat}: driver share >= 80% of subtotal", bd["driverNetPaise"] >= int(bd["subtotalPaise"] * 0.80), str(bd))
        check(f"{vcat}: commission <= 20% ceiling", config.COMMISSION_BPS <= 2000, str(config.COMMISSION_BPS))
        check(f"{vcat}: subtotal == driverNet + commission", bd["subtotalPaise"] == bd["driverNetPaise"] + bd["commissionPaise"], str(bd))

    # 2. Symmetric cancel fee cap check
    check("Cancel fee cap <= 10%", config.CANCEL_FEE_BPS <= 1000, str(config.CANCEL_FEE_BPS))
    check("Cancel fee absolute cap <= ₹100 (10000 paise)", config.CANCEL_FEE_CAP_PAISE <= 10000, str(config.CANCEL_FEE_CAP_PAISE))

    print(f"\nTAX MATRIX: {passed} passed, {failed} failed")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
