#!/usr/bin/env python3
"""
Zero-install, hot-reloading local PC server for Manipur Super-App.
- Edit config.py, handlers.py, public/index.html, or public/control.html and SAVE — changes go live IMMEDIATELY
  without restarting the server!
- Binds to 0.0.0.0:8080 by default (API + workbench) and 0.0.0.0:8000 (server-side control room).
"""

import importlib
import json
import os
import sys
import threading
import time
import traceback
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(BASE_DIR))

import config  # noqa: E402
import db      # noqa: E402
import handlers  # noqa: E402

PUBLIC_DIR = BASE_DIR / "public"
WATCH_FILES = [
    BASE_DIR / "config.py",
    BASE_DIR / "db.py",
    BASE_DIR / "handlers.py",
    PUBLIC_DIR / "index.html",
    PUBLIC_DIR / "control.html",
]

RELOAD_STATE = {
    "generation": 1,
    "last_reload": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "last_file": "startup",
    "lock": threading.Lock(),
}

START_MONO = time.monotonic()
START_ISO = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
SERVER_PORTS = {"api": 8080, "control": 8000}

METRICS_LOCK = threading.Lock()
REQ_STATS = {
    "total": 0,
    "inFlight": 0,
    "errors4xx": 0,
    "errors5xx": 0,
    "pollRequests": 0,
    "byMethod": {},
}
RECENT_REQUESTS: deque[dict] = deque(maxlen=80)
SERVER_EVENTS: deque[dict] = deque(maxlen=50)
QUIET_PATHS = {"/api/v1/server/status", "/api/v1/live-version"}


def record_event(level: str, kind: str, message: str) -> None:
    with METRICS_LOCK:
        SERVER_EVENTS.appendleft({
            "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "level": level,
            "kind": kind,
            "message": message,
        })


def record_request(port: int, method: str, clean_path: str, status: int, duration_ms: float) -> None:
    with METRICS_LOCK:
        if clean_path in QUIET_PATHS:
            REQ_STATS["pollRequests"] += 1
            return
        REQ_STATS["total"] += 1
        if 400 <= status < 500:
            REQ_STATS["errors4xx"] += 1
        elif status >= 500:
            REQ_STATS["errors5xx"] += 1
        REQ_STATS["byMethod"][method] = REQ_STATS["byMethod"].get(method, 0) + 1
        RECENT_REQUESTS.appendleft({
            "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "port": port,
            "method": method,
            "path": clean_path,
            "status": status,
            "ms": round(duration_ms, 1),
        })


def build_server_status() -> dict:
    with RELOAD_STATE["lock"]:
        reload_info = {
            "generation": RELOAD_STATE["generation"],
            "lastReload": RELOAD_STATE["last_reload"],
            "lastFile": RELOAD_STATE["last_file"],
        }
        active_cfg = config
        active_db = db

    db_path = active_db.DB_PATH
    db_size = db_path.stat().st_size if db_path.exists() else 0

    rides_by_status: dict[str, int] = {}
    zone = {"code": "IMPHAL_CORE", "status": "UNKNOWN", "updatedAt": None}
    flags: dict[str, bool] = {}
    providers_online = 0
    providers_total = 0
    pending_offers = 0
    open_incidents = 0
    ledger_entries = 0
    ledger_balanced = True
    audit_count = 0
    recent_audit: list[dict] = []

    conn = active_db.get_conn()
    try:
        zrow = conn.execute("SELECT code, status, updated_at FROM service_zones WHERE code='IMPHAL_CORE'").fetchone()
        if zrow:
            zone = {"code": zrow["code"], "status": zrow["status"], "updatedAt": zrow["updated_at"]}
        for r in conn.execute("SELECT key, enabled FROM feature_flags ORDER BY key").fetchall():
            flags[r["key"]] = bool(r["enabled"])
        providers_total = conn.execute("SELECT COUNT(*) FROM providers").fetchone()[0]
        providers_online = conn.execute("SELECT COUNT(*) FROM providers WHERE is_online=1").fetchone()[0]
        for r in conn.execute("SELECT status, COUNT(*) AS cnt FROM ride_bookings GROUP BY status").fetchall():
            rides_by_status[r["status"]] = r["cnt"]
        pending_offers = conn.execute("SELECT COUNT(*) FROM dispatch_offers WHERE status='SENT'").fetchone()[0]
        open_incidents = conn.execute("SELECT COUNT(*) FROM incidents WHERE status='OPEN'").fetchone()[0]
        ledger_entries = conn.execute("SELECT COUNT(*) FROM ledger_entries").fetchone()[0]
        dr_total = conn.execute("SELECT COALESCE(SUM(amount_paise),0) FROM ledger_entries WHERE direction='DR'").fetchone()[0]
        cr_total = conn.execute("SELECT COALESCE(SUM(amount_paise),0) FROM ledger_entries WHERE direction='CR'").fetchone()[0]
        ledger_balanced = dr_total == cr_total
        audit_count = conn.execute("SELECT COUNT(*) FROM audit_logs").fetchone()[0]
        recent_audit = [
            {
                "action": a["action"],
                "actorRole": a["actor_role"],
                "resourceType": a["resource_type"],
                "createdAt": a["created_at"],
            }
            for a in conn.execute(
                "SELECT action, actor_role, resource_type, created_at FROM audit_logs ORDER BY created_at DESC LIMIT 12"
            ).fetchall()
        ]
    finally:
        conn.close()

    with METRICS_LOCK:
        traffic = {
            "total": REQ_STATS["total"],
            "inFlight": REQ_STATS["inFlight"],
            "errors4xx": REQ_STATS["errors4xx"],
            "errors5xx": REQ_STATS["errors5xx"],
            "pollRequests": REQ_STATS["pollRequests"],
            "byMethod": dict(REQ_STATS["byMethod"]),
            "recentRequests": list(RECENT_REQUESTS),
        }
        events = list(SERVER_EVENTS)

    return {
        "uptimeSec": int(time.monotonic() - START_MONO),
        "startedAt": START_ISO,
        "ports": dict(SERVER_PORTS),
        "reload": reload_info,
        "config": {
            "appName": active_cfg.APP_NAME,
            "version": active_cfg.APP_VERSION,
            "commissionBps": active_cfg.COMMISSION_BPS,
            "gst9_5Bps": active_cfg.GST_9_5_BPS,
            "minMultiplier": active_cfg.MIN_MULTIPLIER,
            "maxMultiplier": active_cfg.MAX_MULTIPLIER,
            "quoteTtlSec": active_cfg.QUOTE_TTL_SECONDS,
            "offerTtlSec": active_cfg.OFFER_TTL_SECONDS,
        },
        "zone": zone,
        "featureFlags": flags,
        "db": {
            "file": str(db_path.relative_to(BASE_DIR.parent)) if db_path.exists() else str(db_path.name),
            "sizeBytes": db_size,
            "providersOnline": providers_online,
            "providersTotal": providers_total,
            "ridesByStatus": rides_by_status,
            "ridesTotal": sum(rides_by_status.values()),
            "pendingOffers": pending_offers,
            "openIncidents": open_incidents,
            "ledgerEntries": ledger_entries,
            "ledgerBalanced": ledger_balanced,
            "auditCount": audit_count,
        },
        "traffic": traffic,
        "events": events,
        "recentAudit": recent_audit,
    }


def snapshot_mtimes() -> dict[str, float]:
    out = {}
    for p in WATCH_FILES:
        try:
            out[str(p)] = p.stat().st_mtime
        except FileNotFoundError:
            out[str(p)] = 0.0
    return out


def hot_reload_modules(changed_path: str) -> None:
    global config, db, handlers
    with RELOAD_STATE["lock"]:
        try:
            name = Path(changed_path).name
            if name == "config.py":
                config = importlib.reload(config)
                handlers = importlib.reload(handlers)
            elif name == "db.py":
                db = importlib.reload(db)
                handlers = importlib.reload(handlers)
            elif name == "handlers.py":
                handlers = importlib.reload(handlers)
            # index.html is always read fresh from disk on GET /
            RELOAD_STATE["generation"] += 1
            RELOAD_STATE["last_reload"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
            RELOAD_STATE["last_file"] = name
            msg = f"Reloaded {name} (generation #{RELOAD_STATE['generation']})"
            print(f"[HOT-RELOAD #{RELOAD_STATE['generation']}] Reloaded {name} at {RELOAD_STATE['last_reload']}", flush=True)
            record_event("INFO", "HOT_RELOAD", msg)
        except Exception as exc:
            print(f"[HOT-RELOAD ERROR] Failed reloading {changed_path}:", flush=True)
            record_event("ERROR", "HOT_RELOAD_ERROR", f"Failed reloading {Path(changed_path).name}: {exc}")
            traceback.print_exc()


def watcher_loop(interval: float = 0.35) -> None:
    last = snapshot_mtimes()
    while True:
        time.sleep(interval)
        current = snapshot_mtimes()
        for path, mtime in current.items():
            if mtime != last.get(path, 0.0):
                last = current
                hot_reload_modules(path)
                break


class ManipurHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    default_html = "index.html"

    def log_message(self, format: str, *args) -> None:
        sys.stdout.write(f"[HTTP:{self.server.server_port}] {self.address_string()} {format % args}\n")
        sys.stdout.flush()

    def _send_bytes(self, status: int, content_type: str, body: bytes, extra_headers: dict | None = None) -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store, no-cache, must-revalidate")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type, Idempotency-Key, Accept-Language, X-App-Version")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PATCH, PUT, DELETE, OPTIONS")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        if extra_headers:
            for k, v in extra_headers.items():
                self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def _dispatch(self, method: str) -> None:
        if method == "OPTIONS":
            self._send_bytes(204, "text/plain", b"")
            return

        # Serve live-editable HTML pages fresh from disk on every request
        clean_path = self.path.split("?", 1)[0]
        html_name = None
        if method == "GET":
            if clean_path in ("/", "/index.html"):
                html_name = self.default_html
            elif clean_path in ("/control", "/control.html"):
                html_name = "control.html"
            elif clean_path == "/workbench":
                html_name = "index.html"
        if html_name is not None:
            is_ext = any(
                (self.headers.get(h) or "").strip()
                for h in ("CF-Connecting-IP", "CF-Ray", "X-Forwarded-For", "X-Real-IP", "Forwarded", "X-Forwarded-Host")
            )
            if is_ext:
                self._send_bytes(
                    403,
                    "application/json; charset=utf-8",
                    b'{"error":{"code":"FORBIDDEN","message":"Admin console is restricted to localhost on the host PC."}}',
                )
                return
            html_file = PUBLIC_DIR / html_name
            body = html_file.read_bytes() if html_file.exists() else f"<h1>{html_name} missing</h1>".encode("utf-8")
            self._send_bytes(200, "text/html; charset=utf-8", body)
            return

        if method == "GET" and clean_path == "/api/v1/server/status":
            is_ext = any(
                (self.headers.get(h) or "").strip()
                for h in ("CF-Connecting-IP", "CF-Ray", "X-Forwarded-For", "X-Real-IP", "Forwarded", "X-Forwarded-Host")
            )
            if is_ext:
                self._send_bytes(
                    403,
                    "application/json; charset=utf-8",
                    b'{"error":{"code":"FORBIDDEN","message":"Server status is restricted to localhost on the host PC."}}',
                )
                return
            t0 = time.monotonic()
            try:
                payload = {"data": build_server_status()}
                body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
                self._send_bytes(200, "application/json; charset=utf-8", body)
                record_request(self.server.server_port, method, clean_path, 200, (time.monotonic() - t0) * 1000)
            except Exception as exc:
                record_event("ERROR", "STATUS_ERROR", str(exc))
                err = json.dumps({"error": {"code": "INTERNAL_ERROR", "message": str(exc)}}).encode("utf-8")
                self._send_bytes(500, "application/json; charset=utf-8", err)
            return

        raw_body = b""
        if method in ("POST", "PATCH", "PUT"):
            length = int(self.headers.get("Content-Length", "0") or "0")
            if length > 0:
                raw_body = self.rfile.read(length)

        with RELOAD_STATE["lock"]:
            reload_info = {
                "generation": RELOAD_STATE["generation"],
                "lastReload": RELOAD_STATE["last_reload"],
                "lastFile": RELOAD_STATE["last_file"],
            }
            active_handlers = handlers

        t0 = time.monotonic()
        with METRICS_LOCK:
            REQ_STATS["inFlight"] += 1
        status = 500
        try:
            status, payload = active_handlers.handle_request(
                method=method,
                raw_path=self.path,
                headers=dict(self.headers),
                raw_body=raw_body,
                reload_info=reload_info,
            )
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self._send_bytes(status, "application/json; charset=utf-8", body)
        except Exception as exc:
            status = 500
            record_event("ERROR", "HTTP_500", f"{method} {clean_path}: {exc}")
            traceback.print_exc()
            err = json.dumps({"error": {"code": "INTERNAL_ERROR", "message": str(exc)}}).encode("utf-8")
            self._send_bytes(500, "application/json; charset=utf-8", err)
        finally:
            with METRICS_LOCK:
                REQ_STATS["inFlight"] = max(0, REQ_STATS["inFlight"] - 1)
            record_request(self.server.server_port, method, clean_path, status, (time.monotonic() - t0) * 1000)

    def do_OPTIONS(self):
        self._dispatch("OPTIONS")

    def do_GET(self):
        self._dispatch("GET")

    def do_POST(self):
        self._dispatch("POST")

    def do_PATCH(self):
        self._dispatch("PATCH")

    def do_DELETE(self):
        self._dispatch("DELETE")


def make_handler(default_html: str) -> type[ManipurHandler]:
    class BoundHandler(ManipurHandler):
        pass
    BoundHandler.default_html = default_html
    return BoundHandler


def main() -> None:
    host = os.environ.get("HOST", "0.0.0.0")
    port = int(os.environ.get("PORT", "8080"))
    control_port = int(os.environ.get("CONTROL_PORT", "8000"))
    SERVER_PORTS["api"] = port
    SERVER_PORTS["control"] = control_port

    if "--reset-db" in sys.argv:
        db.reset_db(config.DEFAULT_FEATURE_FLAGS)
        print("[DB] Reset and re-seeded clean SQLite database.", flush=True)
        record_event("INFO", "DB_RESET", "Reset and re-seeded clean SQLite database")
    else:
        db.init_db(config.DEFAULT_FEATURE_FLAGS)

    t = threading.Thread(target=watcher_loop, daemon=True)
    t.start()

    server = ThreadingHTTPServer((host, port), make_handler("index.html"))
    control_server = None
    if control_port > 0 and control_port != port:
        try:
            control_server = ThreadingHTTPServer((host, control_port), make_handler("control.html"))
            threading.Thread(target=control_server.serve_forever, daemon=True).start()
            record_event("INFO", "STARTUP", f"Listening on :{port} (API) and :{control_port} (server status)")
        except OSError as exc:
            SERVER_PORTS["control"] = 0
            record_event("WARN", "PORT_BIND", f"Could not bind control port :{control_port}: {exc}")
            print(f"[WARN] Could not bind control panel on {host}:{control_port}: {exc}", flush=True)
    else:
        SERVER_PORTS["control"] = 0
        record_event("INFO", "STARTUP", f"Listening on :{port} (API + /control)")

    print("============================================================", flush=True)
    print(f"  {config.APP_NAME} running!", flush=True)
    print(f"  API + Bench : http://localhost:{port}", flush=True)
    if control_server is not None:
        print(f"  Control UI  : http://localhost:{control_port}", flush=True)
    else:
        print(f"  Control UI  : http://localhost:{port}/control", flush=True)
    print(f"  Health API  : http://localhost:{port}/api/v1/health", flush=True)
    print("  Hot-Reload  : ON (config.py / handlers.py / index.html / control.html)", flush=True)
    print("  DB File     : dev-server/data/manipur_dev.db", flush=True)
    print("============================================================", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n[SHUTDOWN] Stopping server...", flush=True)
        server.server_close()
        if control_server is not None:
            control_server.shutdown()
            control_server.server_close()


if __name__ == "__main__":
    main()
