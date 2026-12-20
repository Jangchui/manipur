"""
Live-reloadable /api/v1 request handlers for Manipur Super-App local PC test server.
Edit this file and SAVE — changes apply on the next HTTP request with zero restart!
"""

import base64
import hashlib
import hmac
import json
import math
import os
import re
import secrets
import shutil
import sqlite3
import sys
import threading
import time
from collections import deque
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlparse
from urllib.request import Request as UrlRequest, urlopen as url_open

import config
import db


# ---------------------------------------------------------------------------
# Provider-agnostic GeoAdapter (Local Manipur landmarks first + Google Maps)
# ---------------------------------------------------------------------------

_GEO_CACHE_TTL_SEC = 300.0


def _google_geo_active() -> bool:
    return getattr(config, "GEO_PROVIDER", "auto") != "local" and bool(
        getattr(config, "GOOGLE_MAPS_API_KEY", "")
    )


def _google_http_get_json(url: str) -> dict | None:
    try:
        req = UrlRequest(url, headers={"User-Agent": "ManipurSuperApp/1.0"})
        timeout = float(getattr(config, "GOOGLE_GEO_TIMEOUT_S", 4.0))
        with url_open(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except Exception:
        return None


def _google_places_search(query: str, store: dict) -> list[dict]:
    if not _google_geo_active() or len(query.strip()) < 2:
        return []
    key = query.strip().lower()
    now_m = time.monotonic()
    with store["lock"]:
        cache = store.setdefault("geoSearchCache", {})
        cached = cache.get(key)
        if cached and now_m - cached["ts"] < _GEO_CACHE_TTL_SEC:
            return list(cached["items"])

    params = urlencode({
        "query": f"{query.strip()}, Manipur, India",
        "location": f"{config.IMPHAL_CENTER_LAT},{config.IMPHAL_CENTER_LNG}",
        "radius": str(config.GOOGLE_GEO_RADIUS_M),
        "region": "in",
        "key": config.GOOGLE_MAPS_API_KEY,
    })
    payload = _google_http_get_json(
        f"https://maps.googleapis.com/maps/api/place/textsearch/json?{params}"
    )
    if not payload or payload.get("status") not in ("OK", "ZERO_RESULTS"):
        return []

    items = []
    for place in (payload.get("results") or [])[:8]:
        loc = ((place.get("geometry") or {}).get("location") or {})
        lat = loc.get("lat")
        lng = loc.get("lng")
        name = (place.get("name") or "").strip()
        pid = (place.get("place_id") or "").strip()
        if lat is None or lng is None or not name or not pid:
            continue
        addr = (place.get("formatted_address") or "").strip()
        items.append({
            "id": f"gplace:{pid}",
            "locality": addr,
            "primaryName": name,
            "nameMni": name,
            "altSpellings": [],
            "pickupTip": "",
            "lat": float(lat),
            "lng": float(lng),
            "category": "GOOGLE_PLACE",
            "source": "google",
            "placeId": pid,
        })

    with store["lock"]:
        cache = store.setdefault("geoSearchCache", {})
        if len(cache) > 200:
            cache.clear()
        cache[key] = {"ts": now_m, "items": items}
    return list(items)


def _google_reverse_geocode(lat: float, lng: float, store: dict) -> dict | None:
    if not _google_geo_active():
        return None
    ckey = f"{round(lat, 5)},{round(lng, 5)}"
    now_m = time.monotonic()
    with store["lock"]:
        cache = store.setdefault("geoReverseCache", {})
        cached = cache.get(ckey)
        if cached and now_m - cached["ts"] < _GEO_CACHE_TTL_SEC:
            return dict(cached["data"])

    params = urlencode({
        "latlng": f"{lat},{lng}",
        "region": "in",
        "key": config.GOOGLE_MAPS_API_KEY,
    })
    payload = _google_http_get_json(
        f"https://maps.googleapis.com/maps/api/geocode/json?{params}"
    )
    if not payload or payload.get("status") != "OK":
        return None
    results = payload.get("results") or []
    if not results:
        return None
    top = results[0]
    formatted = (top.get("formatted_address") or "").strip()
    if not formatted:
        return None
    # Pick a concise locality/neighborhood name when available
    locality = ""
    for comp in top.get("address_components") or []:
        types = comp.get("types") or []
        if "sublocality" in types or "neighborhood" in types or "locality" in types:
            locality = comp.get("long_name") or ""
            break
    data = {
        "label": formatted.replace(", India", ""),
        "locality": locality,
        "source": "google",
        "placeId": top.get("place_id"),
    }
    with store["lock"]:
        cache = store.setdefault("geoReverseCache", {})
        if len(cache) > 300:
            cache.clear()
        cache[ckey] = {"ts": now_m, "data": data}
    return dict(data)


def _osm_geo_active() -> bool:
    return getattr(config, "GEO_PROVIDER", "auto") != "local" and bool(
        getattr(config, "OSM_NOMINATIM_ENABLED", True)
    )


def _osm_http_get_json(url: str):
    try:
        ua = getattr(config, "OSM_NOMINATIM_USER_AGENT", "ManipurSuperApp/1.0 (+local-dev)")
        req = UrlRequest(url, headers={"User-Agent": ua, "Accept-Language": "en"})
        timeout = float(getattr(config, "GOOGLE_GEO_TIMEOUT_S", 4.0))
        with url_open(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except Exception:
        return None


def _osm_allow_live_call(store: dict) -> bool:
    now_m = time.monotonic()
    with store["lock"]:
        last = store.get("lastOsmCallMono", 0.0)
        if now_m - last < 1.0:
            return False
        store["lastOsmCallMono"] = now_m
        return True


def _geo_db_cache_get(conn: sqlite3.Connection, cache_key: str):
    try:
        row = conn.execute(
            "SELECT payload_json FROM geo_cache WHERE cache_key=?",
            (cache_key,),
        ).fetchone()
        if row:
            return json.loads(row["payload_json"])
    except Exception:
        return None
    return None


def _geo_db_cache_put(conn: sqlite3.Connection, cache_key: str, kind: str, payload) -> None:
    try:
        conn.execute(
            """INSERT OR REPLACE INTO geo_cache (cache_key, kind, payload_json, updated_at)
               VALUES (?, ?, ?, ?)""",
            (cache_key, kind, json.dumps(payload, ensure_ascii=False), db.utc_now_iso()),
        )
    except Exception:
        pass


def _photon_search(query: str, store: dict, conn: sqlite3.Connection | None = None) -> list[dict]:
    """Fuzzy, diacritic-tolerant OSM search via Komoot Photon scoped to Manipur."""
    clean_q = query.strip()
    if not _osm_geo_active() or len(clean_q) < 3:
        return []
    key = clean_q.lower()
    now_m = time.monotonic()
    with store["lock"]:
        cache = store.setdefault("photonSearchCache", {})
        cached = cache.get(key)
        if cached and now_m - cached["ts"] < _GEO_CACHE_TTL_SEC:
            return list(cached["items"])

    if conn is not None:
        persisted = _geo_db_cache_get(conn, f"photon_s:{key}")
        if isinstance(persisted, list) and persisted:
            with store["lock"]:
                store.setdefault("photonSearchCache", {})[key] = {"ts": now_m, "items": persisted}
            return list(persisted)

    # Strip trailing qualifiers (e.g. "nagacheng village" -> "nagacheng") so
    # Photon matches exact village names like "Nagajeng" in one request.
    normalized_q = re.sub(
        r"\s+(village|leikai|colony|town)$", "", clean_q, flags=re.IGNORECASE
    ).strip()
    q_for_photon = normalized_q if len(normalized_q) >= 3 else clean_q

    # Photon bbox order is minLon,minLat,maxLon,maxLat (Manipur state bounds)
    params = urlencode({
        "q": q_for_photon,
        "bbox": "92.95,23.80,94.80,25.70",
        "lat": str(config.IMPHAL_CENTER_LAT),
        "lon": str(config.IMPHAL_CENTER_LNG),
        "limit": "8",
        "lang": "en",
    })
    payload = _osm_http_get_json(f"https://photon.komoot.io/api/?{params}")
    if not isinstance(payload, dict):
        return []

    items = []
    for feat in (payload.get("features") or [])[:8]:
        geom = feat.get("geometry") or {}
        coords = geom.get("coordinates") or []
        props = feat.get("properties") or {}
        if len(coords) < 2:
            continue
        try:
            lng = float(coords[0])
            lat = float(coords[1])
        except (TypeError, ValueError):
            continue
        name = str(props.get("name") or "").strip()
        if not name:
            continue
        state = str(props.get("state") or "").strip()
        if state and "manipur" not in state.lower():
            continue
        parts = []
        seen_parts = {name.lower()}
        for field in ("district", "county", "city", "state"):
            val = str(props.get(field) or "").strip()
            if not val:
                continue
            for seg in (s.strip() for s in val.split(",")):
                if seg and seg.lower() not in seen_parts:
                    parts.append(seg)
                    seen_parts.add(seg.lower())
        locality = ", ".join(parts)
        osm_type = str(props.get("osm_type") or "N")
        osm_id = str(props.get("osm_id") or "")
        if not osm_id:
            continue
        oval = str(props.get("osm_value") or "").lower()
        cat = "VILLAGE" if oval in ("village", "hamlet", "suburb", "town", "neighbourhood") else "OSM_PLACE"
        items.append({
            "id": f"osm:{osm_type}:{osm_id}",
            "locality": locality,
            "primaryName": name,
            "nameMni": name,
            "altSpellings": [],
            "pickupTip": "",
            "lat": lat,
            "lng": lng,
            "category": cat,
            "source": "osm",
        })

    if items and conn is not None:
        _geo_db_cache_put(conn, f"photon_s:{key}", "SEARCH", items)
    with store["lock"]:
        cache = store.setdefault("photonSearchCache", {})
        if len(cache) > 250:
            cache.clear()
        cache[key] = {"ts": now_m, "items": items}
    return list(items)


def _photon_reverse_geocode(lat: float, lng: float, store: dict, conn: sqlite3.Connection | None = None) -> dict | None:
    if not _osm_geo_active():
        return None
    ckey = f"{round(lat, 5)},{round(lng, 5)}"
    now_m = time.monotonic()
    with store["lock"]:
        cache = store.setdefault("photonReverseCache", {})
        cached = cache.get(ckey)
        if cached and now_m - cached["ts"] < _GEO_CACHE_TTL_SEC:
            return dict(cached["data"])

    if conn is not None:
        persisted = _geo_db_cache_get(conn, f"photon_r:{ckey}")
        if isinstance(persisted, dict) and persisted.get("label"):
            with store["lock"]:
                store.setdefault("photonReverseCache", {})[ckey] = {"ts": now_m, "data": persisted}
            return dict(persisted)

    params = urlencode({"lat": f"{lat:.6f}", "lon": f"{lng:.6f}", "lang": "en"})
    payload = _osm_http_get_json(f"https://photon.komoot.io/reverse?{params}")
    if not isinstance(payload, dict):
        return None
    feats = payload.get("features") or []
    if not feats:
        return None
    props = feats[0].get("properties") or {}
    name = str(props.get("name") or "").strip()
    street = str(props.get("street") or "").strip()
    locality = str(props.get("district") or props.get("city") or props.get("county") or "").strip()
    if name and locality and name.lower() != locality.lower():
        label = f"{name}, {locality}"
    elif street and locality and street.lower() != locality.lower():
        label = f"{street}, {locality}"
    elif name:
        label = name
    elif locality:
        label = locality
    else:
        return None
    data = {"label": label, "locality": locality or name, "source": "osm"}
    if conn is not None:
        _geo_db_cache_put(conn, f"photon_r:{ckey}", "REVERSE", data)
    with store["lock"]:
        cache = store.setdefault("photonReverseCache", {})
        if len(cache) > 300:
            cache.clear()
        cache[ckey] = {"ts": now_m, "data": data}
    return dict(data)


def _osm_nominatim_search(query: str, store: dict) -> list[dict]:
    clean_q = query.strip()
    if not _osm_geo_active() or len(clean_q) < 3:
        return []
    key = clean_q.lower()
    now_m = time.monotonic()
    with store["lock"]:
        cache = store.setdefault("osmSearchCache", {})
        cached = cache.get(key)
        if cached and now_m - cached["ts"] < _GEO_CACHE_TTL_SEC:
            return list(cached["items"])

    if not _osm_allow_live_call(store):
        return []

    def _run_osm_query(qtext: str) -> list:
        full_q = qtext if "manipur" in qtext.lower() else f"{qtext}, Manipur, India"
        params = urlencode({
            "q": full_q,
            "format": "jsonv2",
            "addressdetails": "1",
            "limit": "8",
            "countrycodes": "in",
            "viewbox": getattr(config, "OSM_VIEWBOX_MANIPUR", "92.95,25.70,94.80,23.80"),
            "bounded": "0",
        })
        res = _osm_http_get_json(f"https://nominatim.openstreetmap.org/search?{params}")
        return res if isinstance(res, list) else []

    # Strip trailing generic qualifiers (e.g. "nagacheng village" -> "nagacheng")
    # so a single Nominatim query matches both "Nagacheng" and "Nagacheng Village".
    normalized_q = re.sub(
        r"\s+(village|leikai|colony)$", "", clean_q, flags=re.IGNORECASE
    ).strip()
    query_for_osm = normalized_q if len(normalized_q) >= 3 else clean_q
    raw_results = _run_osm_query(query_for_osm)

    items = []
    for place in raw_results[:8]:
        try:
            lat = float(place["lat"])
            lng = float(place["lon"])
        except (KeyError, TypeError, ValueError):
            continue
        display = (place.get("display_name") or "").strip()
        short_name = (place.get("name") or "").strip()
        if not short_name and display:
            short_name = display.split(",")[0].strip()
        if not short_name:
            continue
        # Trim trailing ", India" for cleaner subtitle
        locality = display
        if locality.lower().startswith(short_name.lower() + ","):
            locality = locality[len(short_name) + 1:].strip()
        locality = re.sub(r",\s*India$", "", locality).strip()
        osm_type = str(place.get("osm_type") or "n")
        osm_id = str(place.get("osm_id") or place.get("place_id") or "")
        if not osm_id:
            continue
        ptype = str(place.get("type") or "").lower()
        cat = "VILLAGE" if ptype in ("village", "hamlet", "suburb") else "OSM_PLACE"
        items.append({
            "id": f"osm:{osm_type}:{osm_id}",
            "locality": locality,
            "primaryName": short_name,
            "nameMni": short_name,
            "altSpellings": [],
            "pickupTip": "",
            "lat": lat,
            "lng": lng,
            "category": cat,
            "source": "osm",
        })

    # Prefer Manipur results first when global fallback hits outside state
    items.sort(key=lambda x: 0 if "manipur" in x["locality"].lower() else 1)

    with store["lock"]:
        cache = store.setdefault("osmSearchCache", {})
        if len(cache) > 250:
            cache.clear()
        cache[key] = {"ts": now_m, "items": items}
    return list(items)


def _osm_reverse_geocode(lat: float, lng: float, store: dict) -> dict | None:
    if not _osm_geo_active():
        return None
    ckey = f"{round(lat, 5)},{round(lng, 5)}"
    now_m = time.monotonic()
    with store["lock"]:
        cache = store.setdefault("osmReverseCache", {})
        cached = cache.get(ckey)
        if cached and now_m - cached["ts"] < _GEO_CACHE_TTL_SEC:
            return dict(cached["data"])

    if not _osm_allow_live_call(store):
        return None

    params = urlencode({
        "lat": f"{lat:.6f}",
        "lon": f"{lng:.6f}",
        "format": "jsonv2",
        "addressdetails": "1",
        "zoom": "16",
    })
    payload = _osm_http_get_json(f"https://nominatim.openstreetmap.org/reverse?{params}")
    if not isinstance(payload, dict):
        return None
    display = (payload.get("display_name") or "").strip()
    if not display:
        return None
    addr = payload.get("address") or {}
    locality = (
        addr.get("village")
        or addr.get("hamlet")
        or addr.get("suburb")
        or addr.get("neighbourhood")
        or addr.get("town")
        or addr.get("city")
        or ""
    )
    name = (payload.get("name") or "").strip()
    road = (addr.get("road") or "").strip()
    if name and locality and name.lower() != locality.lower():
        label = f"{name}, {locality}"
    elif road and locality:
        label = f"{road}, {locality}"
    elif locality:
        label = locality
    else:
        label = re.sub(r",\s*India$", "", display).strip()
    data = {
        "label": label,
        "locality": locality,
        "source": "osm",
    }
    with store["lock"]:
        cache = store.setdefault("osmReverseCache", {})
        if len(cache) > 300:
            cache.clear()
        cache[ckey] = {"ts": now_m, "data": data}
    return dict(data)


# ---------------------------------------------------------------------------
# Live Telemetry (survives hot-reloads on an already-running server!)
# ---------------------------------------------------------------------------

_QUIET_PATHS = {"/api/v1/server/status", "/api/v1/live-version", "/api/v1/admin/server-condition"}


_LIVE_CLIENT_TTL_SEC = 15.0


def _get_telemetry() -> dict:
    store = getattr(sys, "_manipur_live_telemetry", None)
    if store is None:
        store = {
            "lock": threading.Lock(),
            "startedMono": time.monotonic(),
            "startedAt": db.utc_now_iso(),
            "lastReloadGen": None,
            "total": 0,
            "inFlight": 0,
            "errors4xx": 0,
            "errors5xx": 0,
            "pollRequests": 0,
            "byMethod": {},
            "recentRequests": deque(maxlen=80),
            "events": deque(maxlen=50),
            "liveClients": {},
        }
        sys._manipur_live_telemetry = store
    else:
        store.setdefault("liveClients", {})
    return store


def _touch_live_client(store: dict, headers: dict) -> None:
    auth = headers.get("Authorization") or headers.get("authorization") or ""
    if not auth.startswith("Bearer "):
        return
    token = auth[7:].strip()
    if not token:
        return
    claims = verify_token(headers)
    if not claims:
        return
    key = hashlib.sha256(token.encode("utf-8")).hexdigest()[:12]
    role = claims.get("role") or "UNKNOWN"
    now_m = time.monotonic()
    with store["lock"]:
        clients = store.setdefault("liveClients", {})
        clients[key] = {"role": role, "lastSeen": now_m}
        # Prune stale clients
        stale = [k for k, v in clients.items() if now_m - v["lastSeen"] > _LIVE_CLIENT_TTL_SEC]
        for k in stale:
            del clients[k]


def _get_live_clients_summary(store: dict) -> dict:
    now_m = time.monotonic()
    by_role: dict[str, int] = {}
    with store["lock"]:
        clients = store.setdefault("liveClients", {})
        stale = [k for k, v in clients.items() if now_m - v["lastSeen"] > _LIVE_CLIENT_TTL_SEC]
        for k in stale:
            del clients[k]
        for v in clients.values():
            r = v["role"]
            by_role[r] = by_role.get(r, 0) + 1
    return {"total": sum(by_role.values()), "ttlSec": int(_LIVE_CLIENT_TTL_SEC), "byRole": by_role}


def _record_event(store: dict, level: str, kind: str, message: str) -> None:
    with store["lock"]:
        store["events"].appendleft({
            "ts": db.utc_now_iso(),
            "level": level,
            "kind": kind,
            "message": message,
        })


def _read_system_condition(db_path: Path) -> dict:
    mem: dict[str, int] = {}
    try:
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            parts = line.split(":")
            if len(parts) == 2:
                val = parts[1].strip().split()[0]
                if val.isdigit():
                    mem[parts[0]] = int(val) * 1024
    except OSError:
        pass

    ram_total = mem.get("MemTotal", 0)
    ram_avail = mem.get("MemAvailable", mem.get("MemFree", 0))
    ram_used = max(0, ram_total - ram_avail)
    ram_pct = round((ram_used / ram_total) * 100, 1) if ram_total > 0 else 0.0

    swap_total = mem.get("SwapTotal", 0)
    swap_free = mem.get("SwapFree", 0)
    swap_used = max(0, swap_total - swap_free)
    swap_pct = round((swap_used / swap_total) * 100, 1) if swap_total > 0 else 0.0

    try:
        du = shutil.disk_usage(str(db_path.parent if db_path.parent.exists() else Path(".")))
        disk_total, disk_used, disk_free = du.total, du.used, du.free
        disk_pct = round((disk_used / disk_total) * 100, 1) if disk_total > 0 else 0.0
    except OSError:
        disk_total = disk_used = disk_free = 0
        disk_pct = 0.0

    try:
        l1, l5, l15 = os.getloadavg()
        load_avg = [round(l1, 2), round(l5, 2), round(l15, 2)]
    except OSError:
        load_avg = [0.0, 0.0, 0.0]

    wal_path = Path(str(db_path) + "-wal")
    return {
        "pid": os.getpid(),
        "cpuCores": os.cpu_count() or 1,
        "loadAvg": load_avg,
        "pythonVersion": sys.version.split()[0],
        "ram": {"totalBytes": ram_total, "usedBytes": ram_used, "availableBytes": ram_avail, "usedPct": ram_pct},
        "swap": {"totalBytes": swap_total, "usedBytes": swap_used, "usedPct": swap_pct},
        "disk": {"totalBytes": disk_total, "usedBytes": disk_used, "freeBytes": disk_free, "usedPct": disk_pct},
        "dbSizeBytes": db_path.stat().st_size if db_path.exists() else 0,
        "walSizeBytes": wal_path.stat().st_size if wal_path.exists() else 0,
    }


def _build_server_condition(conn: sqlite3.Connection, reload_info: dict | None, store: dict) -> dict:
    status = _build_live_server_status(conn, reload_info, store)
    sys_info = _read_system_condition(db.DB_PATH)
    reqs = status["traffic"]["recentRequests"]
    latencies = [r["ms"] for r in reqs if isinstance(r.get("ms"), (int, float))]
    avg_ms = round(sum(latencies) / len(latencies), 1) if latencies else 0.0
    last_ms = latencies[0] if latencies else 0.0

    reasons: list[str] = []
    level = "HEALTHY"
    if status["zone"]["status"] == "PAUSED":
        level = "PAUSED"
        reasons.append("Service zone IMPHAL_CORE is PAUSED")
    if not status["db"]["ledgerBalanced"]:
        level = "CRITICAL"
        reasons.append("Ledger is UNBALANCED")
    if sys_info["ram"]["usedPct"] >= 90:
        level = "CRITICAL" if level != "CRITICAL" else level
        reasons.append(f"RAM usage critical ({sys_info['ram']['usedPct']}%)")
    elif sys_info["ram"]["usedPct"] >= 75:
        if level == "HEALTHY":
            level = "WARN"
        reasons.append(f"RAM usage elevated ({sys_info['ram']['usedPct']}%)")
    if sys_info["disk"]["usedPct"] >= 90:
        level = "CRITICAL"
        reasons.append(f"Disk usage critical ({sys_info['disk']['usedPct']}%)")
    elif sys_info["disk"]["usedPct"] >= 80:
        if level == "HEALTHY":
            level = "WARN"
        reasons.append(f"Disk usage elevated ({sys_info['disk']['usedPct']}%)")
    if status["traffic"]["errors5xx"] > 0:
        if level == "HEALTHY":
            level = "WARN"
        reasons.append(f"{status['traffic']['errors5xx']} HTTP 5xx error(s) recorded")
    if status["db"]["openIncidents"] > 0:
        if level == "HEALTHY":
            level = "WARN"
        reasons.append(f"{status['db']['openIncidents']} open incident(s)")

    status["condition"] = {
        "level": level,
        "reasons": reasons or ["All checks within normal thresholds"],
        "avgLatencyMs": avg_ms,
        "lastLatencyMs": last_ms,
    }
    status["system"] = sys_info

    # Aggregate-only platform counters (zero PII, expiry-aware & honest buckets)
    now_iso = db.utc_now_iso()
    users_by_role = {r["role"]: r["cnt"] for r in conn.execute("SELECT role, COUNT(*) AS cnt FROM users GROUP BY role").fetchall()}
    providers_online = conn.execute("SELECT COUNT(*) FROM providers WHERE is_online=1").fetchone()[0]
    providers_offline = conn.execute("SELECT COUNT(*) FROM providers WHERE is_online=0").fetchone()[0]
    providers_online_idle = conn.execute("SELECT COUNT(*) FROM providers WHERE is_online=1 AND current_status='IDLE'").fetchone()[0]
    providers_online_busy = conn.execute("SELECT COUNT(*) FROM providers WHERE is_online=1 AND current_status='BUSY'").fetchone()[0]
    providers_approved = conn.execute("SELECT COUNT(*) FROM providers WHERE verification_status='APPROVED'").fetchone()[0]

    offers_by_status = {r["status"]: r["cnt"] for r in conn.execute("SELECT status, COUNT(*) AS cnt FROM dispatch_offers GROUP BY status").fetchall()}
    offers_live_pending = conn.execute("SELECT COUNT(*) FROM dispatch_offers WHERE status='SENT' AND expires_at >= ?", (now_iso,)).fetchone()[0]
    offers_expired_sent = conn.execute("SELECT COUNT(*) FROM dispatch_offers WHERE status='SENT' AND expires_at < ?", (now_iso,)).fetchone()[0]

    quotes_total = conn.execute("SELECT COUNT(*) FROM fare_quotes").fetchone()[0]
    quotes_consumed = conn.execute("SELECT COUNT(*) FROM fare_quotes WHERE consumed_at IS NOT NULL").fetchone()[0]
    quotes_live = conn.execute("SELECT COUNT(*) FROM fare_quotes WHERE consumed_at IS NULL AND expires_at >= ?", (now_iso,)).fetchone()[0]
    quotes_expired = conn.execute("SELECT COUNT(*) FROM fare_quotes WHERE consumed_at IS NULL AND expires_at < ?", (now_iso,)).fetchone()[0]

    landmarks_total = conn.execute("SELECT COUNT(*) FROM landmarks").fetchone()[0]
    zones_total = conn.execute("SELECT COUNT(*) FROM service_zones").fetchone()[0]
    zones_active = conn.execute("SELECT COUNT(*) FROM service_zones WHERE status='ACTIVE'").fetchone()[0]
    incidents_total = conn.execute("SELECT COUNT(*) FROM incidents").fetchone()[0]
    consents_total = conn.execute("SELECT COUNT(*) FROM consent_records").fetchone()[0]
    status_events_total = conn.execute("SELECT COUNT(*) FROM status_events").fetchone()[0]
    flags_enabled = sum(1 for v in status["featureFlags"].values() if v)
    flags_total = len(status["featureFlags"])

    rides_by_status = status["db"]["ridesByStatus"]
    rides_in_progress = sum(rides_by_status.get(s, 0) for s in ("ASSIGNED", "DRIVER_ARRIVED", "TRIP_STARTED"))
    rides_waiting_offer = conn.execute(
        """SELECT COUNT(DISTINCT b.id) FROM ride_bookings b
           JOIN dispatch_offers o ON o.booking_id = b.id
           WHERE b.status='OFFERING' AND o.status='SENT' AND o.expires_at >= ?""",
        (now_iso,),
    ).fetchone()[0]
    rides_offering_total = rides_by_status.get("OFFERING", 0)
    rides_unassigned_offering = max(0, rides_offering_total - rides_waiting_offer)
    rides_completed = sum(v for k, v in rides_by_status.items() if k in ("COMPLETED", "TRIP_COMPLETED"))
    rides_cancelled = sum(v for k, v in rides_by_status.items() if k.startswith("CANCELLED"))
    rides_active = rides_in_progress + rides_waiting_offer

    live_clients = _get_live_clients_summary(store)
    status["db"]["pendingOffers"] = offers_live_pending

    status["counters"] = {
        "liveClients": live_clients,
        "users": {"total": sum(users_by_role.values()), "customers": users_by_role.get("CUSTOMER", 0), "byRole": users_by_role},
        "providers": {
            "total": status["db"]["providersTotal"],
            "online": providers_online,
            "offline": providers_offline,
            "approved": providers_approved,
            "onlineIdle": providers_online_idle,
            "onlineBusy": providers_online_busy,
        },
        "rides": {
            "total": status["db"]["ridesTotal"],
            "active": rides_active,
            "inProgress": rides_in_progress,
            "waitingOffer": rides_waiting_offer,
            "unassignedOffering": rides_unassigned_offering,
            "completed": rides_completed,
            "cancelled": rides_cancelled,
            "byStatus": rides_by_status,
        },
        "offers": {
            "total": sum(offers_by_status.values()),
            "pending": offers_live_pending,
            "expired": offers_expired_sent,
            "accepted": offers_by_status.get("ACCEPTED", 0),
            "declined": offers_by_status.get("DECLINED", 0),
            "superseded": offers_by_status.get("SUPERSEDED", 0),
        },
        "quotes": {
            "total": quotes_total,
            "live": quotes_live,
            "consumed": quotes_consumed,
            "expired": quotes_expired,
        },
        "zones": {"total": zones_total, "active": zones_active},
        "flags": {"enabled": flags_enabled, "total": flags_total},
        "incidents": {"open": status["db"]["openIncidents"], "total": incidents_total},
        "landmarks": landmarks_total,
        "consents": consents_total,
        "ledgerEntries": status["db"]["ledgerEntries"],
        "auditLogs": status["db"]["auditCount"],
        "statusEvents": status_events_total,
    }
    return status


def _build_live_server_status(conn: sqlite3.Connection, reload_info: dict | None, store: dict) -> dict:
    rel = reload_info or {"generation": 0, "lastReload": db.utc_now_iso(), "lastFile": "unknown"}
    db_path = db.DB_PATH
    db_size = db_path.stat().st_size if db_path.exists() else 0

    zrow = conn.execute("SELECT code, status, updated_at FROM service_zones WHERE code='IMPHAL_CORE'").fetchone()
    zone = {"code": zrow["code"], "status": zrow["status"], "updatedAt": zrow["updated_at"]} if zrow else {"code": "IMPHAL_CORE", "status": "UNKNOWN", "updatedAt": None}
    flags = {r["key"]: bool(r["enabled"]) for r in conn.execute("SELECT key, enabled FROM feature_flags ORDER BY key").fetchall()}
    providers_total = conn.execute("SELECT COUNT(*) FROM providers").fetchone()[0]
    providers_online = conn.execute("SELECT COUNT(*) FROM providers WHERE is_online=1").fetchone()[0]
    rides_by_status = {r["status"]: r["cnt"] for r in conn.execute("SELECT status, COUNT(*) AS cnt FROM ride_bookings GROUP BY status").fetchall()}
    pending_offers = conn.execute("SELECT COUNT(*) FROM dispatch_offers WHERE status='SENT'").fetchone()[0]
    open_incidents = conn.execute("SELECT COUNT(*) FROM incidents WHERE status='OPEN'").fetchone()[0]
    ledger_entries = conn.execute("SELECT COUNT(*) FROM ledger_entries").fetchone()[0]
    dr_total = conn.execute("SELECT COALESCE(SUM(amount_paise),0) FROM ledger_entries WHERE direction='DR'").fetchone()[0]
    cr_total = conn.execute("SELECT COALESCE(SUM(amount_paise),0) FROM ledger_entries WHERE direction='CR'").fetchone()[0]
    audit_count = conn.execute("SELECT COUNT(*) FROM audit_logs").fetchone()[0]
    recent_audit = [
        {"action": a["action"], "actorRole": a["actor_role"], "resourceType": a["resource_type"], "createdAt": a["created_at"]}
        for a in conn.execute(
            "SELECT action, actor_role, resource_type, created_at FROM audit_logs ORDER BY created_at DESC LIMIT 12"
        ).fetchall()
    ]

    with store["lock"]:
        traffic = {
            "total": store["total"],
            "inFlight": store["inFlight"],
            "errors4xx": store["errors4xx"],
            "errors5xx": store["errors5xx"],
            "pollRequests": store["pollRequests"],
            "byMethod": dict(store["byMethod"]),
            "recentRequests": list(store["recentRequests"]),
        }
        events = list(store["events"])

    return {
        "uptimeSec": int(time.monotonic() - store["startedMono"]),
        "startedAt": store["startedAt"],
        "ports": {"api": 8080, "control": 8000},
        "reload": rel,
        "config": {
            "appName": config.APP_NAME,
            "version": config.APP_VERSION,
            "commissionBps": config.COMMISSION_BPS,
            "gst9_5Bps": config.GST_9_5_BPS,
            "minMultiplier": config.MIN_MULTIPLIER,
            "maxMultiplier": config.MAX_MULTIPLIER,
            "quoteTtlSec": config.QUOTE_TTL_SECONDS,
            "offerTtlSec": config.OFFER_TTL_SECONDS,
        },
        "zone": zone,
        "featureFlags": flags,
        "db": {
            "file": str(db_path.name),
            "sizeBytes": db_size,
            "providersOnline": providers_online,
            "providersTotal": providers_total,
            "ridesByStatus": rides_by_status,
            "ridesTotal": sum(rides_by_status.values()),
            "pendingOffers": pending_offers,
            "openIncidents": open_incidents,
            "ledgerEntries": ledger_entries,
            "ledgerBalanced": dr_total == cr_total,
            "auditCount": audit_count,
        },
        "traffic": traffic,
        "events": events,
        "recentAudit": recent_audit,
    }


# ---------------------------------------------------------------------------
# Helpers: envelope, auth tokens, math (integer paise), audit, ledger
# ---------------------------------------------------------------------------

def ok(data: dict | list, reload_info: dict | None = None, status: int = 200):
    meta = {"serverTime": db.utc_now_iso()}
    if reload_info:
        meta["reload"] = reload_info
    return status, {"data": data, "meta": meta}


def err(code: str, message: str, status: int = 400, details: dict | None = None):
    payload = {
        "error": {
            "code": code,
            "message": message,
            "details": details or {},
        },
        "meta": {"serverTime": db.utc_now_iso()},
    }
    return status, payload


def sign_token(user_id: str, role: str, phone: str) -> str:
    header = base64.urlsafe_b64encode(json.dumps({"alg": "HS256", "typ": "JWT"}).encode()).decode().rstrip("=")
    exp = int((datetime.now(timezone.utc) + timedelta(hours=24)).timestamp())
    body = base64.urlsafe_b64encode(
        json.dumps({"sub": user_id, "role": role, "phone": phone, "jti": db.new_id(), "exp": exp}).encode()
    ).decode().rstrip("=")
    msg = f"{header}.{body}".encode()
    sig = base64.urlsafe_b64encode(hmac.new(config.JWT_SECRET.encode(), msg, hashlib.sha256).digest()).decode().rstrip("=")
    return f"{header}.{body}.{sig}"


def verify_token(headers: dict) -> dict | None:
    auth = headers.get("Authorization") or headers.get("authorization") or ""
    if not auth.startswith("Bearer "):
        return None
    token = auth[7:].strip()
    parts = token.split(".")
    if len(parts) != 3:
        return None
    msg = f"{parts[0]}.{parts[1]}".encode()
    expected = base64.urlsafe_b64encode(hmac.new(config.JWT_SECRET.encode(), msg, hashlib.sha256).digest()).decode().rstrip("=")
    if not hmac.compare_digest(expected, parts[2]):
        return None
    pad = "=" * (-len(parts[1]) % 4)
    try:
        claims = json.loads(base64.urlsafe_b64decode(parts[1] + pad).decode())
    except Exception:
        return None
    if claims.get("exp", 0) < int(datetime.now(timezone.utc).timestamp()):
        return None
    return claims


def parse_json(raw_body: bytes) -> dict:
    if not raw_body:
        return {}
    try:
        return json.loads(raw_body.decode("utf-8"))
    except Exception:
        return {}


def straight_distance_m(lat1: float, lng1: float, lat2: float, lng2: float) -> int:
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return int(2 * r * math.asin(math.sqrt(a)))


def haversine_m(lat1: float, lng1: float, lat2: float, lng2: float) -> int:
    # Apply 1.25x Imphal urban road curvature factor for trip fare estimates
    return max(500, int(straight_distance_m(lat1, lng1, lat2, lng2) * 1.25))


def calculate_fare(vehicle_category: str, distance_m: int, raw_multiplier: float = 1.0) -> tuple[int, dict, float]:
    rate = config.VEHICLE_RATES[vehicle_category]
    multiplier = max(config.MIN_MULTIPLIER, min(config.MAX_MULTIPLIER, float(raw_multiplier)))
    extra_m = max(0, distance_m - rate["base_dist_m"])
    extra_paise = int(round((extra_m / 1000.0) * rate["per_km_paise"]))
    subtotal_paise = max(rate["min_paise"], int(round((rate["base_paise"] + extra_paise) * multiplier)))
    # GST Section 9(5) 5% deemed-supplier tax (illustrative tax-exclusive line for transparent quote)
    gst_paise = int(round(subtotal_paise * (config.GST_9_5_BPS / 10000.0)))
    total_paise = subtotal_paise + gst_paise
    commission_paise = int(round(subtotal_paise * (config.COMMISSION_BPS / 10000.0)))
    driver_net_paise = subtotal_paise - commission_paise
    breakdown = {
        "basePaise": rate["base_paise"],
        "distancePaise": extra_paise,
        "subtotalPaise": subtotal_paise,
        "gst9_5Paise": gst_paise,
        "totalPaise": total_paise,
        "commissionPaise": commission_paise,
        "commissionBps": config.COMMISSION_BPS,
        "driverNetPaise": driver_net_paise,
        "multiplierApplied": multiplier,
    }
    return total_paise, breakdown, multiplier


def log_audit(conn: sqlite3.Connection, actor_id: str | None, actor_role: str | None, action: str, rtype: str, rid: str, diff: dict | None = None):
    conn.execute(
        """INSERT INTO audit_logs (id, actor_id, actor_role, action, resource_type, resource_id, diff_json, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
        (db.new_id(), actor_id, actor_role, action, rtype, rid, json.dumps(diff or {}), db.utc_now_iso()),
    )


def log_status(conn: sqlite3.Connection, etype: str, eid: str, from_s: str | None, to_s: str, actor_id: str | None, reason: str = ""):
    conn.execute(
        """INSERT INTO status_events (id, entity_type, entity_id, from_status, to_status, actor_id, reason_code, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
        (db.new_id(), etype, eid, from_s, to_s, actor_id, reason, db.utc_now_iso()),
    )


def get_flags(conn: sqlite3.Connection) -> dict[str, bool]:
    rows = conn.execute("SELECT key, enabled FROM feature_flags").fetchall()
    return {r["key"]: bool(r["enabled"]) for r in rows}


def check_idempotency(conn: sqlite3.Connection, headers: dict, user_id: str, endpoint: str, raw_body: bytes):
    key = (headers.get("Idempotency-Key") or headers.get("idempotency-key") or "").strip()
    if not key:
        return None, None, None
    req_hash = hashlib.sha256(raw_body or b"").hexdigest()
    row = conn.execute(
        "SELECT request_hash, response_status, response_body_json FROM idempotency_keys WHERE idem_key=? AND scope_user_id=? AND endpoint=?",
        (key, user_id, endpoint),
    ).fetchone()
    if row:
        if row["request_hash"] != req_hash:
            return key, req_hash, err("IDEMPOTENCY_CONFLICT", "Idempotency-Key reused with different payload", 409)
        return key, req_hash, (row["response_status"], json.loads(row["response_body_json"]))
    return key, req_hash, None


def save_idempotency(conn: sqlite3.Connection, key: str | None, user_id: str, endpoint: str, req_hash: str | None, status: int, body: dict):
    if not key:
        return
    conn.execute(
        """INSERT OR IGNORE INTO idempotency_keys (idem_key, scope_user_id, endpoint, request_hash, response_status, response_body_json, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?)""",
        (key, user_id, endpoint, req_hash, status, json.dumps(body, ensure_ascii=False), db.utc_now_iso()),
    )


def post_ride_ledger(conn: sqlite3.Connection, booking: sqlite3.Row, actor_id: str) -> str:
    """
    Posts balanced double-entry immutable journal for a completed ride.
    Asserts SUM(DR) == SUM(CR) inside the transaction!
    """
    bd = json.loads(booking["fare_breakdown_json"])
    total = int(booking["final_fare_paise"])
    gst = int(bd["gst9_5Paise"])
    commission = int(bd["commissionPaise"])
    driver_net = total - gst - commission
    provider_id = booking["provider_id"]
    journal_id = db.new_id()
    now = db.utc_now_iso()

    debit_account = (
        f"PROVIDER_CASH_IN_HAND:{provider_id}"
        if booking["payment_mode"] == "CASH"
        else "GATEWAY_CLEARING_ASSET"
    )
    entries = [
        (debit_account, "DR", total, "FARE_GROSS", "Customer fare collected"),
        (f"PROVIDER_PAYABLE:{provider_id}", "CR", driver_net, "FARE_GROSS", "Driver net earnings (>=80% subtotal)"),
        ("PLATFORM_COMMISSION_REV", "CR", commission, "COMMISSION", f"Platform commission ({bd['commissionBps']} bps)"),
        ("GST_9_5_PAYABLE", "CR", gst, "GST_9_5", "GST Section 9(5) deemed-supplier liability"),
    ]
    dr_sum = sum(e[2] for e in entries if e[1] == "DR")
    cr_sum = sum(e[2] for e in entries if e[1] == "CR")
    if dr_sum != cr_sum:
        raise ValueError(f"Unbalanced ledger journal: DR={dr_sum} CR={cr_sum}")

    for acct, direction, amt, etype, memo in entries:
        if amt <= 0:
            continue
        conn.execute(
            """INSERT INTO ledger_entries
               (id, journal_id, account_code, direction, amount_paise, entry_type, booking_id, memo, created_by, created_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (db.new_id(), journal_id, acct, direction, amt, etype, booking["id"], memo, actor_id, now),
        )

    # Update provider cached cash_owed_paise when cash ride completes
    if booking["payment_mode"] == "CASH":
        owed_delta = commission + gst
        conn.execute(
            "UPDATE providers SET cash_owed_paise = cash_owed_paise + ? WHERE id = ?",
            (owed_delta, provider_id),
        )
    return journal_id


def row_to_ride(r: sqlite3.Row, conn: sqlite3.Connection) -> dict:
    driver = None
    if r["provider_id"]:
        p = conn.execute(
            "SELECT id, provider_code, full_name, phone_e164, vehicle_category, plate_number, vehicle_model, rating_avg, lat, lng, last_location_at FROM providers WHERE id=?",
            (r["provider_id"],),
        ).fetchone()
        if p:
            driver = dict(p)
    return {
        "id": r["id"],
        "bookingCode": r["booking_code"],
        "status": r["status"],
        "source": r["source"],
        "vehicleCategory": r["vehicle_category"],
        "pickupLabel": r["pickup_label"],
        "dropLabel": r["drop_label"],
        "pickupLat": r["pickup_lat"],
        "pickupLng": r["pickup_lng"],
        "dropLat": r["drop_lat"],
        "dropLng": r["drop_lng"],
        "pickupNote": r["pickup_note"],
        "distanceM": r["distance_m"],
        "rideOtp": r["ride_otp"],
        "paymentMode": r["payment_mode"],
        "paymentStatus": r["payment_status"],
        "estimatedFarePaise": r["estimated_fare_paise"],
        "finalFarePaise": r["final_fare_paise"],
        "breakdown": json.loads(r["fare_breakdown_json"]),
        "driver": driver,
        "cancelReasonCode": r["cancel_reason_code"],
        "createdAt": r["created_at"],
        "updatedAt": r["updated_at"],
    }


# ---------------------------------------------------------------------------
# Main Request Router
# ---------------------------------------------------------------------------

def handle_request(method: str, raw_path: str, headers: dict, raw_body: bytes, reload_info: dict):
    parsed = urlparse(raw_path)
    path = parsed.path.rstrip("/") or "/"
    qs = parse_qs(parsed.query)
    body = parse_json(raw_body)
    store = _get_telemetry()
    _touch_live_client(store, headers)
    gen = (reload_info or {}).get("generation")
    if gen is not None and store["lastReloadGen"] != gen:
        store["lastReloadGen"] = gen
        _record_event(store, "INFO", "HOT_RELOAD", f"Active generation #{gen} ({reload_info.get('lastFile', 'unknown')})")

    t0 = time.monotonic()
    is_quiet = path in _QUIET_PATHS
    if not is_quiet:
        with store["lock"]:
            store["inFlight"] += 1

    def _finish(result):
        status_code = result[0]
        ms = round((time.monotonic() - t0) * 1000, 1)
        with store["lock"]:
            if is_quiet:
                store["pollRequests"] += 1
            else:
                store["inFlight"] = max(0, store["inFlight"] - 1)
                store["total"] += 1
                if 400 <= status_code < 500:
                    store["errors4xx"] += 1
                elif status_code >= 500:
                    store["errors5xx"] += 1
                store["byMethod"][method] = store["byMethod"].get(method, 0) + 1
                store["recentRequests"].appendleft({
                    "ts": db.utc_now_iso(),
                    "port": 8080,
                    "method": method,
                    "path": path,
                    "status": status_code,
                    "ms": ms,
                })
        return result

    try:
        return _finish(_handle_request_inner(method, path, qs, headers, raw_body, body, reload_info, store))
    except Exception as exc:
        if not is_quiet:
            with store["lock"]:
                store["inFlight"] = max(0, store["inFlight"] - 1)
                store["total"] += 1
                store["errors5xx"] += 1
        _record_event(store, "ERROR", "HTTP_500", f"{method} {path}: {exc}")
        raise


def _handle_request_inner(method: str, path: str, qs: dict, headers: dict, raw_body: bytes, body: dict, reload_info: dict, store: dict):
    conn = db.get_conn()
    try:
        db.ensure_migrations(conn)
        if path == "/favicon.ico":
            return 204, {}
        # ---- Health & Live Hot-Reload Pulse ----
        if method == "GET" and path == "/api/v1/health":
            return ok({
                "status": "ok",
                "app": config.APP_NAME,
                "version": config.APP_VERSION,
                "commissionBps": config.COMMISSION_BPS,
                "gst9_5Bps": config.GST_9_5_BPS,
                "helpline": config.HELPLINE_PHONE,
            }, reload_info)

        if method == "GET" and path == "/api/v1/live-version":
            return ok(reload_info)

        if method == "GET" and path == "/api/v1/server/status":
            return ok(_build_live_server_status(conn, reload_info, store), reload_info)

        if method == "GET" and path == "/api/v1/config/bootstrap":
            flags = get_flags(conn)
            zone = dict(conn.execute("SELECT * FROM service_zones WHERE code='IMPHAL_CORE'").fetchone())
            lm_count = conn.execute("SELECT COUNT(*) FROM landmarks").fetchone()[0]
            google_on = _google_geo_active()
            osm_on = _osm_geo_active()
            provider = (
                "google+osm+local" if (google_on and osm_on)
                else "google+local" if google_on
                else "osm+local" if osm_on
                else "local"
            )
            return ok({
                "appName": config.APP_NAME,
                "appVersion": config.APP_VERSION,
                "helplinePhone": config.HELPLINE_PHONE,
                "supportedLocales": [
                    {"code": "en", "label": "English"},
                    {"code": "mni-Mtei", "label": "ꯃꯩꯇꯩꯂꯣꯟ (Meitei Mayek)"},
                ],
                "featureFlags": flags,
                "zone": zone,
                "geo": {
                    "provider": provider,
                    "googlePlacesEnabled": google_on,
                    "osmSearchEnabled": osm_on,
                    "landmarkCount": lm_count,
                },
                "commissionBps": config.COMMISSION_BPS,
                "gst9_5Bps": config.GST_9_5_BPS,
            }, reload_info)

        # ---- Auth (Username/Password + Dynamic OTP Challenges) ----
        if method == "POST" and path == "/api/v1/auth/login":
            username = (body.get("username") or "").strip().lower()
            password = body.get("password") or ""
            if not username or not password:
                return err("INVALID_CREDENTIALS", "username and password are required", 400)
            user = conn.execute("SELECT * FROM users WHERE LOWER(username)=?", (username,)).fetchone()
            if not user or not db.verify_password(password, user["password_hash"]):
                return err("INVALID_CREDENTIALS", "Invalid username or password", 401)
            safe_user = {k: v for k, v in dict(user).items() if k != "password_hash"}
            token = sign_token(user["id"], user["role"], user["phone_e164"])
            return ok({"accessToken": token, "user": safe_user}, reload_info)

        if method == "POST" and path == "/api/v1/auth/otp/request":
            phone = (body.get("phoneE164") or "").strip()
            if not phone:
                return err("INVALID_PHONE", "phoneE164 is required", 400)
            otp_code = f"{secrets.randbelow(900000) + 100000}"
            otp_hash = hashlib.sha256(f"{phone}:{otp_code}".encode("utf-8")).hexdigest()
            now = db.utc_now_iso()
            expires = (datetime.now(timezone.utc) + timedelta(seconds=config.OTP_TTL_SECONDS)).strftime("%Y-%m-%dT%H:%M:%SZ")
            cid = db.new_id()
            conn.execute(
                "INSERT INTO otp_challenges (id, phone_e164, otp_hash, expires_at, created_at) VALUES (?, ?, ?, ?, ?)",
                (cid, phone, otp_hash, expires, now),
            )
            print(f"[SMS-OTP] {phone} -> {otp_code} (expires {expires})", flush=True)
            return ok({
                "challengeId": cid,
                "phoneE164": phone,
                "expiresInSec": config.OTP_TTL_SECONDS,
                "channel": "SERVER_CONSOLE",
            }, reload_info)

        if method == "POST" and path == "/api/v1/auth/otp/verify":
            phone = (body.get("phoneE164") or "").strip()
            otp = (body.get("otp") or "").strip()
            requested_role = (body.get("role") or "CUSTOMER").upper()
            if not phone:
                return err("INVALID_PHONE", "phoneE164 is required", 400)
            if not otp:
                return err("INVALID_OTP", "otp is required", 400)

            now = db.utc_now_iso()
            otp_hash = hashlib.sha256(f"{phone}:{otp}".encode("utf-8")).hexdigest()
            ch = conn.execute(
                """SELECT * FROM otp_challenges
                   WHERE phone_e164=? AND consumed_at IS NULL
                   ORDER BY created_at DESC LIMIT 1""",
                (phone,),
            ).fetchone()
            if not ch:
                return err("INVALID_OTP", "No active OTP challenge. Request a new OTP first.", 401)
            if ch["expires_at"] < now:
                return err("OTP_EXPIRED", "OTP challenge expired. Request a new OTP.", 401)
            if not hmac.compare_digest(ch["otp_hash"], otp_hash):
                return err("INVALID_OTP", "Invalid OTP code", 401)
            conn.execute("UPDATE otp_challenges SET consumed_at=? WHERE id=?", (now, ch["id"]))

            user = conn.execute("SELECT * FROM users WHERE phone_e164=?", (phone,)).fetchone()
            if not user:
                uid = db.new_id()
                if config.BOOTSTRAP_ADMIN_PHONE and phone == config.BOOTSTRAP_ADMIN_PHONE:
                    role = "SUPER_ADMIN"
                elif getattr(config, "DEV_ALLOW_SELF_ROLE_ASSIGN", False) and requested_role in ("CUSTOMER", "PROVIDER", "SUPER_ADMIN", "OPS_AGENT", "SUPPORT_AGENT", "FINANCE_ADMIN", "SAFETY_OFFICER"):
                    role = requested_role
                elif requested_role == "PROVIDER":
                    role = "PROVIDER"
                else:
                    role = "CUSTOMER"
                conn.execute(
                    "INSERT INTO users (id, phone_e164, full_name, role, is_adult_declared, created_at) VALUES (?, ?, ?, ?, 1, ?)",
                    (uid, phone, body.get("fullName") or f"User {phone[-4:]}", role, now),
                )
                user = conn.execute("SELECT * FROM users WHERE id=?", (uid,)).fetchone()

            token = sign_token(user["id"], user["role"], user["phone_e164"])
            safe_user = {k: v for k, v in dict(user).items() if k != "password_hash"}
            return ok({
                "accessToken": token,
                "user": safe_user,
            }, reload_info)

        # ---- Public / Auth Locations & Zones ----
        if method == "GET" and path == "/api/v1/zones/resolve":
            zone = dict(conn.execute("SELECT * FROM service_zones WHERE code='IMPHAL_CORE'").fetchone())
            return ok(zone, reload_info)

        if method == "GET" and path == "/api/v1/locations/search":
            q = (qs.get("q", [""])[0] or "").strip().lower()
            raw_tokens = [t for t in re.split(r"[\s,]+", q) if t]
            qualifiers = {"village", "bazar", "bazaar", "market", "leikai", "colony", "town", "road", "manipur", "india"}
            core_tokens = [t for t in raw_tokens if t not in qualifiers] or raw_tokens
            rows = conn.execute("SELECT * FROM landmarks ORDER BY primary_name").fetchall()
            matches = []
            for r in rows:
                alts = json.loads(r["alt_spellings"])
                hay = f"{r['primary_name']} {r['locality']} {r['name_mni']} {' '.join(alts)}".lower()
                if not q or q in hay or all(tok in hay for tok in core_tokens):
                    matches.append({
                        "id": r["id"],
                        "locality": r["locality"],
                        "primaryName": r["primary_name"],
                        "nameMni": r["name_mni"],
                        "altSpellings": alts,
                        "pickupTip": r["pickup_tip"],
                        "lat": r["lat"],
                        "lng": r["lng"],
                        "category": r["category"],
                        "source": "local",
                    })
            google_used = False
            osm_used = False
            seen_names = {m["primaryName"].lower() for m in matches}

            def _merge_external(items: list[dict]) -> bool:
                added = False
                for g in items:
                    gname = g["primaryName"].lower()
                    is_dup = gname in seen_names or any(
                        straight_distance_m(g["lat"], g["lng"], m["lat"], m["lng"]) <= 50
                        for m in matches
                    )
                    if not is_dup:
                        matches.append(g)
                        seen_names.add(gname)
                        added = True
                return added

            if q and len(q) >= 2 and _google_geo_active():
                if _merge_external(_google_places_search(q, store)):
                    google_used = True
            if q and len(q) >= 3 and len(matches) < 8 and _osm_geo_active():
                photon_items = _photon_search(q, store, conn)
                if _merge_external(photon_items):
                    osm_used = True
                if not photon_items and _merge_external(_osm_nominatim_search(q, store)):
                    osm_used = True

            search_provider = (
                "google+osm+local" if (google_used and osm_used)
                else "google+local" if google_used
                else "osm+local" if osm_used
                else "local"
            )
            return ok({
                "landmarks": matches,
                "count": len(matches),
                "provider": search_provider,
                "googlePlacesEnabled": _google_geo_active(),
                "osmSearchEnabled": _osm_geo_active(),
            }, reload_info)

        if method == "GET" and path == "/api/v1/locations/reverse":
            raw_lat = (qs.get("lat", [None])[0])
            raw_lng = (qs.get("lng", [None])[0])
            try:
                lat = float(raw_lat)
                lng = float(raw_lng)
            except (TypeError, ValueError):
                return err("INVALID_COORDS", "Valid numeric lat and lng query params are required", 400)
            if not (-90.0 <= lat <= 90.0 and -180.0 <= lng <= 180.0):
                return err("INVALID_COORDS", "Coordinates out of range", 400)

            rows = conn.execute("SELECT * FROM landmarks").fetchall()
            nearest = None
            nearest_dist = None
            for r in rows:
                d_m = straight_distance_m(lat, lng, float(r["lat"]), float(r["lng"]))
                if nearest_dist is None or d_m < nearest_dist:
                    nearest_dist = d_m
                    nearest = r

            snapped = nearest is not None and nearest_dist is not None and nearest_dist <= 400
            provider = "local"
            if nearest is not None and nearest_dist is not None and nearest_dist <= 120:
                label = f"{nearest['primary_name']}"
                label_mni = f"{nearest['name_mni']}"
                locality = nearest["locality"]
                pickup_tip = nearest["pickup_tip"]
                landmark_id = nearest["id"]
            else:
                g_rev = _google_reverse_geocode(lat, lng, store)
                o_rev = (
                    None
                    if g_rev
                    else (_photon_reverse_geocode(lat, lng, store, conn) or _osm_reverse_geocode(lat, lng, store))
                )
                if g_rev:
                    provider = "google"
                    label = g_rev["label"]
                    label_mni = g_rev["label"]
                    locality = g_rev["locality"] or (nearest["locality"] if nearest and nearest_dist and nearest_dist <= 1500 else "")
                    pickup_tip = nearest["pickup_tip"] if nearest and nearest_dist and nearest_dist <= 1500 else ""
                    landmark_id = nearest["id"] if snapped else None
                elif o_rev:
                    provider = "osm"
                    label = o_rev["label"]
                    label_mni = o_rev["label"]
                    locality = o_rev["locality"] or (nearest["locality"] if nearest and nearest_dist and nearest_dist <= 1500 else "")
                    pickup_tip = nearest["pickup_tip"] if nearest and nearest_dist and nearest_dist <= 1500 else ""
                    landmark_id = nearest["id"] if snapped else None
                elif nearest is not None and nearest_dist is not None and nearest_dist <= 1500:
                    label = f"Near {nearest['primary_name']} ({nearest_dist} m)"
                    label_mni = f"{nearest['name_mni']} ꯃꯅꯥꯛꯇ ({nearest_dist} m)"
                    locality = nearest["locality"]
                    pickup_tip = nearest["pickup_tip"]
                    landmark_id = nearest["id"] if snapped else None
                else:
                    label = f"Pinned location ({lat:.5f}, {lng:.5f})"
                    label_mni = f"ꯄꯤꯟ ꯇꯧꯔꯕ ꯃꯐꯝ ({lat:.5f}, {lng:.5f})"
                    locality = ""
                    pickup_tip = ""
                    landmark_id = None

            return ok({
                "lat": round(lat, 6),
                "lng": round(lng, 6),
                "label": label,
                "labelMni": label_mni,
                "locality": locality,
                "pickupTip": pickup_tip,
                "nearestLandmarkId": landmark_id,
                "distanceM": nearest_dist,
                "snapped": snapped,
                "provider": provider,
            }, reload_info)

        # ---- Feature-Flagged Phase 6 Services (Food / Parcel) ----
        if method == "GET" and path == "/api/v1/food/outlets":
            flags = get_flags(conn)
            if not flags.get("food_enabled"):
                return err("FEATURE_DISABLED", "Food ordering is disabled until FSSAI Central License gate passes.", 403)
            return ok({"outlets": []}, reload_info)

        if method == "POST" and path == "/api/v1/parcels/quotes":
            flags = get_flags(conn)
            if not flags.get("parcel_enabled"):
                return err("FEATURE_DISABLED", "Parcel delivery is disabled in Phase 1.", 403)
            return ok({"quotes": []}, reload_info)

        # ---- Payment Webhook (HMAC-SHA256 verified, replay-guarded) ----
        m = re.fullmatch(r"/api/v1/webhooks/payments/([^/]+)", path)
        if method == "POST" and m:
            gateway = m.group(1).upper()
            sig_hdr = (headers.get("X-Signature-HMAC") or headers.get("x-signature-hmac") or "").strip()
            expected_sig = hmac.new(config.PAYMENT_WEBHOOK_SECRET.encode(), raw_body, hashlib.sha256).hexdigest()
            if not sig_hdr or not hmac.compare_digest(sig_hdr, expected_sig):
                return err("INVALID_SIGNATURE", "Invalid webhook HMAC signature", 401)
            event_id = str(body.get("eventId") or "").strip()
            order_id = str(body.get("orderId") or "").strip()
            event_status = str(body.get("status") or "PAID").upper()
            if not event_id or not order_id:
                return err("INVALID_WEBHOOK", "eventId and orderId are required", 400)
            now = db.utc_now_iso()
            conn.execute("BEGIN IMMEDIATE")
            try:
                if conn.execute("SELECT 1 FROM webhook_events WHERE external_event_id=?", (event_id,)).fetchone():
                    conn.execute("COMMIT")
                    return ok({"deduplicated": True, "eventId": event_id}, reload_info)
                order = conn.execute("SELECT * FROM payment_orders WHERE id=?", (order_id,)).fetchone()
                if not order:
                    conn.execute("ROLLBACK")
                    return err("ORDER_NOT_FOUND", "Payment order not found", 404)
                conn.execute(
                    "INSERT INTO webhook_events (external_event_id, gateway, payload_json, processed_at) VALUES (?, ?, ?, ?)",
                    (event_id, gateway, raw_body.decode("utf-8", errors="replace"), now),
                )
                conn.execute(
                    "UPDATE payment_orders SET status=?, external_payment_id=?, updated_at=? WHERE id=?",
                    (event_status, str(body.get("paymentId") or event_id), now, order_id),
                )
                if event_status == "PAID" and order["purpose"] == "CASH_SETTLEMENT" and order["reference_id"]:
                    amt = int(order["amount_paise"])
                    conn.execute(
                        "UPDATE providers SET cash_owed_paise = MAX(0, cash_owed_paise - ?) WHERE id=?",
                        (amt, order["reference_id"]),
                    )
                    jid = db.new_id()
                    conn.execute(
                        """INSERT INTO ledger_entries (id, journal_id, account_code, direction, amount_paise, entry_type, booking_id, memo, created_by, created_at)
                           VALUES (?, ?, 'GATEWAY_CLEARING_ASSET', 'DR', ?, 'CASH_SETTLEMENT', NULL, ?, ?, ?)""",
                        (db.new_id(), jid, amt, f"Cash settlement {order_id}", "WEBHOOK", now),
                    )
                    conn.execute(
                        """INSERT INTO ledger_entries (id, journal_id, account_code, direction, amount_paise, entry_type, booking_id, memo, created_by, created_at)
                           VALUES (?, ?, ?, 'CR', ?, 'CASH_SETTLEMENT', NULL, ?, ?, ?)""",
                        (db.new_id(), jid, f"PROVIDER_CASH_IN_HAND:{order['reference_id']}", amt, f"Driver settlement {order['reference_id']}", "WEBHOOK", now),
                    )
                elif event_status == "PAID" and order["purpose"] == "RIDE_FARE" and order["reference_id"]:
                    conn.execute(
                        "UPDATE ride_bookings SET payment_status='PAID', updated_at=? WHERE id=?",
                        (now, order["reference_id"]),
                    )
                log_audit(conn, "WEBHOOK", "SYSTEM", "PAYMENT_WEBHOOK", "PAYMENT_ORDER", order_id, {"status": event_status, "eventId": event_id})
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
            return ok({"processed": True, "orderId": order_id, "status": event_status}, reload_info)

        # ---- Public Signed Trip-Share View (No unrelated PII) ----
        m = re.fullmatch(r"/api/v1/public/trip-share/([^/]+)", path)
        if method == "GET" and m:
            tok = m.group(1)
            sh = conn.execute("SELECT * FROM trip_shares WHERE token=?", (tok,)).fetchone()
            if not sh:
                return err("SHARE_NOT_FOUND", "Invalid trip share link", 404)
            if sh["expires_at"] < db.utc_now_iso():
                return err("SHARE_EXPIRED", "Trip share link has expired", 410)
            r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (sh["booking_id"],)).fetchone()
            if not r:
                return err("NOT_FOUND", "Ride not found", 404)
            driver = None
            if r["provider_id"]:
                p = conn.execute(
                    "SELECT full_name, vehicle_category, plate_number, vehicle_model, lat, lng, last_location_at FROM providers WHERE id=?",
                    (r["provider_id"],),
                ).fetchone()
                if p:
                    driver = dict(p)
            return ok({
                "bookingCode": r["booking_code"],
                "status": r["status"],
                "pickupLabel": r["pickup_label"],
                "dropLabel": r["drop_label"],
                "vehicleCategory": r["vehicle_category"],
                "driver": driver,
                "expiresAt": sh["expires_at"],
                "updatedAt": r["updated_at"],
            }, reload_info)

        # ---- Protected Routes ----
        raw_auth = (headers.get("Authorization") or headers.get("authorization") or "")
        bearer_token = raw_auth[7:].strip() if raw_auth.startswith("Bearer ") else ""
        revoked = store.setdefault("revokedTokens", set())
        if bearer_token and hashlib.sha256(bearer_token.encode("utf-8")).hexdigest()[:24] in revoked:
            return err("TOKEN_REVOKED", "Session logged out. Please sign in again.", 401)
        claims = verify_token(headers)
        if not claims:
            return err("UNAUTHORIZED", "Valid Bearer token required. Call POST /api/v1/auth/otp/verify first.", 401)
        uid = claims["sub"]
        role = claims["role"]

        if method == "POST" and path == "/api/v1/auth/logout":
            if bearer_token:
                thash = hashlib.sha256(bearer_token.encode("utf-8")).hexdigest()[:24]
                with store["lock"]:
                    store.setdefault("revokedTokens", set()).add(thash)
            return ok({"loggedOut": True}, reload_info)

        if method == "POST" and path == "/api/v1/auth/refresh":
            new_tok = sign_token(uid, role, claims.get("phone", ""))
            return ok({"accessToken": new_tok, "tokenType": "Bearer"}, reload_info)

        if method == "GET" and path == "/api/v1/me":
            u = conn.execute("SELECT * FROM users WHERE id=?", (uid,)).fetchone()
            return ok({"user": dict(u) if u else None, "featureFlags": get_flags(conn)}, reload_info)

        if method == "PATCH" and path == "/api/v1/me":
            u = conn.execute("SELECT * FROM users WHERE id=?", (uid,)).fetchone()
            if not u:
                return err("NOT_FOUND", "User not found", 404)
            full_name = body.get("fullName", u["full_name"])
            locale = body.get("preferredLocale", u["preferred_locale"])
            if locale not in ("en", "mni-Mtei", "mni-Beng"):
                return err("INVALID_LOCALE", "Unsupported locale", 400)
            is_adult = 1 if body.get("isAdultDeclared", bool(u["is_adult_declared"])) else 0
            conn.execute(
                "UPDATE users SET full_name=?, preferred_locale=?, is_adult_declared=? WHERE id=?",
                (full_name, locale, is_adult, uid),
            )
            updated = dict(conn.execute("SELECT * FROM users WHERE id=?", (uid,)).fetchone())
            return ok({"user": updated}, reload_info)

        if method == "POST" and path == "/api/v1/me/data-requests":
            rtype = (body.get("requestType") or "").upper()
            if rtype not in ("ACCESS", "CORRECT", "DELETE", "GRIEVANCE"):
                return err("INVALID_REQUEST_TYPE", "requestType must be ACCESS, CORRECT, DELETE, or GRIEVANCE", 400)
            did = db.new_id()
            now = db.utc_now_iso()
            conn.execute(
                "INSERT INTO data_requests (id, user_id, request_type, details, status, created_at, updated_at) VALUES (?, ?, ?, ?, 'SUBMITTED', ?, ?)",
                (did, uid, rtype, str(body.get("details", ""))[:1000], now, now),
            )
            log_audit(conn, uid, role, f"DPDP_{rtype}", "DATA_REQUEST", did)
            return ok({"requestId": did, "requestType": rtype, "status": "SUBMITTED"}, reload_info, 201)

        if method == "GET" and path == "/api/v1/me/data-requests":
            rows = [dict(r) for r in conn.execute("SELECT * FROM data_requests WHERE user_id=? ORDER BY created_at DESC LIMIT 25", (uid,)).fetchall()]
            return ok({"requests": rows}, reload_info)

        if method == "POST" and path == "/api/v1/me/consents":
            cid = db.new_id()
            conn.execute(
                """INSERT INTO consent_records (id, user_id, purpose_code, notice_version, locale, granted, recorded_at)
                   VALUES (?, ?, ?, ?, ?, ?, ?)""",
                (cid, uid, body.get("purposeCode", "CORE_SERVICE"), body.get("noticeVersion", "v1.0"), body.get("locale", "en"), 1 if body.get("granted", True) else 0, db.utc_now_iso()),
            )
            return ok({"consentId": cid, "recorded": True}, reload_info, 201)

        # ---- Quotes ----
        if method == "POST" and path == "/api/v1/rides/quotes":
            flags = get_flags(conn)
            if not flags.get("ride_enabled", True):
                return err("FEATURE_DISABLED", "Ride-hailing is currently disabled by admin feature flag.", 403)
            zone = conn.execute("SELECT * FROM service_zones WHERE code='IMPHAL_CORE'").fetchone()
            if zone["status"] == "PAUSED":
                return err("ZONE_PAUSED", zone["pause_message_en"] or "Service paused in Imphal zone.", 503, {"helpline": config.HELPLINE_PHONE, "messageMni": zone["pause_message_mni"]})

            def resolve_point(prefix: str):
                lid = body.get(f"{prefix}LandmarkId")
                if lid:
                    lm = conn.execute("SELECT * FROM landmarks WHERE id=?", (lid,)).fetchone()
                    if lm:
                        return lm["primary_name"], float(lm["lat"]), float(lm["lng"])
                return (
                    body.get(f"{prefix}Label", f"{prefix.title()} Pin"),
                    float(body.get(f"{prefix}Lat", 24.8074)),
                    float(body.get(f"{prefix}Lng", 93.9410)),
                )

            p_label, p_lat, p_lng = resolve_point("pickup")
            d_label, d_lat, d_lng = resolve_point("drop")
            dist_m = haversine_m(p_lat, p_lng, d_lat, d_lng)
            raw_mult = float(body.get("multiplier", 1.0))
            flags = get_flags(conn)

            quotes = []
            expires = (datetime.now(timezone.utc) + timedelta(seconds=config.QUOTE_TTL_SECONDS)).strftime("%Y-%m-%dT%H:%M:%SZ")
            for vcat, rinfo in config.VEHICLE_RATES.items():
                if vcat == "BIKE" and not flags.get("bike_taxi_enabled"):
                    continue
                total, breakdown, applied_mult = calculate_fare(vcat, dist_m, raw_mult)
                qid = db.new_id()
                conn.execute(
                    """INSERT INTO fare_quotes
                       (id, user_id, zone_code, vehicle_category, pickup_label, drop_label, pickup_lat, pickup_lng, drop_lat, drop_lng, distance_m, multiplier, total_paise, breakdown_json, expires_at)
                       VALUES (?, ?, 'IMPHAL_CORE', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                    (qid, uid, vcat, p_label, d_label, p_lat, p_lng, d_lat, d_lng, dist_m, applied_mult, total, json.dumps(breakdown), expires),
                )
                quotes.append({
                    "quoteId": qid,
                    "vehicleCategory": vcat,
                    "label": rinfo["label"],
                    "labelMni": rinfo["label_mni"],
                    "distanceM": dist_m,
                    "etaMin": max(3, int(dist_m / 450)),
                    "totalPaise": total,
                    "breakdown": breakdown,
                    "expiresAt": expires,
                })
            return ok({"pickupLabel": p_label, "dropLabel": d_label, "distanceM": dist_m, "quotes": quotes}, reload_info)

        # ---- Book Ride (Idempotent!) ----
        if method == "POST" and path == "/api/v1/rides":
            ikey, req_hash, cached = check_idempotency(conn, headers, uid, path, raw_body)
            if cached:
                return cached

            zone = conn.execute("SELECT * FROM service_zones WHERE code='IMPHAL_CORE'").fetchone()
            flags = get_flags(conn)
            if not flags.get("ride_enabled", True):
                return err("FEATURE_DISABLED", "Ride-hailing is currently disabled by admin feature flag.", 403)
            if zone["status"] == "PAUSED":
                return err("ZONE_PAUSED", zone["pause_message_en"] or "Service paused in Imphal zone.", 503, {"helpline": config.HELPLINE_PHONE})

            quote_id = body.get("quoteId")
            q = conn.execute("SELECT * FROM fare_quotes WHERE id=? AND user_id=?", (quote_id, uid)).fetchone()
            if not q:
                return err("QUOTE_NOT_FOUND", "Valid quoteId required", 404)
            if q["consumed_at"]:
                return err("QUOTE_ALREADY_USED", "Quote already converted to booking", 409)
            if q["expires_at"] < db.utc_now_iso():
                return err("QUOTE_EXPIRED", "Quote has expired. Please request a fresh quote.", 410)

            payment_mode = (body.get("paymentMode") or "CASH").upper()
            flags = get_flags(conn)
            if payment_mode == "UPI_ONLINE" and not flags.get("upi_online_enabled"):
                return err("UPI_DISABLED", "UPI online gateway is pending PA KYB approval; use CASH for Phase 1 test.", 400)

            now = db.utc_now_iso()
            ride_id = db.new_id()
            code = f"MR-{datetime.now(timezone.utc).strftime('%y%m%d')}-{secrets.randbelow(9000)+1000}"
            otp = f"{secrets.randbelow(9000)+1000}"
            bd = json.loads(q["breakdown_json"])
            offer_exp = (datetime.now(timezone.utc) + timedelta(seconds=config.OFFER_TTL_SECONDS)).strftime("%Y-%m-%dT%H:%M:%SZ")

            conn.execute("BEGIN IMMEDIATE")
            try:
                conn.execute("UPDATE fare_quotes SET consumed_at=? WHERE id=?", (now, q["id"]))
                conn.execute(
                    """INSERT INTO ride_bookings
                       (id, booking_code, customer_id, zone_code, quote_id, source, status, vehicle_category,
                        pickup_label, drop_label, pickup_note, pickup_lat, pickup_lng, drop_lat, drop_lng,
                        distance_m, ride_otp, payment_mode, estimated_fare_paise, final_fare_paise, fare_breakdown_json, created_at, updated_at)
                       VALUES (?, ?, ?, 'IMPHAL_CORE', ?, 'APP', 'OFFERING', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                    (ride_id, code, uid, q["id"], q["vehicle_category"], q["pickup_label"], q["drop_label"], body.get("pickupNote", ""),
                     q["pickup_lat"], q["pickup_lng"], q["drop_lat"], q["drop_lng"], q["distance_m"], otp, payment_mode,
                     q["total_paise"], q["total_paise"], q["breakdown_json"], now, now),
                )
                log_status(conn, "RIDE", ride_id, None, "OFFERING", uid)

                # Fan out offers to eligible online idle drivers of matching vehicle class (below cash cap)
                candidates = conn.execute(
                    """SELECT * FROM providers
                       WHERE is_online=1 AND current_status='IDLE' AND vehicle_category=?
                       AND cash_owed_paise < ?""",
                    (q["vehicle_category"], config.MAX_CASH_OWED_PAISE),
                ).fetchall()
                if not candidates:
                    # Also allow any idle driver in local test mode so tests stay smooth? Only return NO_PROVIDER if truly none match.
                    conn.execute("UPDATE ride_bookings SET status='NO_PROVIDER_AVAILABLE', updated_at=? WHERE id=?", (now, ride_id))
                    log_status(conn, "RIDE", ride_id, "OFFERING", "NO_PROVIDER_AVAILABLE", "SYSTEM")
                    offered_count = 0
                else:
                    offered_count = 0
                    for cand in candidates:
                        conn.execute(
                            """INSERT INTO dispatch_offers (id, booking_id, provider_id, status, offered_earnings_paise, expires_at, created_at)
                               VALUES (?, ?, ?, 'SENT', ?, ?, ?)""",
                            (db.new_id(), ride_id, cand["id"], bd["driverNetPaise"], offer_exp, now),
                        )
                        offered_count += 1
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise

            ride = row_to_ride(conn.execute("SELECT * FROM ride_bookings WHERE id=?", (ride_id,)).fetchone(), conn)
            ride["offersSent"] = offered_count
            status_code, resp = ok(ride, reload_info, 201)
            save_idempotency(conn, ikey, uid, path, req_hash, status_code, resp)
            return status_code, resp

        # ---- Customer Ride Queries ----
        if method == "GET" and path == "/api/v1/rides/active":
            r = conn.execute(
                """SELECT * FROM ride_bookings
                   WHERE customer_id=? AND status NOT IN ('TRIP_COMPLETED','CANCELLED_BY_CUSTOMER','NO_PROVIDER_AVAILABLE')
                   ORDER BY created_at DESC LIMIT 1""",
                (uid,),
            ).fetchone()
            return ok({"activeRide": row_to_ride(r, conn) if r else None}, reload_info)

        if method == "GET" and path == "/api/v1/rides":
            rows = conn.execute("SELECT * FROM ride_bookings WHERE customer_id=? ORDER BY created_at DESC LIMIT 25", (uid,)).fetchall()
            return ok({"rides": [row_to_ride(r, conn) for r in rows]}, reload_info)

        def _is_ops_role() -> bool:
            return role in ("SUPER_ADMIN", "OPS_AGENT", "SAFETY_OFFICER")

        def _caller_provider_row():
            return conn.execute("SELECT * FROM providers WHERE user_id=?", (uid,)).fetchone()

        def _sweep_expired_offers(now_iso: str) -> None:
            expired_rows = conn.execute(
                "SELECT DISTINCT booking_id FROM dispatch_offers WHERE status='SENT' AND expires_at < ?",
                (now_iso,),
            ).fetchall()
            if expired_rows:
                conn.execute("UPDATE dispatch_offers SET status='TIMED_OUT', responded_at=? WHERE status='SENT' AND expires_at < ?", (now_iso, now_iso))
                for er in expired_rows:
                    bid = er["booking_id"]
                    live_left = conn.execute("SELECT COUNT(*) FROM dispatch_offers WHERE booking_id=? AND status='SENT'", (bid,)).fetchone()[0]
                    if live_left == 0:
                        rrow = conn.execute("SELECT status FROM ride_bookings WHERE id=?", (bid,)).fetchone()
                        if rrow and rrow["status"] == "OFFERING":
                            conn.execute("UPDATE ride_bookings SET status='NO_PROVIDER_AVAILABLE', updated_at=? WHERE id=?", (now_iso, bid))
                            log_status(conn, "RIDE", bid, "OFFERING", "NO_PROVIDER_AVAILABLE", "SYSTEM", "OFFERS_TIMED_OUT")

        m = re.fullmatch(r"/api/v1/rides/([^/]+)", path)
        if method == "GET" and m:
            r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (m.group(1),)).fetchone()
            if not r:
                return err("NOT_FOUND", "Ride not found", 404)
            caller_prov = _caller_provider_row()
            is_assigned_prov = bool(caller_prov and r["provider_id"] == caller_prov["id"])
            if r["customer_id"] != uid and not is_assigned_prov and not _is_ops_role():
                return err("FORBIDDEN", "Not authorized to view this ride", 403)
            return ok(row_to_ride(r, conn), reload_info)

        m = re.fullmatch(r"/api/v1/rides/([^/]+)/cancel", path)
        if method == "POST" and m:
            rid = m.group(1)
            r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Ride not found", 404)
            if r["customer_id"] != uid and not _is_ops_role():
                return err("FORBIDDEN", "Only the rider or ops may cancel this ride", 403)
            now = db.utc_now_iso()
            conn.execute("BEGIN IMMEDIATE")
            try:
                conn.execute("UPDATE ride_bookings SET status='CANCELLED_BY_CUSTOMER', cancel_reason_code=?, updated_at=? WHERE id=?",
                             (body.get("reasonCode", "USER_CHANGED_MIND"), now, rid))
                conn.execute("UPDATE dispatch_offers SET status='SUPERSEDED', responded_at=? WHERE booking_id=? AND status='SENT'", (now, rid))
                if r["provider_id"]:
                    conn.execute("UPDATE providers SET current_status='IDLE' WHERE id=?", (r["provider_id"],))
                log_status(conn, "RIDE", rid, r["status"], "CANCELLED_BY_CUSTOMER", uid, body.get("reasonCode", ""))
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
            return ok(row_to_ride(conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/rides/([^/]+)/rate", path)
        if method == "POST" and m:
            rid = m.group(1)
            stars = int(body.get("stars") or 0)
            if stars < 1 or stars > 5:
                return err("INVALID_RATING", "stars must be an integer between 1 and 5", 400)
            tags = body.get("tags") if isinstance(body.get("tags"), list) else []
            r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Ride not found", 404)
            if r["customer_id"] != uid:
                return err("FORBIDDEN", "Only the rider can rate this trip", 403)
            if r["status"] != "TRIP_COMPLETED":
                return err("INVALID_STATE", "Only completed trips can be rated", 409)
            conn.execute(
                "UPDATE ride_bookings SET customer_rating=?, rating_tags_json=?, updated_at=? WHERE id=?",
                (stars, json.dumps(tags[:10]), db.utc_now_iso(), rid),
            )
            if r["provider_id"]:
                avg_row = conn.execute(
                    "SELECT AVG(customer_rating) FROM ride_bookings WHERE provider_id=? AND customer_rating IS NOT NULL",
                    (r["provider_id"],),
                ).fetchone()
                if avg_row and avg_row[0] is not None:
                    conn.execute("UPDATE providers SET rating_avg=? WHERE id=?", (round(float(avg_row[0]), 2), r["provider_id"]))
            return ok({"rideId": rid, "stars": stars, "tags": tags[:10]}, reload_info)

        # ---- Nearby Available Vehicles (Customer Map, Zero PII) ----
        if method == "GET" and path == "/api/v1/providers/nearby":
            raw_lat = qs.get("lat", [None])[0]
            raw_lng = qs.get("lng", [None])[0]
            raw_radius = qs.get("radiusM", ["8000"])[0]
            try:
                center_lat = float(raw_lat) if raw_lat is not None else 24.8074
                center_lng = float(raw_lng) if raw_lng is not None else 93.9410
                radius_m = max(500, min(25000, int(raw_radius)))
            except (TypeError, ValueError):
                return err("INVALID_PARAMS", "lat, lng, and radiusM must be numeric", 400)

            flags = get_flags(conn)
            rows = conn.execute(
                """SELECT id, vehicle_category, lat, lng, last_location_at
                   FROM providers
                   WHERE verification_status='APPROVED' AND is_online=1 AND current_status='IDLE'
                   AND cash_owed_paise < ?""",
                (config.MAX_CASH_OWED_PAISE,),
            ).fetchall()
            vehicles = []
            for p in rows:
                if p["vehicle_category"] == "BIKE" and not flags.get("bike_taxi_enabled"):
                    continue
                d_m = straight_distance_m(center_lat, center_lng, float(p["lat"]), float(p["lng"]))
                if d_m <= radius_m:
                    # Opaque hashed ID so no internal provider/PII identifiers leak to riders
                    opaque_id = hashlib.sha256(p["id"].encode("utf-8")).hexdigest()[:10]
                    vehicles.append({
                        "id": opaque_id,
                        "vehicleCategory": p["vehicle_category"],
                        "lat": float(p["lat"]),
                        "lng": float(p["lng"]),
                        "distanceM": d_m,
                        "etaMin": max(1, int(round(d_m / 350.0))),
                        "lastLocationAt": p["last_location_at"],
                    })
            vehicles.sort(key=lambda v: v["distanceM"])
            return ok({"vehicles": vehicles, "count": len(vehicles), "radiusM": radius_m}, reload_info)

        # ---- Provider Endpoints ----
        if method == "GET" and path == "/api/v1/providers/me/status":
            prov = conn.execute("SELECT * FROM providers WHERE user_id=?", (uid,)).fetchone()
            if not prov:
                return err("PROVIDER_NOT_FOUND", "No provider profile linked to this account", 404)
            active_r = conn.execute(
                """SELECT * FROM ride_bookings
                   WHERE provider_id=? AND status NOT IN ('TRIP_COMPLETED','CANCELLED_BY_CUSTOMER','NO_PROVIDER_AVAILABLE')
                   ORDER BY created_at DESC LIMIT 1""",
                (prov["id"],),
            ).fetchone()
            zone = conn.execute("SELECT status, pause_message_en, pause_message_mni FROM service_zones WHERE code='IMPHAL_CORE'").fetchone()
            return ok({
                "provider": dict(prov),
                "activeRide": row_to_ride(active_r, conn) if active_r else None,
                "zone": dict(zone) if zone else {"status": "ACTIVE"},
            }, reload_info)

        if method == "POST" and path in ("/api/v1/providers/duty", "/api/v1/providers/me/availability"):
            prov = conn.execute("SELECT * FROM providers WHERE user_id=?", (uid,)).fetchone()
            if not prov:
                return err("PROVIDER_NOT_FOUND", "No provider profile linked to this account", 404)
            want_online = bool(body.get("isOnline", True))
            if want_online:
                if prov["verification_status"] != "APPROVED":
                    return err("PROVIDER_NOT_APPROVED", "Provider KYC/verification must be APPROVED before going online.", 403)
                if prov["cash_owed_paise"] >= config.MAX_CASH_OWED_PAISE:
                    return err("PAUSED_CASH_LIMIT", "Cash owed limit reached. Settle commission before going online.", 403, {"cashOwedPaise": prov["cash_owed_paise"], "limitPaise": config.MAX_CASH_OWED_PAISE})
            is_online = 1 if want_online else 0
            lat = body.get("lat")
            lng = body.get("lng")
            if lat is not None and lng is not None:
                conn.execute(
                    "UPDATE providers SET is_online=?, lat=?, lng=?, last_location_at=? WHERE id=?",
                    (is_online, float(lat), float(lng), db.utc_now_iso(), prov["id"]),
                )
            else:
                conn.execute("UPDATE providers SET is_online=? WHERE id=?", (is_online, prov["id"]))
            log_audit(conn, uid, role, "PROVIDER_DUTY", "PROVIDER", prov["id"], {"isOnline": want_online})
            updated = dict(conn.execute("SELECT * FROM providers WHERE id=?", (prov["id"],)).fetchone())
            return ok({"provider": updated}, reload_info)

        if method == "POST" and path == "/api/v1/providers/location":
            prov = conn.execute("SELECT * FROM providers WHERE user_id=?", (uid,)).fetchone()
            if not prov:
                return err("PROVIDER_NOT_FOUND", "No provider profile linked to this account", 404)
            if body.get("lat") is None or body.get("lng") is None:
                return err("INVALID_COORDS", "lat and lng are required", 400)
            now = db.utc_now_iso()
            conn.execute(
                "UPDATE providers SET lat=?, lng=?, last_location_at=? WHERE id=?",
                (float(body["lat"]), float(body["lng"]), now, prov["id"]),
            )
            return ok({"providerId": prov["id"], "lat": float(body["lat"]), "lng": float(body["lng"]), "recordedAt": now}, reload_info)

        if method == "POST" and path == "/api/v1/providers/location/batch":
            prov = conn.execute("SELECT * FROM providers WHERE user_id=?", (uid,)).fetchone()
            if not prov:
                return err("PROVIDER_NOT_FOUND", "No provider profile linked to this account", 404)
            points = body.get("points") if isinstance(body.get("points"), list) else []
            if len(points) > 60:
                return err("BATCH_TOO_LARGE", "Maximum 60 GPS points per batch", 400)
            valid = [p for p in points if isinstance(p, dict) and p.get("lat") is not None and p.get("lng") is not None]
            if valid:
                last = valid[-1]
                conn.execute(
                    "UPDATE providers SET lat=?, lng=?, last_location_at=? WHERE id=?",
                    (float(last["lat"]), float(last["lng"]), str(last.get("recordedAt") or db.utc_now_iso()), prov["id"]),
                )
            return ok({"accepted": len(valid)}, reload_info)

        if method == "GET" and path == "/api/v1/providers/earnings/summary":
            prov = conn.execute("SELECT * FROM providers WHERE user_id=?", (uid,)).fetchone()
            if not prov:
                return err("PROVIDER_NOT_FOUND", "No provider profile linked to this account", 404)
            today_prefix = db.utc_now_iso()[:10]
            rows = conn.execute(
                "SELECT final_fare_paise, fare_breakdown_json, updated_at FROM ride_bookings WHERE provider_id=? AND status='TRIP_COMPLETED'",
                (prov["id"],),
            ).fetchall()
            total_net = 0
            today_net = 0
            today_trips = 0
            for r in rows:
                bd = json.loads(r["fare_breakdown_json"])
                net = int(bd.get("driverNetPaise", 0))
                total_net += net
                if (r["updated_at"] or "").startswith(today_prefix):
                    today_net += net
                    today_trips += 1
            return ok({
                "providerId": prov["id"],
                "completedTripsTotal": len(rows),
                "completedTripsToday": today_trips,
                "netEarningsTotalPaise": total_net,
                "netEarningsTodayPaise": today_net,
                "cashOwedPaise": prov["cash_owed_paise"],
                "cashLimitPaise": config.MAX_CASH_OWED_PAISE,
                "cashLimitPaused": prov["cash_owed_paise"] >= config.MAX_CASH_OWED_PAISE,
                "ratingAvg": prov["rating_avg"],
            }, reload_info)

        m = re.fullmatch(r"/api/v1/providers/rides/([^/]+)/confirm-cash", path)
        if method == "POST" and m:
            rid = m.group(1)
            r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone()
            caller_prov = _caller_provider_row()
            if not r:
                return err("NOT_FOUND", "Ride not found", 404)
            if not _is_ops_role() and (not caller_prov or r["provider_id"] != caller_prov["id"]):
                return err("FORBIDDEN", "Only the assigned provider may confirm cash collection", 403)
            if r["status"] != "TRIP_COMPLETED":
                return err("INVALID_STATE", "Complete the trip before confirming cash collection", 409)
            collected = int(body.get("collectedPaise", r["final_fare_paise"]))
            if collected < 0:
                return err("INVALID_AMOUNT", "collectedPaise must be >= 0", 400)
            now = db.utc_now_iso()
            conn.execute(
                "UPDATE ride_bookings SET cash_collected_paise=?, payment_status='CASH_COLLECTED', updated_at=? WHERE id=?",
                (collected, now, rid),
            )
            log_audit(conn, uid, role, "CONFIRM_CASH", "RIDE", rid, {"collectedPaise": collected, "expectedPaise": r["final_fare_paise"]})
            return ok({"rideId": rid, "collectedPaise": collected, "expectedPaise": r["final_fare_paise"], "paymentStatus": "CASH_COLLECTED"}, reload_info)

        m = re.fullmatch(r"/api/v1/providers/offers/([^/]+)/decline", path)
        if method == "POST" and m:
            offer_id = m.group(1)
            now = db.utc_now_iso()
            caller_prov = _caller_provider_row()
            offer = conn.execute("SELECT * FROM dispatch_offers WHERE id=?", (offer_id,)).fetchone()
            if not offer:
                return err("OFFER_NOT_FOUND", "Offer not found", 404)
            if not _is_ops_role() and (not caller_prov or offer["provider_id"] != caller_prov["id"]):
                return err("FORBIDDEN", "Only the offered provider may decline this offer", 403)
            if offer["status"] == "SENT":
                conn.execute("UPDATE dispatch_offers SET status='DECLINED', responded_at=? WHERE id=?", (now, offer_id))
            return ok({"offerId": offer_id, "status": "DECLINED"}, reload_info)

        if method == "GET" and path in ("/api/v1/providers/offers", "/api/v1/providers/offers/active"):
            now_iso = db.utc_now_iso()
            _sweep_expired_offers(now_iso)
            caller_prov = _caller_provider_row()
            if not _is_ops_role():
                if not caller_prov:
                    return err("FORBIDDEN", "Provider or ops role required", 403)
                pid_filter = caller_prov["id"]
            else:
                pid_filter = qs.get("providerId", [None])[0]
            if pid_filter:
                rows = conn.execute(
                    """SELECT o.*, b.booking_code, b.pickup_label, b.drop_label, b.pickup_lat, b.pickup_lng, b.drop_lat, b.drop_lng, b.vehicle_category, b.payment_mode, b.distance_m
                       FROM dispatch_offers o JOIN ride_bookings b ON b.id=o.booking_id
                       WHERE o.provider_id=? AND o.status='SENT' ORDER BY o.created_at DESC""",
                    (pid_filter,),
                ).fetchall()
            else:
                rows = conn.execute(
                    """SELECT o.*, b.booking_code, b.pickup_label, b.drop_label, b.pickup_lat, b.pickup_lng, b.drop_lat, b.drop_lng, b.vehicle_category, b.payment_mode, b.distance_m, p.full_name as provider_name, p.plate_number
                       FROM dispatch_offers o
                       JOIN ride_bookings b ON b.id=o.booking_id
                       JOIN providers p ON p.id=o.provider_id
                       WHERE o.status='SENT' ORDER BY o.created_at DESC""",
                ).fetchall()
            return ok({"offers": [dict(r) for r in rows]}, reload_info)

        m = re.fullmatch(r"/api/v1/providers/offers/([^/]+)/accept", path)
        if method == "POST" and m:
            offer_id = m.group(1)
            now = db.utc_now_iso()
            caller_prov = _caller_provider_row()
            conn.execute("BEGIN IMMEDIATE")
            try:
                offer = conn.execute("SELECT * FROM dispatch_offers WHERE id=?", (offer_id,)).fetchone()
                if not offer:
                    conn.execute("ROLLBACK")
                    return err("OFFER_NOT_FOUND", "Offer not found", 404)
                if not _is_ops_role() and (not caller_prov or offer["provider_id"] != caller_prov["id"]):
                    conn.execute("ROLLBACK")
                    return err("FORBIDDEN", "Only the offered provider may accept this offer", 403)
                if offer["status"] != "SENT":
                    conn.execute("ROLLBACK")
                    return err("OFFER_SUPERSEDED", f"Offer already {offer['status']}", 409)
                ride = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (offer["booking_id"],)).fetchone()
                if ride["status"] != "OFFERING":
                    conn.execute("UPDATE dispatch_offers SET status='SUPERSEDED', responded_at=? WHERE id=?", (now, offer_id))
                    conn.execute("COMMIT")
                    return err("OFFER_SUPERSEDED", "Ride already assigned to another driver", 409)

                # Atomic winner!
                conn.execute("UPDATE dispatch_offers SET status='ACCEPTED', responded_at=? WHERE id=?", (now, offer_id))
                conn.execute("UPDATE dispatch_offers SET status='SUPERSEDED', responded_at=? WHERE booking_id=? AND id<>? AND status='SENT'", (now, ride["id"], offer_id))
                conn.execute("UPDATE ride_bookings SET status='ASSIGNED', provider_id=?, updated_at=? WHERE id=?", (offer["provider_id"], now, ride["id"]))
                conn.execute("UPDATE providers SET current_status='BUSY' WHERE id=?", (offer["provider_id"],))
                log_status(conn, "RIDE", ride["id"], "OFFERING", "ASSIGNED", offer["provider_id"])
                conn.execute("COMMIT")
            except sqlite3.IntegrityError:
                conn.execute("ROLLBACK")
                return err("OFFER_SUPERSEDED", "Concurrent accept conflict — another driver won atomically", 409)
            except Exception:
                conn.execute("ROLLBACK")
                raise
            return ok(row_to_ride(conn.execute("SELECT * FROM ride_bookings WHERE id=?", (offer["booking_id"],)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/providers/rides/([^/]+)/arrived", path)
        if method == "POST" and m:
            rid = m.group(1)
            r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone()
            caller_prov = _caller_provider_row()
            if not r or r["status"] != "ASSIGNED":
                return err("INVALID_STATE", "Ride must be ASSIGNED", 409)
            if not _is_ops_role() and (not caller_prov or r["provider_id"] != caller_prov["id"]):
                return err("FORBIDDEN", "Only the assigned provider may update this ride", 403)
            conn.execute("UPDATE ride_bookings SET status='DRIVER_ARRIVED', updated_at=? WHERE id=?", (db.utc_now_iso(), rid))
            log_status(conn, "RIDE", rid, "ASSIGNED", "DRIVER_ARRIVED", r["provider_id"])
            return ok(row_to_ride(conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/providers/rides/([^/]+)/start", path)
        if method == "POST" and m:
            rid = m.group(1)
            r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone()
            caller_prov = _caller_provider_row()
            if not r or r["status"] not in ("DRIVER_ARRIVED", "ASSIGNED"):
                return err("INVALID_STATE", "Ride not ready to start", 409)
            if not _is_ops_role() and (not caller_prov or r["provider_id"] != caller_prov["id"]):
                return err("FORBIDDEN", "Only the assigned provider may start this ride", 403)
            if (body.get("otp") or "").strip() != r["ride_otp"]:
                return err("INVALID_OTP", "Ride start OTP does not match", 400)
            conn.execute("UPDATE ride_bookings SET status='TRIP_STARTED', updated_at=? WHERE id=?", (db.utc_now_iso(), rid))
            log_status(conn, "RIDE", rid, r["status"], "TRIP_STARTED", r["provider_id"])
            return ok(row_to_ride(conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/providers/rides/([^/]+)/complete", path)
        if method == "POST" and m:
            rid = m.group(1)
            now = db.utc_now_iso()
            caller_prov = _caller_provider_row()
            conn.execute("BEGIN IMMEDIATE")
            try:
                r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone()
                if not r or r["status"] != "TRIP_STARTED":
                    conn.execute("ROLLBACK")
                    return err("INVALID_STATE", "Ride must be TRIP_STARTED to complete", 409)
                if not _is_ops_role() and (not caller_prov or r["provider_id"] != caller_prov["id"]):
                    conn.execute("ROLLBACK")
                    return err("FORBIDDEN", "Only the assigned provider may complete this ride", 403)
                pay_status = "CASH_COLLECTED" if r["payment_mode"] == "CASH" else "PAID"
                conn.execute("UPDATE ride_bookings SET status='TRIP_COMPLETED', payment_status=?, updated_at=? WHERE id=?", (pay_status, now, rid))
                conn.execute("UPDATE providers SET current_status='IDLE' WHERE id=?", (r["provider_id"],))
                journal_id = post_ride_ledger(conn, r, uid)
                log_status(conn, "RIDE", rid, "TRIP_STARTED", "TRIP_COMPLETED", r["provider_id"])
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
            out = row_to_ride(conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone(), conn)
            out["journalId"] = journal_id
            return ok(out, reload_info)

        # ---- Provider KYC / Onboarding Documents & Payments ----
        if method == "POST" and path == "/api/v1/providers/onboarding/register":
            existing = _caller_provider_row()
            if existing:
                return ok({"provider": dict(existing), "alreadyRegistered": True}, reload_info)
            full_name = str(body.get("fullName") or "").strip()
            vcat = str(body.get("vehicleCategory") or "").upper().strip()
            plate = str(body.get("plateNumber") or "").upper().strip()
            model = str(body.get("vehicleModel") or "").strip()
            if not full_name or vcat not in config.VEHICLE_RATES or not plate or not model:
                return err("INVALID_REGISTRATION", "fullName, valid vehicleCategory, plateNumber, and vehicleModel are required", 400)
            u = conn.execute("SELECT phone_e164 FROM users WHERE id=?", (uid,)).fetchone()
            phone = u["phone_e164"] if u else ""
            pid = db.new_id()
            pcode = f"IMP-DRV-{secrets.randbelow(9000)+1000}"
            lat = float(body["lat"]) if body.get("lat") is not None else 0.0
            lng = float(body["lng"]) if body.get("lng") is not None else 0.0
            try:
                conn.execute(
                    """INSERT INTO providers
                       (id, user_id, provider_code, full_name, phone_e164, vehicle_category, plate_number, vehicle_model, verification_status, is_online, current_status, lat, lng, zone_code)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'PENDING', 0, 'IDLE', ?, ?, 'IMPHAL_CORE')""",
                    (pid, uid, pcode, full_name, phone, vcat, plate, model, lat, lng),
                )
            except sqlite3.IntegrityError:
                return err("DUPLICATE_PLATE", "A provider with this plate number already exists", 409)
            conn.execute("UPDATE users SET role='PROVIDER', full_name=? WHERE id=? AND role='CUSTOMER'", (full_name, uid))
            conn.execute(
                "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, 'PROVIDER', 'LIABILITY', ?)",
                (f"PROVIDER_PAYABLE:{pid}", f"Earnings Payable — {full_name}"),
            )
            conn.execute(
                "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, 'PROVIDER', 'ASSET', ?)",
                (f"PROVIDER_CASH_IN_HAND:{pid}", f"Cash Collected by — {full_name}"),
            )
            log_audit(conn, uid, role, "PROVIDER_REGISTER", "PROVIDER", pid, {"vehicleCategory": vcat, "plate": plate})
            created = dict(conn.execute("SELECT * FROM providers WHERE id=?", (pid,)).fetchone())
            return ok({"provider": created}, reload_info, 201)

        if method == "POST" and path == "/api/v1/providers/onboarding/documents":
            prov = _caller_provider_row()
            if not prov:
                return err("PROVIDER_NOT_FOUND", "No provider profile linked to this account", 404)
            doc_type = str(body.get("docType") or "").upper().strip()
            storage_key = str(body.get("storageKey") or "").strip()
            if doc_type not in ("DRIVING_LICENCE", "RC", "PERMIT", "INSURANCE", "PUCC", "FITNESS", "POLICE_CLEARANCE"):
                return err("INVALID_DOC_TYPE", "Unsupported docType", 400)
            if not storage_key:
                return err("INVALID_STORAGE_KEY", "storageKey is required", 400)
            did = db.new_id()
            now = db.utc_now_iso()
            conn.execute(
                """INSERT INTO provider_documents (id, provider_id, doc_type, storage_key, expires_at, status, created_at)
                   VALUES (?, ?, ?, ?, ?, 'PENDING', ?)""",
                (did, prov["id"], doc_type, storage_key, body.get("expiresAt"), now),
            )
            log_audit(conn, uid, role, "SUBMIT_DOC", "PROVIDER_DOCUMENT", did, {"docType": doc_type})
            return ok({"documentId": did, "status": "PENDING", "docType": doc_type}, reload_info, 201)

        if method == "GET" and path == "/api/v1/providers/onboarding/documents":
            prov = _caller_provider_row()
            if not prov:
                return err("PROVIDER_NOT_FOUND", "No provider profile linked to this account", 404)
            docs = [dict(d) for d in conn.execute("SELECT * FROM provider_documents WHERE provider_id=? ORDER BY created_at DESC", (prov["id"],)).fetchall()]
            return ok({"documents": docs}, reload_info)

        if method == "POST" and path == "/api/v1/payments/orders":
            ikey, req_hash, cached = check_idempotency(conn, headers, uid, path, raw_body)
            if cached:
                return cached
            purpose = str(body.get("purpose") or "CASH_SETTLEMENT").upper()
            if purpose not in ("RIDE_FARE", "CASH_SETTLEMENT"):
                return err("INVALID_PURPOSE", "purpose must be RIDE_FARE or CASH_SETTLEMENT", 400)
            amount = int(body.get("amountPaise") or 0)
            if amount <= 0:
                return err("INVALID_AMOUNT", "amountPaise must be > 0", 400)
            oid = db.new_id()
            now = db.utc_now_iso()
            ref_id = body.get("referenceId")
            if purpose == "CASH_SETTLEMENT" and not ref_id:
                cp = _caller_provider_row()
                ref_id = cp["id"] if cp else None
            conn.execute(
                """INSERT INTO payment_orders (id, user_id, purpose, reference_id, gateway, amount_paise, status, external_order_id, created_at, updated_at)
                   VALUES (?, ?, ?, ?, ?, ?, 'CREATED', ?, ?, ?)""",
                (oid, uid, purpose, ref_id, config.PAYMENT_GATEWAY, amount, f"ord_{oid[:8]}", now, now),
            )
            status_code, resp = ok({
                "orderId": oid,
                "externalOrderId": f"ord_{oid[:8]}",
                "gateway": config.PAYMENT_GATEWAY,
                "amountPaise": amount,
                "purpose": purpose,
                "referenceId": ref_id,
                "status": "CREATED",
            }, reload_info, 201)
            save_idempotency(conn, ikey, uid, path, req_hash, status_code, resp)
            return status_code, resp

        m = re.fullmatch(r"/api/v1/payments/([^/]+)/status", path)
        if method == "GET" and m:
            order = conn.execute("SELECT * FROM payment_orders WHERE id=?", (m.group(1),)).fetchone()
            if not order:
                return err("ORDER_NOT_FOUND", "Payment order not found", 404)
            if order["user_id"] != uid and role not in ("SUPER_ADMIN", "FINANCE_ADMIN"):
                return err("FORBIDDEN", "Not authorized to view this payment order", 403)
            return ok(dict(order), reload_info)

        # ---- Support Tickets & Safety Trip Share ----
        if method == "POST" and path == "/api/v1/support/tickets":
            subject = str(body.get("subject") or "").strip()
            message = str(body.get("message") or "").strip()
            if not subject or not message:
                return err("INVALID_TICKET", "subject and message are required", 400)
            tid = db.new_id()
            now = db.utc_now_iso()
            conn.execute(
                """INSERT INTO support_tickets (id, user_id, booking_id, category, subject, message, status, created_at, updated_at)
                   VALUES (?, ?, ?, ?, ?, ?, 'OPEN', ?, ?)""",
                (tid, uid, body.get("bookingId"), str(body.get("category") or "GENERAL").upper(), subject[:120], message[:2000], now, now),
            )
            return ok({"ticketId": tid, "status": "OPEN", "createdAt": now}, reload_info, 201)

        if method == "GET" and path == "/api/v1/support/tickets":
            rows = [dict(r) for r in conn.execute("SELECT * FROM support_tickets WHERE user_id=? ORDER BY created_at DESC LIMIT 25", (uid,)).fetchall()]
            return ok({"tickets": rows}, reload_info)

        if method == "POST" and path == "/api/v1/safety/share-trip":
            booking_id = body.get("bookingId")
            r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (booking_id,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Ride not found", 404)
            if r["customer_id"] != uid and role not in ("SUPER_ADMIN", "OPS_AGENT", "SAFETY_OFFICER"):
                return err("FORBIDDEN", "Only the rider or ops/safety may share this trip", 403)
            ttl_min = max(10, min(240, int(body.get("ttlMinutes") or 120)))
            now = db.utc_now_iso()
            expires = (datetime.now(timezone.utc) + timedelta(minutes=ttl_min)).strftime("%Y-%m-%dT%H:%M:%SZ")
            tok = secrets.token_urlsafe(18)
            conn.execute(
                "INSERT INTO trip_shares (token, booking_id, created_by, expires_at, created_at) VALUES (?, ?, ?, ?, ?)",
                (tok, booking_id, uid, expires, now),
            )
            return ok({"token": tok, "sharePath": f"/api/v1/public/trip-share/{tok}", "expiresAt": expires}, reload_info, 201)

        # ---- SOS (Gated!) ----
        if method == "POST" and path == "/api/v1/safety/sos":
            flags = get_flags(conn)
            if not flags.get("sos_enabled"):
                return err("SOS_NOT_STAFFED", "SOS button is disabled until control room staffing drill passes. Call 112 directly.", 403, {"emergencyNumber": "112"})
            inc_id = db.new_id()
            conn.execute(
                "INSERT INTO incidents (id, booking_id, reporter_id, type, severity, status, note, created_at) VALUES (?, ?, ?, 'SOS', 'CRITICAL', 'OPEN', ?, ?)",
                (inc_id, body.get("bookingId"), uid, body.get("note", ""), db.utc_now_iso()),
            )
            return ok({"incidentId": inc_id, "emergencyNumber": "112", "status": "OPEN"}, reload_info, 201)

        # ---- Admin & Ops Endpoints ----
        if method == "GET" and path == "/api/v1/admin/server-condition":
            if role not in ("SUPER_ADMIN", "OPS_AGENT", "FINANCE_ADMIN"):
                return err("FORBIDDEN", "Admin role required to read server condition", 403)
            return ok(_build_server_condition(conn, reload_info, store), reload_info)

        if method == "GET" and path == "/api/v1/admin/dashboard":
            if role not in ("SUPER_ADMIN", "OPS_AGENT", "FINANCE_ADMIN", "SAFETY_OFFICER"):
                return err("FORBIDDEN", "Admin role required", 403)
            zone = dict(conn.execute("SELECT * FROM service_zones WHERE code='IMPHAL_CORE'").fetchone())
            providers = [dict(p) for p in conn.execute("SELECT * FROM providers ORDER BY provider_code").fetchall()]
            rides = [row_to_ride(r, conn) for r in conn.execute("SELECT * FROM ride_bookings ORDER BY created_at DESC LIMIT 20").fetchall()]
            flags = get_flags(conn)
            audit = [dict(a) for a in conn.execute("SELECT * FROM audit_logs ORDER BY created_at DESC LIMIT 15").fetchall()]
            return ok({"zone": zone, "providers": providers, "rides": rides, "featureFlags": flags, "recentAudit": audit}, reload_info)

        if method == "POST" and path == "/api/v1/admin/rides/assisted":
            if role not in ("SUPER_ADMIN", "OPS_AGENT"):
                return err("FORBIDDEN", "Only OPS_AGENT or SUPER_ADMIN can create phone-assisted bookings", 403)
            p_lm = conn.execute("SELECT * FROM landmarks WHERE id=?", (body.get("pickupLandmarkId", "lm-kangla"),)).fetchone()
            d_lm = conn.execute("SELECT * FROM landmarks WHERE id=?", (body.get("dropLandmarkId", "lm-airport"),)).fetchone()
            dist_m = haversine_m(p_lm["lat"], p_lm["lng"], d_lm["lat"], d_lm["lng"])
            vcat = body.get("vehicleCategory", "AUTO")
            total, bd, _ = calculate_fare(vcat, dist_m, 1.0)
            now = db.utc_now_iso()
            qid, rid = db.new_id(), db.new_id()
            code = f"PH-{datetime.now(timezone.utc).strftime('%y%m%d')}-{secrets.randbelow(9000)+1000}"
            otp = f"{secrets.randbelow(9000)+1000}"
            offer_exp = (datetime.now(timezone.utc) + timedelta(seconds=config.OFFER_TTL_SECONDS)).strftime("%Y-%m-%dT%H:%M:%SZ")
            manual_pid = body.get("providerId")
            assigned_pid = None
            ride_status = "OFFERING"
            offered_count = 0

            conn.execute("BEGIN IMMEDIATE")
            try:
                conn.execute(
                    """INSERT INTO fare_quotes (id, user_id, zone_code, vehicle_category, pickup_label, drop_label, pickup_lat, pickup_lng, drop_lat, drop_lng, distance_m, multiplier, total_paise, breakdown_json, expires_at, consumed_at)
                       VALUES (?, ?, 'IMPHAL_CORE', ?, ?, ?, ?, ?, ?, ?, ?, 1.0, ?, ?, ?, ?)""",
                    (qid, uid, vcat, p_lm["primary_name"], d_lm["primary_name"], p_lm["lat"], p_lm["lng"], d_lm["lat"], d_lm["lng"], dist_m, total, json.dumps(bd), now, now),
                )
                if manual_pid:
                    mp = conn.execute("SELECT * FROM providers WHERE id=? AND is_online=1 AND current_status='IDLE'", (manual_pid,)).fetchone()
                    if mp:
                        assigned_pid = mp["id"]
                        ride_status = "ASSIGNED"
                        conn.execute("UPDATE providers SET current_status='BUSY' WHERE id=?", (assigned_pid,))
                conn.execute(
                    """INSERT INTO ride_bookings (id, booking_code, customer_id, provider_id, zone_code, quote_id, source, status, vehicle_category, pickup_label, drop_label, pickup_note, pickup_lat, pickup_lng, drop_lat, drop_lng, distance_m, ride_otp, payment_mode, estimated_fare_paise, final_fare_paise, fare_breakdown_json, created_at, updated_at)
                       VALUES (?, ?, ?, ?, 'IMPHAL_CORE', ?, 'PHONE_OPS', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'CASH', ?, ?, ?, ?, ?)""",
                    (rid, code, uid, assigned_pid, qid, ride_status, vcat, p_lm["primary_name"], d_lm["primary_name"], body.get("note", "Phone-assisted"), p_lm["lat"], p_lm["lng"], d_lm["lat"], d_lm["lng"], dist_m, otp, total, total, json.dumps(bd), now, now),
                )
                if not assigned_pid and body.get("autoDispatch", True):
                    cands = conn.execute(
                        "SELECT id FROM providers WHERE is_online=1 AND current_status='IDLE' AND vehicle_category=? AND cash_owed_paise < ?",
                        (vcat, config.MAX_CASH_OWED_PAISE),
                    ).fetchall()
                    for cand in cands:
                        conn.execute(
                            """INSERT INTO dispatch_offers (id, booking_id, provider_id, status, offered_earnings_paise, expires_at, created_at)
                               VALUES (?, ?, ?, 'SENT', ?, ?, ?)""",
                            (db.new_id(), rid, cand["id"], bd["driverNetPaise"], offer_exp, now),
                        )
                        offered_count += 1
                log_status(conn, "RIDE", rid, None, ride_status, uid, "PHONE_OPS")
                log_audit(conn, uid, role, "PHONE_ASSISTED_BOOKING", "RIDE", rid, {"code": code, "offersSent": offered_count, "assignedProviderId": assigned_pid})
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
            out = row_to_ride(conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone(), conn)
            out["offersSent"] = offered_count
            return ok(out, reload_info, 201)

        m = re.fullmatch(r"/api/v1/admin/zones/([^/]+)/status", path)
        if method == "PATCH" and m:
            if role not in ("SUPER_ADMIN", "OPS_AGENT"):
                return err("FORBIDDEN", "Only SUPER_ADMIN or OPS_AGENT may pause/resume a zone", 403)
            zcode = m.group(1)
            new_status = (body.get("status") or "ACTIVE").upper()
            if new_status not in ("ACTIVE", "PAUSED"):
                return err("INVALID_STATUS", "status must be ACTIVE or PAUSED", 400)
            msg_en = body.get("pauseMessageEn", "Service is temporarily paused due to local conditions. Please call our helpline.")
            msg_mni = body.get("pauseMessageMni", "ꯃꯐꯝ ꯑꯁꯤꯒꯤ ꯐꯤꯚꯝꯅꯥ ꯃꯔꯝ ꯑꯣꯏꯗꯨꯅꯥ ꯁꯦꯕꯥ ꯃꯇꯝ ꯈꯔꯒꯤ ꯑꯣꯏꯅꯥ ꯂꯦꯞꯂꯤ꯫")
            conn.execute(
                "UPDATE service_zones SET status=?, pause_message_en=?, pause_message_mni=?, updated_at=? WHERE code=?",
                (new_status, msg_en if new_status == "PAUSED" else "", msg_mni if new_status == "PAUSED" else "", db.utc_now_iso(), zcode),
            )
            log_audit(conn, uid, role, f"ZONE_{new_status}", "SERVICE_ZONE", zcode, {"msg": msg_en})
            return ok(dict(conn.execute("SELECT * FROM service_zones WHERE code=?", (zcode,)).fetchone()), reload_info)

        m = re.fullmatch(r"/api/v1/admin/feature-flags/([^/]+)", path)
        if method == "PATCH" and m:
            if role != "SUPER_ADMIN":
                return err("FORBIDDEN", "SUPER_ADMIN required", 403)
            fkey = m.group(1)
            enabled = 1 if body.get("enabled") else 0
            conn.execute("UPDATE feature_flags SET enabled=?, updated_at=? WHERE key=?", (enabled, db.utc_now_iso(), fkey))
            log_audit(conn, uid, role, "TOGGLE_FLAG", "FEATURE_FLAG", fkey, {"enabled": bool(enabled)})
            return ok({"key": fkey, "enabled": bool(enabled)}, reload_info)

        if method == "GET" and path == "/api/v1/admin/ledger":
            if role not in ("SUPER_ADMIN", "FINANCE_ADMIN"):
                return err("FORBIDDEN", "RBAC rule: Support/Customer cannot read or modify financial ledger!", 403)
            entries = [dict(e) for e in conn.execute("SELECT * FROM ledger_entries ORDER BY created_at DESC LIMIT 100").fetchall()]
            dr_total = conn.execute("SELECT COALESCE(SUM(amount_paise),0) FROM ledger_entries WHERE direction='DR'").fetchone()[0]
            cr_total = conn.execute("SELECT COALESCE(SUM(amount_paise),0) FROM ledger_entries WHERE direction='CR'").fetchone()[0]
            return ok({
                "entries": entries,
                "debitTotalPaise": dr_total,
                "creditTotalPaise": cr_total,
                "balanced": dr_total == cr_total,
            }, reload_info)

        if method == "GET" and path == "/api/v1/admin/dispatch/board":
            if role not in ("SUPER_ADMIN", "OPS_AGENT"):
                return err("FORBIDDEN", "SUPER_ADMIN or OPS_AGENT required", 403)
            now_iso = db.utc_now_iso()
            unassigned = [
                row_to_ride(r, conn)
                for r in conn.execute(
                    """SELECT * FROM ride_bookings b
                       WHERE b.status='OFFERING'
                       AND NOT EXISTS (
                         SELECT 1 FROM dispatch_offers o
                         WHERE o.booking_id=b.id AND o.status='SENT' AND o.expires_at >= ?
                       )
                       ORDER BY b.created_at DESC LIMIT 30""",
                    (now_iso,),
                ).fetchall()
            ]
            active_trips = [
                row_to_ride(r, conn)
                for r in conn.execute(
                    "SELECT * FROM ride_bookings WHERE status IN ('ASSIGNED','DRIVER_ARRIVED','TRIP_STARTED') ORDER BY updated_at DESC LIMIT 30"
                ).fetchall()
            ]
            idle_drivers = [
                dict(p)
                for p in conn.execute(
                    "SELECT id, provider_code, full_name, vehicle_category, plate_number, is_online, current_status, cash_owed_paise, lat, lng, last_location_at FROM providers WHERE is_online=1 AND current_status='IDLE' ORDER BY provider_code"
                ).fetchall()
            ]
            return ok({"unassigned": unassigned, "activeTrips": active_trips, "idleDrivers": idle_drivers}, reload_info)

        m = re.fullmatch(r"/api/v1/admin/rides/([^/]+)/assign-manual", path)
        if method == "POST" and m:
            if role not in ("SUPER_ADMIN", "OPS_AGENT"):
                return err("FORBIDDEN", "SUPER_ADMIN or OPS_AGENT required", 403)
            rid = m.group(1)
            provider_id = body.get("providerId")
            now = db.utc_now_iso()
            conn.execute("BEGIN IMMEDIATE")
            try:
                r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone()
                if not r or r["status"] != "OFFERING":
                    conn.execute("ROLLBACK")
                    return err("INVALID_STATE", "Ride must be OFFERING for manual assignment", 409)
                prov = conn.execute("SELECT * FROM providers WHERE id=?", (provider_id,)).fetchone()
                if not prov or prov["is_online"] != 1 or prov["current_status"] != "IDLE":
                    conn.execute("ROLLBACK")
                    return err("PROVIDER_UNAVAILABLE", "Selected provider must be online and IDLE", 409)
                conn.execute("UPDATE dispatch_offers SET status='SUPERSEDED', responded_at=? WHERE booking_id=? AND status='SENT'", (now, rid))
                conn.execute("UPDATE ride_bookings SET status='ASSIGNED', provider_id=?, updated_at=? WHERE id=?", (prov["id"], now, rid))
                conn.execute("UPDATE providers SET current_status='BUSY' WHERE id=?", (prov["id"],))
                log_status(conn, "RIDE", rid, "OFFERING", "ASSIGNED", uid, "MANUAL_OPS_ASSIGN")
                log_audit(conn, uid, role, "MANUAL_ASSIGN", "RIDE", rid, {"providerId": prov["id"], "reason": body.get("reason", "")})
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
            return ok(row_to_ride(conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/admin/rides/([^/]+)/cancel", path)
        if method == "POST" and m:
            if role not in ("SUPER_ADMIN", "OPS_AGENT"):
                return err("FORBIDDEN", "SUPER_ADMIN or OPS_AGENT required", 403)
            rid = m.group(1)
            reason = str(body.get("reasonCode") or "OPS_CANCELLED")
            now = db.utc_now_iso()
            conn.execute("BEGIN IMMEDIATE")
            try:
                r = conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone()
                if not r:
                    conn.execute("ROLLBACK")
                    return err("NOT_FOUND", "Ride not found", 404)
                if r["status"] == "TRIP_COMPLETED":
                    conn.execute("ROLLBACK")
                    return err("INVALID_STATE", "Completed rides cannot be cancelled", 409)
                conn.execute("UPDATE ride_bookings SET status='CANCELLED_BY_OPS', cancel_reason_code=?, updated_at=? WHERE id=?", (reason, now, rid))
                conn.execute("UPDATE dispatch_offers SET status='SUPERSEDED', responded_at=? WHERE booking_id=? AND status='SENT'", (now, rid))
                if r["provider_id"]:
                    conn.execute("UPDATE providers SET current_status='IDLE' WHERE id=?", (r["provider_id"],))
                log_status(conn, "RIDE", rid, r["status"], "CANCELLED_BY_OPS", uid, reason)
                log_audit(conn, uid, role, "OPS_CANCEL_RIDE", "RIDE", rid, {"reasonCode": reason})
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
            return ok(row_to_ride(conn.execute("SELECT * FROM ride_bookings WHERE id=?", (rid,)).fetchone(), conn), reload_info)

        if method == "GET" and path == "/api/v1/admin/audit-logs":
            if role not in ("SUPER_ADMIN", "FINANCE_ADMIN", "SAFETY_OFFICER"):
                return err("FORBIDDEN", "Insufficient role for audit logs", 403)
            limit = max(1, min(200, int((qs.get("limit", ["50"])[0] or "50"))))
            rows = [dict(a) for a in conn.execute("SELECT * FROM audit_logs ORDER BY created_at DESC LIMIT ?", (limit,)).fetchall()]
            return ok({"auditLogs": rows, "count": len(rows)}, reload_info)

        if method == "GET" and path == "/api/v1/admin/incidents":
            if role not in ("SUPER_ADMIN", "SAFETY_OFFICER", "OPS_AGENT"):
                return err("FORBIDDEN", "Insufficient role for incidents", 403)
            rows = [dict(i) for i in conn.execute("SELECT * FROM incidents ORDER BY created_at DESC LIMIT 50").fetchall()]
            return ok({"incidents": rows, "count": len(rows)}, reload_info)

        m = re.fullmatch(r"/api/v1/admin/incidents/([^/]+)/ack", path)
        if method == "POST" and m:
            if role not in ("SUPER_ADMIN", "SAFETY_OFFICER", "OPS_AGENT"):
                return err("FORBIDDEN", "Insufficient role to acknowledge incident", 403)
            iid = m.group(1)
            inc = conn.execute("SELECT * FROM incidents WHERE id=?", (iid,)).fetchone()
            if not inc:
                return err("NOT_FOUND", "Incident not found", 404)
            now = db.utc_now_iso()
            conn.execute("UPDATE incidents SET status='ACKED', acked_by=?, acked_at=? WHERE id=?", (uid, now, iid))
            log_audit(conn, uid, role, "ACK_INCIDENT", "INCIDENT", iid, {})
            return ok(dict(conn.execute("SELECT * FROM incidents WHERE id=?", (iid,)).fetchone()), reload_info)

        # ---- Admin KYC / Onboarding Queue ----
        if method == "GET" and path == "/api/v1/admin/providers/queue":
            if role not in ("SUPER_ADMIN", "OPS_AGENT", "ONBOARDING_AGENT"):
                return err("FORBIDDEN", "Insufficient role for provider queue", 403)
            provs = [dict(p) for p in conn.execute("SELECT id, provider_code, full_name, vehicle_category, plate_number, verification_status, is_online, current_status, cash_owed_paise, rating_avg FROM providers ORDER BY provider_code").fetchall()]
            docs = [dict(d) for d in conn.execute("SELECT * FROM provider_documents ORDER BY created_at DESC LIMIT 100").fetchall()]
            return ok({"providers": provs, "documents": docs}, reload_info)

        m = re.fullmatch(r"/api/v1/admin/providers/([^/]+)/documents/([^/]+)/review", path)
        if method == "POST" and m:
            if role not in ("SUPER_ADMIN", "ONBOARDING_AGENT"):
                return err("FORBIDDEN", "SUPER_ADMIN or ONBOARDING_AGENT required", 403)
            pid, did = m.group(1), m.group(2)
            decision = str(body.get("status") or "").upper()
            if decision not in ("APPROVED", "REJECTED"):
                return err("INVALID_DECISION", "status must be APPROVED or REJECTED", 400)
            now = db.utc_now_iso()
            doc = conn.execute("SELECT * FROM provider_documents WHERE id=? AND provider_id=?", (did, pid)).fetchone()
            if not doc:
                return err("NOT_FOUND", "Document not found", 404)
            conn.execute(
                "UPDATE provider_documents SET status=?, reviewer_id=?, review_note=?, reviewed_at=? WHERE id=?",
                (decision, uid, str(body.get("note") or "")[:300], now, did),
            )
            log_audit(conn, uid, role, f"DOC_{decision}", "PROVIDER_DOCUMENT", did, {"providerId": pid})
            return ok(dict(conn.execute("SELECT * FROM provider_documents WHERE id=?", (did,)).fetchone()), reload_info)

        m = re.fullmatch(r"/api/v1/admin/providers/([^/]+)/(approve|suspend)", path)
        if method == "POST" and m:
            if role not in ("SUPER_ADMIN", "ONBOARDING_AGENT"):
                return err("FORBIDDEN", "SUPER_ADMIN or ONBOARDING_AGENT required", 403)
            pid, action = m.group(1), m.group(2)
            new_status = "APPROVED" if action == "approve" else "SUSPENDED"
            prov = conn.execute("SELECT * FROM providers WHERE id=?", (pid,)).fetchone()
            if not prov:
                return err("NOT_FOUND", "Provider not found", 404)
            conn.execute("UPDATE providers SET verification_status=?, is_online=CASE WHEN ?='SUSPENDED' THEN 0 ELSE is_online END WHERE id=?", (new_status, new_status, pid))
            log_audit(conn, uid, role, f"PROVIDER_{new_status}", "PROVIDER", pid, {"reason": body.get("reason", "")})
            return ok({"providerId": pid, "verificationStatus": new_status}, reload_info)

        # ---- Admin DPDP Data Requests & Consent Export ----
        if method == "GET" and path == "/api/v1/admin/data-requests":
            if role not in ("SUPER_ADMIN", "SAFETY_OFFICER"):
                return err("FORBIDDEN", "SUPER_ADMIN required", 403)
            rows = [dict(r) for r in conn.execute("SELECT * FROM data_requests ORDER BY created_at DESC LIMIT 100").fetchall()]
            return ok({"requests": rows, "count": len(rows)}, reload_info)

        m = re.fullmatch(r"/api/v1/admin/data-requests/([^/]+)/resolve", path)
        if method == "POST" and m:
            if role != "SUPER_ADMIN":
                return err("FORBIDDEN", "SUPER_ADMIN required", 403)
            rid = m.group(1)
            req_row = conn.execute("SELECT * FROM data_requests WHERE id=?", (rid,)).fetchone()
            if not req_row:
                return err("NOT_FOUND", "Data request not found", 404)
            now = db.utc_now_iso()
            note = str(body.get("note") or "Resolved by admin")[:400]
            if req_row["request_type"] == "DELETE" and body.get("anonymizeUser", False):
                anon_phone = f"deleted-{req_row['user_id'][:10]}"
                conn.execute("UPDATE users SET phone_e164=?, full_name='Deleted User' WHERE id=?", (anon_phone, req_row["user_id"]))
            conn.execute(
                "UPDATE data_requests SET status='RESOLVED', resolution_note=?, resolved_by=?, resolved_at=?, updated_at=? WHERE id=?",
                (note, uid, now, now, rid),
            )
            log_audit(conn, uid, role, "RESOLVE_DATA_REQUEST", "DATA_REQUEST", rid, {"type": req_row["request_type"], "anonymized": bool(body.get("anonymizeUser", False))})
            return ok(dict(conn.execute("SELECT * FROM data_requests WHERE id=?", (rid,)).fetchone()), reload_info)

        if method == "GET" and path == "/api/v1/admin/consents/export":
            if role != "SUPER_ADMIN":
                return err("FORBIDDEN", "SUPER_ADMIN required", 403)
            rows = [dict(r) for r in conn.execute("SELECT id, user_id, purpose_code, notice_version, locale, granted, recorded_at FROM consent_records ORDER BY recorded_at DESC LIMIT 500").fetchall()]
            return ok({"consents": rows, "count": len(rows)}, reload_info)

        # ---- Admin Balanced Ledger Adjustment & KPI Analytics ----
        if method == "POST" and path == "/api/v1/admin/ledger/adjustments":
            if role not in ("SUPER_ADMIN", "FINANCE_ADMIN"):
                return err("FORBIDDEN", "SUPER_ADMIN or FINANCE_ADMIN required", 403)
            memo = str(body.get("memo") or "").strip()
            amount = int(body.get("amountPaise") or 0)
            dr_acct = str(body.get("debitAccount") or "").strip()
            cr_acct = str(body.get("creditAccount") or "").strip()
            if not memo or amount <= 0 or not dr_acct or not cr_acct or dr_acct == cr_acct:
                return err("INVALID_ADJUSTMENT", "memo, amountPaise>0, and distinct debitAccount/creditAccount are required", 400)
            now = db.utc_now_iso()
            jid = db.new_id()
            conn.execute("BEGIN IMMEDIATE")
            try:
                conn.execute(
                    """INSERT INTO ledger_entries (id, journal_id, account_code, direction, amount_paise, entry_type, memo, created_by, created_at)
                       VALUES (?, ?, ?, 'DR', ?, 'MANUAL_ADJUSTMENT', ?, ?, ?)""",
                    (db.new_id(), jid, dr_acct, amount, memo, uid, now),
                )
                conn.execute(
                    """INSERT INTO ledger_entries (id, journal_id, account_code, direction, amount_paise, entry_type, memo, created_by, created_at)
                       VALUES (?, ?, ?, 'CR', ?, 'MANUAL_ADJUSTMENT', ?, ?, ?)""",
                    (db.new_id(), jid, cr_acct, amount, memo, uid, now),
                )
                log_audit(conn, uid, role, "LEDGER_ADJUSTMENT", "LEDGER_JOURNAL", jid, {"amountPaise": amount, "dr": dr_acct, "cr": cr_acct, "memo": memo})
                conn.execute("COMMIT")
            except sqlite3.IntegrityError as exc:
                conn.execute("ROLLBACK")
                return err("INVALID_ACCOUNT", f"Unknown ledger account: {exc}", 400)
            except Exception:
                conn.execute("ROLLBACK")
                raise
            return ok({"journalId": jid, "amountPaise": amount, "balanced": True}, reload_info, 201)

        if method == "GET" and path == "/api/v1/admin/analytics/kpis":
            if role not in ("SUPER_ADMIN", "OPS_AGENT", "FINANCE_ADMIN"):
                return err("FORBIDDEN", "Admin role required", 403)
            gmv = conn.execute("SELECT COALESCE(SUM(final_fare_paise),0) FROM ride_bookings WHERE status='TRIP_COMPLETED'").fetchone()[0]
            completed = conn.execute("SELECT COUNT(*) FROM ride_bookings WHERE status='TRIP_COMPLETED'").fetchone()[0]
            cancelled = conn.execute("SELECT COUNT(*) FROM ride_bookings WHERE status LIKE 'CANCELLED%'").fetchone()[0]
            total_rides = conn.execute("SELECT COUNT(*) FROM ride_bookings").fetchone()[0]
            avg_rating = conn.execute("SELECT ROUND(AVG(customer_rating),2) FROM ride_bookings WHERE customer_rating IS NOT NULL").fetchone()[0]
            payments_paid = conn.execute("SELECT COALESCE(SUM(amount_paise),0) FROM payment_orders WHERE status='PAID'").fetchone()[0]
            open_tickets = conn.execute("SELECT COUNT(*) FROM support_tickets WHERE status='OPEN'").fetchone()[0]
            open_dpdp = conn.execute("SELECT COUNT(*) FROM data_requests WHERE status='SUBMITTED'").fetchone()[0]
            pending_docs = conn.execute("SELECT COUNT(*) FROM provider_documents WHERE status='PENDING'").fetchone()[0]
            return ok({
                "gmvPaise": gmv,
                "completedRides": completed,
                "cancelledRides": cancelled,
                "totalRides": total_rides,
                "completionRatePct": round((completed / total_rides) * 100, 1) if total_rides else 0.0,
                "avgCustomerRating": avg_rating,
                "settledPaymentsPaise": payments_paid,
                "openSupportTickets": open_tickets,
                "pendingDataRequests": open_dpdp,
                "pendingKycDocs": pending_docs,
            }, reload_info)

        return err("NOT_FOUND", f"No route for {method} {path}", 404)
    finally:
        conn.close()
