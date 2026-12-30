"""
Live-reloadable /api/v1 request handlers for Manipur Super-App local PC test server.
Edit this file and SAVE — changes apply on the next HTTP request with zero restart!
"""

import base64
import csv
import hashlib
import heapq
import hmac
import io
import json
import math
import os
import re
import secrets
import shutil
import sqlite3
import struct
import sys
import threading
import time
import unicodedata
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
# Shortest Road-Route Adapter (Google Directions -> OSRM -> fallback)
# Picks the shortest ROAD distance among alternative routes — NOT straight-line!
# ---------------------------------------------------------------------------

_ROUTE_CACHE_TTL_SEC = 3600.0
_ROUTE_BACKOFF_SEC = 15.0


def _osrm_route_active() -> bool:
    return getattr(config, "GEO_PROVIDER", "auto") != "local" and bool(
        getattr(config, "OSRM_ENABLED", True)
    )


def _route_cache_key(prefix: str, p_lat: float, p_lng: float, d_lat: float, d_lng: float) -> str:
    return f"{prefix}:{round(p_lat, 5)},{round(p_lng, 5)}->{round(d_lat, 5)},{round(d_lng, 5)}"


def _decode_google_polyline(encoded: str) -> list[list[float]]:
    """Decode a Google encoded polyline string into [[lat, lng], ...]."""
    points: list[list[float]] = []
    index = 0
    lat = 0
    lng = 0
    length = len(encoded)
    while index < length:
        for is_lng in (False, True):
            shift = 0
            result = 0
            while index < length:
                b = ord(encoded[index]) - 63
                index += 1
                result |= (b & 0x1F) << shift
                shift += 5
                if b < 0x20:
                    break
            delta = ~(result >> 1) if (result & 1) else (result >> 1)
            if is_lng:
                lng += delta
            else:
                lat += delta
        points.append([round(lat / 1e5, 6), round(lng / 1e5, 6)])
    return points


def _route_payload(
    p_lat: float,
    p_lng: float,
    d_lat: float,
    d_lng: float,
    points: list[list[float]],
    distance_m: int,
    duration_s: int,
    provider: str,
    is_road_route: bool,
    alternatives_considered: int = 1,
) -> dict:
    straight_m = straight_distance_m(p_lat, p_lng, d_lat, d_lng)
    dur_s = max(0, int(duration_s))
    return {
        "pickup": {"lat": round(p_lat, 6), "lng": round(p_lng, 6)},
        "drop": {"lat": round(d_lat, 6), "lng": round(d_lng, 6)},
        "points": points,
        "distanceM": max(0, int(distance_m)),
        "durationS": dur_s,
        "etaMin": max(1, int(round(dur_s / 60.0))) if dur_s > 0 else 1,
        "straightDistanceM": straight_m,
        "alternativesConsidered": max(1, int(alternatives_considered)),
        "provider": provider,
        "selection": "shortest_distance",
        "isRoadRoute": bool(is_road_route),
    }


def _google_shortest_road_route(
    p_lat: float,
    p_lng: float,
    d_lat: float,
    d_lng: float,
    store: dict,
    conn: sqlite3.Connection | None = None,
) -> dict | None:
    if not _google_geo_active():
        return None
    ckey = _route_cache_key("groute", p_lat, p_lng, d_lat, d_lng)
    now_m = time.monotonic()
    with store["lock"]:
        cache = store.setdefault("routeCache", {})
        cached = cache.get(ckey)
        if cached and now_m - cached["ts"] < _ROUTE_CACHE_TTL_SEC:
            return dict(cached["data"])
        if now_m < store.get("googleRouteBackoffUntilMono", 0.0):
            return None

    if conn is not None:
        persisted = _geo_db_cache_get(conn, ckey)
        if isinstance(persisted, dict) and persisted.get("isRoadRoute") and len(persisted.get("points") or []) >= 2:
            with store["lock"]:
                store.setdefault("routeCache", {})[ckey] = {"ts": now_m, "data": persisted}
            return dict(persisted)

    params = urlencode({
        "origin": f"{p_lat:.6f},{p_lng:.6f}",
        "destination": f"{d_lat:.6f},{d_lng:.6f}",
        "mode": "driving",
        "alternatives": "true",
        "region": "in",
        "key": config.GOOGLE_MAPS_API_KEY,
    })
    payload = _google_http_get_json(
        f"https://maps.googleapis.com/maps/api/directions/json?{params}"
    )
    if not isinstance(payload, dict):
        with store["lock"]:
            store["googleRouteBackoffUntilMono"] = time.monotonic() + _ROUTE_BACKOFF_SEC
        return None
    if payload.get("status") != "OK":
        return None

    candidates: list[tuple[int, int, list[list[float]]]] = []
    for r in payload.get("routes") or []:
        legs = r.get("legs") or []
        enc = ((r.get("overview_polyline") or {}).get("points") or "").strip()
        if not legs or not enc:
            continue
        dist_m = int(sum((leg.get("distance") or {}).get("value") or 0 for leg in legs))
        dur_s = int(sum((leg.get("duration") or {}).get("value") or 0 for leg in legs))
        if dist_m <= 0:
            continue
        pts = _decode_google_polyline(enc)
        if len(pts) >= 2:
            candidates.append((dist_m, dur_s, pts))

    if not candidates:
        return None

    # Always pick the shortest ROAD distance route, not the fastest-by-duration one
    best_dist_m, best_dur_s, best_pts = min(candidates, key=lambda c: c[0])
    data = _route_payload(
        p_lat, p_lng, d_lat, d_lng, best_pts, best_dist_m, best_dur_s,
        provider="google", is_road_route=True, alternatives_considered=len(candidates),
    )
    if conn is not None:
        _geo_db_cache_put(conn, ckey, "ROUTE", data)
    with store["lock"]:
        store["googleRouteBackoffUntilMono"] = 0.0
        cache = store.setdefault("routeCache", {})
        if len(cache) > 250:
            cache.clear()
        cache[ckey] = {"ts": now_m, "data": data}
    return dict(data)


def _osrm_http_get_json(url: str) -> dict | None:
    try:
        ua = getattr(config, "OSM_NOMINATIM_USER_AGENT", "ManipurSuperApp/1.0 (+local-dev)")
        req = UrlRequest(url, headers={"User-Agent": ua})
        timeout = float(getattr(config, "OSRM_TIMEOUT_S", 4.0))
        with url_open(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except Exception:
        return None


def _osrm_shortest_road_route(
    p_lat: float,
    p_lng: float,
    d_lat: float,
    d_lng: float,
    store: dict,
    conn: sqlite3.Connection | None = None,
) -> dict | None:
    if not _osrm_route_active():
        return None
    ckey = _route_cache_key("osrm_route", p_lat, p_lng, d_lat, d_lng)
    now_m = time.monotonic()
    with store["lock"]:
        cache = store.setdefault("routeCache", {})
        cached = cache.get(ckey)
        if cached and now_m - cached["ts"] < _ROUTE_CACHE_TTL_SEC:
            return dict(cached["data"])
        if now_m < store.get("osrmBackoffUntilMono", 0.0):
            return None

    if conn is not None:
        persisted = _geo_db_cache_get(conn, ckey)
        if isinstance(persisted, dict) and persisted.get("isRoadRoute") and len(persisted.get("points") or []) >= 2:
            with store["lock"]:
                store.setdefault("routeCache", {})[ckey] = {"ts": now_m, "data": persisted}
            return dict(persisted)

    base = getattr(config, "OSRM_BASE_URL", "https://router.project-osrm.org").rstrip("/")
    profile = getattr(config, "OSRM_PROFILE", "driving").strip().lower() or "driving"
    if profile not in ("driving", "car", "bike", "foot", "cycling", "walking"):
        profile = "driving"
    params = urlencode({
        "overview": "full",
        "geometries": "geojson",
        "alternatives": "true",
        "steps": "false",
    })
    url = f"{base}/route/v1/{profile}/{p_lng:.6f},{p_lat:.6f};{d_lng:.6f},{d_lat:.6f}?{params}"
    payload = _osrm_http_get_json(url)
    if not isinstance(payload, dict):
        with store["lock"]:
            store["osrmBackoffUntilMono"] = time.monotonic() + _ROUTE_BACKOFF_SEC
        return None
    if payload.get("code") != "Ok":
        return None

    candidates: list[tuple[int, int, list[list[float]]]] = []
    for r in payload.get("routes") or []:
        dist_raw = r.get("distance")
        dur_raw = r.get("duration") or 0
        coords = (r.get("geometry") or {}).get("coordinates") or []
        if dist_raw is None or float(dist_raw) <= 0 or len(coords) < 2:
            continue
        pts: list[list[float]] = []
        for coord in coords:
            if isinstance(coord, (list, tuple)) and len(coord) >= 2:
                try:
                    pts.append([round(float(coord[1]), 6), round(float(coord[0]), 6)])
                except (TypeError, ValueError):
                    continue
        if len(pts) >= 2:
            candidates.append((int(round(float(dist_raw))), int(round(float(dur_raw))), pts))

    if not candidates:
        return None

    # Always pick the shortest ROAD distance route, NOT the fastest-by-duration one
    best_dist_m, best_dur_s, best_pts = min(candidates, key=lambda c: c[0])
    data = _route_payload(
        p_lat, p_lng, d_lat, d_lng, best_pts, best_dist_m, best_dur_s,
        provider="osrm", is_road_route=True, alternatives_considered=len(candidates),
    )
    if conn is not None:
        _geo_db_cache_put(conn, ckey, "ROUTE", data)
    with store["lock"]:
        store["osrmBackoffUntilMono"] = 0.0
        cache = store.setdefault("routeCache", {})
        if len(cache) > 250:
            cache.clear()
        cache[ckey] = {"ts": now_m, "data": data}
    return dict(data)


# ---------------------------------------------------------------------------
# Local GeoPackage Vector Map & Offline A* Shortest-Road-Distance Router
# Reads dev-server/data/manipur_map.db (built by scripts/import_gpkg_map.py)
# ---------------------------------------------------------------------------

def _map_db_path() -> Path:
    return Path(__file__).resolve().parent / "data" / "manipur_map.db"


def _open_map_db() -> sqlite3.Connection | None:
    p = _map_db_path()
    if not p.exists():
        return None
    try:
        conn = sqlite3.connect(f"file:{p}?mode=ro", uri=True, timeout=3.0)
        conn.row_factory = sqlite3.Row
        return conn
    except Exception:
        return None


def _gpkg_map_meta(store: dict) -> dict:
    p = _map_db_path()
    if not p.exists():
        return {}
    try:
        mtime_ns = p.stat().st_mtime_ns
    except OSError:
        return {}
    with store["lock"]:
        cached = store.get("gpkgMapMeta")
        if cached and cached.get("mtimeNs") == mtime_ns:
            return dict(cached["meta"])
    mconn = _open_map_db()
    if mconn is None:
        return {}
    meta: dict = {}
    try:
        for k, v in mconn.execute("SELECT key, value FROM meta"):
            if k == "bbox":
                try:
                    meta[k] = json.loads(v)
                except Exception:
                    meta[k] = None
            elif k in ("features_count", "labels_count", "graph_nodes", "graph_edges"):
                try:
                    meta[k] = int(v)
                except ValueError:
                    meta[k] = 0
            else:
                meta[k] = v
    except Exception:
        meta = {}
    finally:
        mconn.close()
    with store["lock"]:
        store["gpkgMapMeta"] = {"mtimeNs": mtime_ns, "meta": meta}
    return dict(meta)


def _gpkg_graph_active() -> bool:
    return bool(getattr(config, "GPKG_ROUTING_ENABLED", True)) and _map_db_path().exists()


def _gpkg_map_active() -> bool:
    return bool(getattr(config, "GPKG_MAP_ENABLED", True)) and _map_db_path().exists()


def _get_gpkg_graph(store: dict) -> dict | None:
    p = _map_db_path()
    if not p.exists():
        return None
    try:
        mtime_ns = p.stat().st_mtime_ns
    except OSError:
        return None
    with store["lock"]:
        g = store.get("gpkgGraph")
        if g and g.get("mtimeNs") == mtime_ns:
            return g
    mconn = _open_map_db()
    if mconn is None:
        return None
    try:
        nodes: dict[int, tuple[float, float]] = {}
        cells: dict[tuple[int, int], list[int]] = {}
        for nid, lat, lng, cy, cx in mconn.execute(
            "SELECT id, lat, lng, cell_y, cell_x FROM graph_nodes"
        ):
            nodes[int(nid)] = (float(lat), float(lng))
            cells.setdefault((int(cy), int(cx)), []).append(int(nid))
        adj: dict[int, list[tuple[int, int, float, int, int]]] = {}
        for eid, u, v, dist_m, speed_mps, oneway in mconn.execute(
            "SELECT id, u, v, dist_m, speed_mps, oneway FROM graph_edges"
        ):
            eu, ev, ed, ei = int(u), int(v), int(dist_m), int(eid)
            sp = max(1.0, float(speed_mps))
            adj.setdefault(eu, []).append((ev, ed, sp, ei, 0))
            if not oneway:
                adj.setdefault(ev, []).append((eu, ed, sp, ei, 1))
        if not nodes or not adj:
            return None
        g = {
            "mtimeNs": mtime_ns,
            "nodes": nodes,
            "cells": cells,
            "adj": adj,
        }
    except Exception:
        return None
    finally:
        mconn.close()
    with store["lock"]:
        store["gpkgGraph"] = g
    return g


def _snap_to_gpkg_node(graph: dict, lat: float, lng: float, max_dist_m: float = 2500.0) -> tuple[int, float]:
    nodes = graph["nodes"]
    cells = graph["cells"]
    cy = int(math.floor(lat * 100.0))
    cx = int(math.floor(lng * 100.0))
    best_nid = -1
    best_d = 1e18
    # Search rings 0..3 (~0..3.5 km) and stop early once clearly closest
    for ring in range(0, 4):
        for dy in range(-ring, ring + 1):
            for dx in range(-ring, ring + 1):
                if ring > 0 and max(abs(dy), abs(dx)) != ring:
                    continue
                for nid in cells.get((cy + dy, cx + dx), ()):
                    nlat, nlng = nodes[nid]
                    d = float(straight_distance_m(lat, lng, nlat, nlng))
                    if d < best_d:
                        best_d = d
                        best_nid = nid
        if best_nid >= 0 and best_d <= (ring * 900.0 + 300.0):
            break
    if best_nid < 0 or best_d > max_dist_m:
        return -1, best_d
    return best_nid, best_d


def _unpack_blob_latlng(blob: bytes, scale: float = 1_000_000.0, decimals: int = 5) -> list[list[float]]:
    if not blob:
        return []
    return [
        [round(lat_i / scale, decimals), round(lng_i / scale, decimals)]
        for lat_i, lng_i in struct.iter_unpack("<ii", blob)
    ]


def _gpkg_shortest_road_route(
    p_lat: float,
    p_lng: float,
    d_lat: float,
    d_lng: float,
    store: dict,
    conn: sqlite3.Connection | None = None,
) -> dict | None:
    if not _gpkg_graph_active():
        return None
    ckey = _route_cache_key("gpkg_route", p_lat, p_lng, d_lat, d_lng)
    now_m = time.monotonic()
    with store["lock"]:
        cache = store.setdefault("routeCache", {})
        cached = cache.get(ckey)
        if cached and now_m - cached["ts"] < _ROUTE_CACHE_TTL_SEC:
            return dict(cached["data"])

    graph = _get_gpkg_graph(store)
    if graph is None:
        return None

    # Quick bbox check with small tolerance (~2.5 km) so out-of-extract trips fall through cleanly
    meta = _gpkg_map_meta(store)
    bbox = meta.get("bbox")
    if isinstance(bbox, dict):
        pad = 0.025
        if not (
            bbox["minLat"] - pad <= p_lat <= bbox["maxLat"] + pad
            and bbox["minLng"] - pad <= p_lng <= bbox["maxLng"] + pad
            and bbox["minLat"] - pad <= d_lat <= bbox["maxLat"] + pad
            and bbox["minLng"] - pad <= d_lng <= bbox["maxLng"] + pad
        ):
            return None

    start_id, start_snap_m = _snap_to_gpkg_node(graph, p_lat, p_lng)
    goal_id, goal_snap_m = _snap_to_gpkg_node(graph, d_lat, d_lng)
    if start_id < 0 or goal_id < 0:
        return None

    nodes = graph["nodes"]
    adj = graph["adj"]
    if start_id == goal_id:
        straight_m = straight_distance_m(p_lat, p_lng, d_lat, d_lng)
        data = _route_payload(
            p_lat, p_lng, d_lat, d_lng,
            points=[[round(p_lat, 6), round(p_lng, 6)], [round(d_lat, 6), round(d_lng, 6)]],
            distance_m=straight_m,
            duration_s=max(30, int(round(straight_m / 6.5))),
            provider="gpkg",
            is_road_route=True,
            alternatives_considered=1,
        )
        return data

    glat, glng = nodes[goal_id]
    pq: list[tuple[float, float, int]] = [(float(straight_distance_m(nodes[start_id][0], nodes[start_id][1], glat, glng)), 0.0, start_id)]
    best: dict[int, float] = {start_id: 0.0}
    prev: dict[int, tuple[int, int, int, int, float]] = {}
    found = False
    expansions = 0
    max_expansions = 250000

    while pq and expansions < max_expansions:
        _, du, u = heapq.heappop(pq)
        if u == goal_id:
            found = True
            break
        if du > best.get(u, 1e18):
            continue
        expansions += 1
        for v, w, sp, eid, rev in adj.get(u, ()):
            nd = du + w
            if nd < best.get(v, 1e18):
                best[v] = nd
                prev[v] = (u, eid, rev, w, sp)
                nlat, nlng = nodes[v]
                h = float(straight_distance_m(nlat, nlng, glat, glng))
                heapq.heappush(pq, (nd + h, nd, v))

    if not found:
        return None

    edge_steps: list[tuple[int, int]] = []
    dur_s = (start_snap_m + goal_snap_m) / 6.0
    cur = goal_id
    while cur in prev:
        pu, eid, rev, w, sp = prev[cur]
        edge_steps.append((eid, rev))
        dur_s += w / sp
        cur = pu
    edge_steps.reverse()

    # Fetch exact edge geometries from manipur_map.db
    mconn = _open_map_db()
    if mconn is None:
        return None
    pts_by_eid: dict[int, list[list[float]]] = {}
    try:
        unique_eids = list({eid for eid, _ in edge_steps})
        for i in range(0, len(unique_eids), 400):
            chunk = unique_eids[i : i + 400]
            placeholders = ",".join("?" for _ in chunk)
            for row in mconn.execute(
                f"SELECT id, pts_blob FROM graph_edges WHERE id IN ({placeholders})",
                chunk,
            ):
                pts_by_eid[int(row["id"])] = _unpack_blob_latlng(row["pts_blob"], decimals=6)
    finally:
        mconn.close()

    route_pts: list[list[float]] = [[round(p_lat, 6), round(p_lng, 6)]]
    for eid, rev in edge_steps:
        seg = pts_by_eid.get(eid)
        if not seg:
            continue
        ordered = list(reversed(seg)) if rev else seg
        for pt in ordered:
            if not route_pts or route_pts[-1] != pt:
                route_pts.append(pt)
    end_pt = [round(d_lat, 6), round(d_lng, 6)]
    if not route_pts or route_pts[-1] != end_pt:
        route_pts.append(end_pt)

    total_dist_m = int(round(best[goal_id] + start_snap_m + goal_snap_m))
    data = _route_payload(
        p_lat, p_lng, d_lat, d_lng,
        points=route_pts,
        distance_m=max(1, total_dist_m),
        duration_s=max(30, int(round(dur_s))),
        provider="gpkg",
        is_road_route=True,
        alternatives_considered=1,
    )
    if conn is not None:
        _geo_db_cache_put(conn, ckey, "ROUTE", data)
    with store["lock"]:
        cache = store.setdefault("routeCache", {})
        if len(cache) > 250:
            cache.clear()
        cache[ckey] = {"ts": now_m, "data": data}
    return dict(data)


def get_gpkg_map_features(
    min_lat: float,
    min_lng: float,
    max_lat: float,
    max_lng: float,
    zoom: float,
    store: dict,
) -> dict:
    """Return zoom-filtered vector polygons, roads, waterways, and labels from manipur_map.db."""
    meta = _gpkg_map_meta(store)
    if not _gpkg_map_active():
        return {
            "source": "gpkg",
            "available": False,
            "zoom": zoom,
            "bounds": meta.get("bbox"),
            "polygons": [],
            "lines": [],
            "labels": [],
        }

    # Quantize slightly to maximize in-memory caching for nearby pans
    z_q = round(max(8.0, min(19.0, float(zoom))) * 2.0) / 2.0
    mconn = _open_map_db()
    if mconn is None:
        return {
            "source": "gpkg",
            "available": False,
            "zoom": z_q,
            "bounds": meta.get("bbox"),
            "polygons": [],
            "lines": [],
            "labels": [],
        }

    polygons: list[dict] = []
    lines: list[dict] = []
    labels: list[dict] = []

    poly_cap = 1600 if z_q >= 14.5 else (900 if z_q >= 12.5 else 450)
    line_cap = 2200 if z_q >= 14.0 else (1400 if z_q >= 12.0 else 800)

    try:
        poly_rows = mconn.execute(
            """
            SELECT layer, kind, coords_blob
            FROM features
            WHERE layer IN ('wood', 'landuse', 'park', 'aeroway', 'amenity', 'water', 'building')
              AND min_zoom <= ?
              AND max_lat >= ? AND min_lat <= ?
              AND max_lng >= ? AND min_lng <= ?
            ORDER BY z_order ASC, area_rank DESC
            LIMIT ?
            """,
            (z_q, min_lat, max_lat, min_lng, max_lng, poly_cap),
        ).fetchall()
        for r in poly_rows:
            pts = _unpack_blob_latlng(r["coords_blob"], decimals=5)
            if len(pts) >= 3:
                polygons.append({"l": r["layer"], "k": r["kind"], "p": pts})

        line_rows = mconn.execute(
            """
            SELECT layer, kind, coords_blob
            FROM features
            WHERE layer IN ('waterway', 'road')
              AND min_zoom <= ?
              AND max_lat >= ? AND min_lat <= ?
              AND max_lng >= ? AND min_lng <= ?
            ORDER BY z_order DESC
            LIMIT ?
            """,
            (z_q, min_lat, max_lat, min_lng, max_lng, line_cap),
        ).fetchall()
        # Draw lower-priority roads/waterways first, major highways on top
        for r in reversed(line_rows):
            pts = _unpack_blob_latlng(r["coords_blob"], decimals=5)
            if len(pts) >= 2:
                lines.append({"l": r["layer"], "k": r["kind"], "p": pts})

        lbl_rows = mconn.execute(
            """
            SELECT name, kind, lat, lng, priority
            FROM labels
            WHERE min_zoom <= ?
              AND lat BETWEEN ? AND ?
              AND lng BETWEEN ? AND ?
            ORDER BY priority DESC
            LIMIT 55
            """,
            (z_q, min_lat, max_lat, min_lng, max_lng),
        ).fetchall()
        for r in lbl_rows:
            labels.append({
                "n": r["name"],
                "k": r["kind"],
                "lat": round(float(r["lat"]), 5),
                "lng": round(float(r["lng"]), 5),
                "p": int(r["priority"]),
            })
    finally:
        mconn.close()

    return {
        "source": "gpkg",
        "available": True,
        "zoom": z_q,
        "bounds": meta.get("bbox"),
        "polygons": polygons,
        "lines": lines,
        "labels": labels,
    }


def get_shortest_road_route(
    p_lat: float,
    p_lng: float,
    d_lat: float,
    d_lng: float,
    store: dict,
    conn: sqlite3.Connection | None = None,
) -> dict:
    """Resolve the shortest road-network route from pickup to drop."""
    straight_m = straight_distance_m(p_lat, p_lng, d_lat, d_lng)
    if straight_m < 15:
        return _route_payload(
            p_lat, p_lng, d_lat, d_lng,
            points=[[round(p_lat, 6), round(p_lng, 6)], [round(d_lat, 6), round(d_lng, 6)]],
            distance_m=straight_m,
            duration_s=0,
            provider="direct",
            is_road_route=True,
            alternatives_considered=1,
        )

    g_route = _google_shortest_road_route(p_lat, p_lng, d_lat, d_lng, store, conn)
    if g_route is not None:
        return g_route

    if getattr(config, "GPKG_ROUTING_PRIMARY", True):
        local_route = _gpkg_shortest_road_route(p_lat, p_lng, d_lat, d_lng, store, conn)
        if local_route is not None:
            return local_route

    o_route = _osrm_shortest_road_route(p_lat, p_lng, d_lat, d_lng, store, conn)
    if o_route is not None:
        return o_route

    if not getattr(config, "GPKG_ROUTING_PRIMARY", True):
        local_route = _gpkg_shortest_road_route(p_lat, p_lng, d_lat, d_lng, store, conn)
        if local_route is not None:
            return local_route

    est_m = haversine_m(p_lat, p_lng, d_lat, d_lng)
    est_dur_s = max(60, int(round(est_m / 7.5)))
    return _route_payload(
        p_lat, p_lng, d_lat, d_lng,
        points=[[round(p_lat, 6), round(p_lng, 6)], [round(d_lat, 6), round(d_lng, 6)]],
        distance_m=est_m,
        duration_s=est_dur_s,
        provider="fallback",
        is_road_route=False,
        alternatives_considered=1,
    )


# ---------------------------------------------------------------------------
# Offline Detailed Manipur OSM Places DB (FTS5 + Trigram + Phonetic + Fuzzy)
# ---------------------------------------------------------------------------

_SEARCH_NON_ALNUM_RE = re.compile(r"[^a-z0-9\s]+")
_SEARCH_SPACE_RE = re.compile(r"\s+")
_SEARCH_QUALIFIERS = {
    "village", "bazar", "bazaar", "market", "leikai", "colony", "town",
    "road", "rd", "street", "st", "lane", "manipur", "india", "near", "main",
}


def _normalize_search_text(text: str) -> str:
    if not text:
        return ""
    s = unicodedata.normalize("NFKD", text)
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    s = s.lower().replace("&", " and ")
    s = _SEARCH_NON_ALNUM_RE.sub(" ", s)
    return _SEARCH_SPACE_RE.sub(" ", s).strip()


def _phonetic_search_word(word: str) -> str:
    w = _normalize_search_text(word)
    if not w:
        return ""
    w = w.replace("bazaar", "bazar").replace("bazaars", "bazar")
    w = w.replace("keithel", "kethel").replace("keithal", "kethel")
    w = w.replace("ph", "f").replace("sh", "s").replace("ch", "z").replace("zh", "z")
    w = w.replace("kh", "k").replace("gh", "g").replace("bh", "b").replace("dh", "d").replace("th", "t")
    w = w.replace("ee", "i").replace("oo", "u").replace("aa", "a").replace("ei", "i").replace("ai", "a")
    w = w.replace("ey", "i").replace("ay", "a").replace("y", "i").replace("w", "v").replace("q", "k")
    w = w.replace("j", "z").replace("c", "k").replace("e", "i").replace("o", "u")
    out = []
    for ch in w:
        if not out or out[-1] != ch:
            out.append(ch)
    return "".join(out)


def _phonetic_search_text(text: str) -> str:
    norm = _normalize_search_text(text)
    if not norm:
        return ""
    return " ".join(_phonetic_search_word(tok) for tok in norm.split() if tok)


def _bounded_edit_distance(a: str, b: str, max_dist: int = 2) -> int:
    if a == b:
        return 0
    la, lb = len(a), len(b)
    if abs(la - lb) > max_dist:
        return max_dist + 1
    prev = list(range(lb + 1))
    for i in range(1, la + 1):
        curr = [i] + [0] * lb
        row_min = curr[0]
        ca = a[i - 1]
        for j in range(1, lb + 1):
            cost = 0 if ca == b[j - 1] else 1
            v = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            curr[j] = v
            if v < row_min:
                row_min = v
        if row_min > max_dist:
            return max_dist + 1
        prev = curr
    return prev[lb]


def _places_db_path() -> Path:
    return Path(__file__).resolve().parent / "data" / "manipur_places.db"


def _open_places_db() -> sqlite3.Connection | None:
    p = _places_db_path()
    if not p.exists():
        return None
    try:
        conn = sqlite3.connect(f"file:{p}?mode=ro", uri=True, timeout=3.0)
        conn.row_factory = sqlite3.Row
        return conn
    except Exception:
        return None


def _places_db_count(store: dict) -> int:
    p = _places_db_path()
    if not p.exists():
        return 0
    try:
        mtime_ns = p.stat().st_mtime_ns
    except OSError:
        return 0
    with store["lock"]:
        cached = store.get("placesDbMeta")
        if cached and cached.get("mtimeNs") == mtime_ns:
            return int(cached["count"])
    pconn = _open_places_db()
    if pconn is None:
        return 0
    try:
        cnt = int(pconn.execute("SELECT COUNT(*) FROM places").fetchone()[0])
    except Exception:
        cnt = 0
    finally:
        pconn.close()
    with store["lock"]:
        store["placesDbMeta"] = {"mtimeNs": mtime_ns, "count": cnt}
    return cnt


def _fts_token(tok: str) -> str:
    clean = re.sub(r"[^a-z0-9]", "", tok)
    return f'"{clean}"*' if clean else ""


def _score_place_match(
    item: dict,
    norm_q: str,
    core_tokens: list[str],
    phon_tokens: list[str],
) -> float:
    if not norm_q:
        return float(item.get("_priority", 50)) + (100.0 if item.get("source") == "local" else 0.0)

    primary_norm = _normalize_search_text(item.get("primaryName", ""))
    alt_str = " ".join(item.get("altSpellings") or [])
    alt_norm = _normalize_search_text(alt_str)
    loc_norm = _normalize_search_text(item.get("locality", ""))
    mni_low = (item.get("nameMni") or "").lower()
    hay_norm = f"{primary_norm} {alt_norm} {loc_norm}".strip()
    hay_words = hay_norm.split()
    primary_words = primary_norm.split()
    phon_hay = item.get("_phoneticKey") or _phonetic_search_text(hay_norm)
    phon_words = phon_hay.split()

    score = 0.0
    if primary_norm == norm_q:
        score += 1000.0
    elif primary_norm.startswith(norm_q):
        score += 650.0
    elif norm_q in primary_norm:
        score += 360.0
    elif norm_q in alt_norm:
        score += 300.0
    elif norm_q in mni_low:
        score += 340.0
    elif norm_q in loc_norm:
        score += 120.0

    # Check stripped parenthetical exact match e.g. "Kangla Fort (West Gate)" vs "kangla fort"
    primary_base = _normalize_search_text(re.sub(r"\([^)]*\)", " ", item.get("primaryName", "")))
    if primary_base == norm_q and primary_norm != norm_q:
        score += 820.0

    # Length-tightness bonus so "Imphal" / "Imphal Airport" beats "Some Long Random Name Imphal"
    if primary_norm and (norm_q in primary_norm or any(tok in primary_norm for tok in core_tokens)):
        score += min(65.0, (len(norm_q) / max(len(primary_norm), len(norm_q))) * 65.0)

    if core_tokens:
        prefix_hits = sum(
            1 for tok in core_tokens
            if any(w.startswith(tok) for w in primary_words)
            or any(w.startswith(tok) for w in hay_words)
        )
        substr_hits = sum(1 for tok in core_tokens if tok in hay_norm)
        if prefix_hits == len(core_tokens):
            score += 420.0
        elif substr_hits == len(core_tokens):
            score += 290.0
        else:
            score += prefix_hits * 70.0 + substr_hits * 35.0

    if phon_tokens:
        p_primary_hits = sum(
            1 for pt in phon_tokens
            if pt and any(pw.startswith(pt) for pw in _phonetic_search_text(primary_norm).split())
        )
        p_prefix_hits = sum(
            1 for pt in phon_tokens
            if pt and any(pw.startswith(pt) for pw in phon_words)
        )
        if p_primary_hits == len(phon_tokens):
            score += 310.0
        elif p_prefix_hits == len(phon_tokens):
            score += 210.0
        else:
            score += p_prefix_hits * 45.0

    # Bounded fuzzy edit distance bonus when exact/prefix wasn't strong
    if score < 350.0 and core_tokens:
        fuzzy_bonus = 0.0
        primary_word_set = primary_words[:6]
        alt_word_set = alt_norm.split()[:6]
        for tok in core_tokens:
            if len(tok) < 3:
                continue
            max_d = 1 if len(tok) <= 4 else 2
            best_d = max_d + 1
            in_primary = False
            for w in primary_word_set:
                if len(w) < 2:
                    continue
                d = _bounded_edit_distance(tok, w, max_d)
                if d < best_d:
                    best_d = d
                    in_primary = True
                    if d == 0:
                        break
            if best_d > 1:
                for w in alt_word_set:
                    if len(w) < 2:
                        continue
                    d = _bounded_edit_distance(tok, w, max_d)
                    if d < best_d:
                        best_d = d
                        in_primary = False
                        if d == 0:
                            break
            if best_d == 1:
                tight = in_primary and (len(tok) / max(len(primary_norm), len(tok)) >= 0.7)
                fuzzy_bonus += 320.0 if tight else (185.0 if in_primary else 120.0)
            elif best_d == 2:
                fuzzy_bonus += 130.0 if in_primary else 60.0
        score += fuzzy_bonus

    if score <= 0.0:
        return 0.0

    # Curated local landmarks (with pickup tips & Meitei names) get a moderate priority boost
    if item.get("source") == "local":
        score += 75.0

    cat_bonus = {
        "CITY": 42.0,
        "AIRPORT": 40.0,
        "TOWN": 28.0,
        "HOSPITAL": 16.0,
        "MARKET": 14.0,
        "TRANSIT": 12.0,
    }.get(item.get("category", ""), 0.0)
    score += cat_bonus

    score += float(item.get("_priority", 50)) * 1.15
    # Slight tie-breaker toward Imphal center so Imphal results rank ahead of distant homonyms
    dist_km = straight_distance_m(config.IMPHAL_CENTER_LAT, config.IMPHAL_CENTER_LNG, float(item["lat"]), float(item["lng"])) / 1000.0
    score += max(0.0, 20.0 - min(20.0, dist_km * 0.2))
    return score


def _search_manipur_places_db(raw_query: str, limit: int = 25) -> list[dict]:
    norm_q = _normalize_search_text(raw_query)
    if len(norm_q) < 2:
        return []
    pconn = _open_places_db()
    if pconn is None:
        return []

    raw_tokens = norm_q.split()
    core_tokens = [t for t in raw_tokens if t not in _SEARCH_QUALIFIERS] or raw_tokens
    phon_tokens = [_phonetic_search_word(t) for t in core_tokens if len(t) >= 2]

    rows_by_id: dict[str, sqlite3.Row] = {}
    try:
        # Stage 1: FTS5 prefix search across name + alt_names + locality + phonetic_key
        fts_parts = []
        for t in core_tokens:
            ft = _fts_token(t)
            pt = _fts_token(_phonetic_search_word(t))
            if ft and pt and pt != ft:
                fts_parts.append(f"({ft} OR phonetic_key:{pt})")
            elif ft:
                fts_parts.append(ft)
        if fts_parts:
            fts_q = " AND ".join(fts_parts)
            for row in pconn.execute(
                """SELECT p.* FROM places_fts f
                   JOIN places p ON p.rowid = f.rowid
                   WHERE places_fts MATCH ?
                   ORDER BY p.priority DESC
                   LIMIT 160""",
                (fts_q,),
            ).fetchall():
                rows_by_id[row["id"]] = row

        # Stage 2: Trigram substring search (great for mid-word matches)
        if len(norm_q) >= 3 and len(rows_by_id) < 35:
            tri_tok = re.sub(r"[^a-z0-9 ]", "", " ".join(core_tokens)).strip()
            if len(tri_tok) >= 3:
                try:
                    for row in pconn.execute(
                        """SELECT p.* FROM places_trigram t
                           JOIN places p ON p.rowid = t.rowid
                           WHERE places_trigram MATCH ?
                           ORDER BY p.priority DESC
                           LIMIT 100""",
                        (f'"{tri_tok}"',),
                    ).fetchall():
                        rows_by_id[row["id"]] = row
                except Exception:
                    pass

        # Stage 3: Broad OR FTS search for partial/multi-word queries with typos
        if len(rows_by_id) < 12 and len(core_tokens) >= 1:
            or_parts = []
            for t in core_tokens:
                if len(t) >= 3:
                    or_parts.append(_fts_token(t))
                    pt = _phonetic_search_word(t)
                    if len(pt) >= 2:
                        or_parts.append(f"phonetic_key:{_fts_token(pt)}")
            if or_parts:
                try:
                    for row in pconn.execute(
                        """SELECT p.* FROM places_fts f
                           JOIN places p ON p.rowid = f.rowid
                           WHERE places_fts MATCH ?
                           ORDER BY p.priority DESC
                           LIMIT 120""",
                        (" OR ".join(or_parts),),
                    ).fetchall():
                        rows_by_id[row["id"]] = row
                except Exception:
                    pass

        # Always include major hubs (CITY/TOWN/AIRPORT — ~50 rows) for single-token typo resilience
        if len(core_tokens) == 1 and len(core_tokens[0]) >= 3:
            for row in pconn.execute(
                "SELECT * FROM places WHERE category IN ('CITY', 'TOWN', 'AIRPORT')"
            ).fetchall():
                rows_by_id[row["id"]] = row

        # Stage 4: Prefix LIKE scan for nasty single-word typos (e.g. "impal", "airpot", "bshnpur")
        if len(rows_by_id) < 12:
            t0 = core_tokens[0]
            if len(t0) >= 3:
                p0 = _phonetic_search_word(t0)
                likes = {f"{t0[:2]}%"}
                if len(p0) >= 2:
                    likes.add(f"{p0[:2]}%")
                for lk in list(likes)[:2]:
                    for row in pconn.execute(
                        """SELECT * FROM places
                           WHERE norm_name LIKE ? OR phonetic_key LIKE ?
                           ORDER BY priority DESC
                           LIMIT 180""",
                        (lk, lk),
                    ).fetchall():
                        rows_by_id[row["id"]] = row
    except Exception:
        return []
    finally:
        pconn.close()

    scored: list[tuple[float, dict]] = []
    for r in rows_by_id.values():
        alts = [a.strip() for a in (r["alt_names"] or "").split(",") if a.strip()]
        item = {
            "id": r["id"],
            "locality": r["locality"],
            "primaryName": r["primary_name"],
            "nameMni": r["name_mni"] or r["primary_name"],
            "altSpellings": alts,
            "pickupTip": "",
            "lat": float(r["lat"]),
            "lng": float(r["lng"]),
            "category": r["category"],
            "source": "osm",
            "_priority": int(r["priority"]),
            "_phoneticKey": r["phonetic_key"] or "",
        }
        sc = _score_place_match(item, norm_q, core_tokens, phon_tokens)
        if sc > 0.0:
            scored.append((sc, item))

    scored.sort(key=lambda pair: -pair[0])
    out = []
    for _, item in scored[:limit]:
        out.append({k: v for k, v in item.items() if not k.startswith("_")})
    return out


def _reverse_manipur_places_db(lat: float, lng: float, max_dist_m: int = 220) -> dict | None:
    pconn = _open_places_db()
    if pconn is None:
        return None
    d_lat = max_dist_m / 111000.0 + 0.0005
    d_lng = max_dist_m / 100000.0 + 0.0005
    try:
        rows = pconn.execute(
            """SELECT primary_name, name_mni, locality, category, lat, lng, priority
               FROM places
               WHERE lat BETWEEN ? AND ? AND lng BETWEEN ? AND ?
               LIMIT 120""",
            (lat - d_lat, lat + d_lat, lng - d_lng, lng + d_lng),
        ).fetchall()
    except Exception:
        return None
    finally:
        pconn.close()

    best = None
    best_dist = None
    for r in rows:
        dm = straight_distance_m(lat, lng, float(r["lat"]), float(r["lng"]))
        if dm <= max_dist_m:
            # Prefer closer POI, slight preference for higher-priority landmarks/roads over tiny shops
            eff = dm - min(35, int(r["priority"]) * 0.35)
            if best is None or eff < best[0]:
                best = (eff, dm, r)
                best_dist = dm
    if best is None:
        return None
    _, dm, r = best
    name = r["primary_name"]
    loc = r["locality"] or ""
    loc_short = loc.split(",")[0].strip() if loc else ""
    label = f"{name}, {loc_short}" if loc_short and loc_short.lower() != name.lower() else name
    return {
        "label": label,
        "labelMni": r["name_mni"] or label,
        "locality": loc,
        "distanceM": best_dist,
        "source": "osm",
    }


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


def _iso_after_minutes(minutes: float) -> str:
    return (datetime.now(timezone.utc) + timedelta(minutes=max(0.0, minutes))).strftime("%Y-%m-%dT%H:%M:%SZ")


def _estimate_food_prep_minutes(items_with_qty: list[tuple[int, int]], active_preparing: int, default_prep: int) -> int:
    if not items_with_qty:
        return max(5, int(default_prep or 20))
    max_item_prep = max(max(5, int(p or default_prep or 15)) for p, _ in items_with_qty)
    total_qty = sum(max(1, int(q)) for _, q in items_with_qty)
    qty_buffer = max(0, (total_qty - 1) // 3) * 2
    load_buffer = min(15, max(0, int(active_preparing)) * 3)
    return max(5, min(120, max_item_prep + qty_buffer + load_buffer))


def _estimate_driver_to_outlet_min(conn: sqlite3.Connection, lat: float, lng: float) -> int:
    rows = conn.execute(
        """SELECT lat, lng FROM providers
           WHERE verification_status='APPROVED' AND is_online=1 AND current_status='IDLE'
           AND cash_owed_paise < ?""",
        (config.MAX_CASH_OWED_PAISE,),
    ).fetchall()
    if not rows:
        return 6
    best_m = min(straight_distance_m(lat, lng, float(r["lat"]), float(r["lng"])) for r in rows)
    return max(2, min(25, int(round(best_m / 350.0))))


def _calculate_food_quote(items: list[dict], outlet: sqlite3.Row, dist_m: int, active_preparing: int) -> dict:
    subtotal = sum(int(i["unitPricePaise"]) * int(i["qty"]) for i in items)
    packaging = int(outlet["packaging_paise"] if outlet["packaging_paise"] is not None else config.FOOD_DEFAULT_PACKAGING_PAISE)
    extra_m = max(0, int(dist_m) - int(config.FOOD_DELIVERY_BASE_DIST_M))
    delivery_fee = int(config.FOOD_DELIVERY_BASE_PAISE) + int(round((extra_m / 1000.0) * int(config.FOOD_DELIVERY_PER_KM_PAISE)))
    taxable = subtotal + packaging + delivery_fee
    gst_paise = (taxable * int(config.GST_9_5_BPS) + 5000) // 10000
    total_paise = taxable + gst_paise
    commission_paise = (subtotal * int(config.FOOD_COMMISSION_BPS) + 5000) // 10000
    merchant_net_paise = max(0, subtotal + packaging - commission_paise)
    driver_earnings_paise = delivery_fee
    prep_min = _estimate_food_prep_minutes(
        [(int(i["prepMinutes"]), int(i["qty"])) for i in items],
        active_preparing,
        int(outlet["default_prep_minutes"] or 20),
    )
    travel_min = max(4, int(round(max(800, dist_m) / 350.0)))
    return {
        "subtotalPaise": subtotal,
        "packagingPaise": packaging,
        "deliveryFeePaise": delivery_fee,
        "gstPaise": gst_paise,
        "totalPaise": total_paise,
        "commissionPaise": commission_paise,
        "merchantNetPaise": merchant_net_paise,
        "driverEarningsPaise": driver_earnings_paise,
        "estimatedPrepMin": prep_min,
        "estimatedTravelMin": travel_min,
        "estimatedDeliveryMin": prep_min + travel_min,
    }


def _row_to_outlet(r: sqlite3.Row, conn: sqlite3.Connection | None = None) -> dict:
    item_count = 0
    if conn is not None:
        item_count = conn.execute(
            "SELECT COUNT(*) FROM menu_items WHERE outlet_id=? AND in_stock=1",
            (r["id"],),
        ).fetchone()[0]
    return {
        "id": r["id"],
        "ownerUserId": r["owner_user_id"],
        "name": r["name"],
        "cuisine": r["cuisine"] or "",
        "description": r["description"] or "",
        "addressText": r["address_text"] or "",
        "lat": float(r["lat"]),
        "lng": float(r["lng"]),
        "zoneCode": r["zone_code"],
        "fssaiNumber": r["fssai_number"] or "",
        "fssaiExpiresAt": r["fssai_expires_at"],
        "fssaiStatus": r["fssai_status"],
        "isOpen": bool(r["is_open"]),
        "openTime": (r["open_time"] if "open_time" in r.keys() else "09:00") or "09:00",
        "closeTime": (r["close_time"] if "close_time" in r.keys() else "21:30") or "21:30",
        "defaultPrepMinutes": int(r["default_prep_minutes"] or 20),
        "packagingPaise": int(r["packaging_paise"] or 0),
        "status": r["status"],
        "inStockItemCount": int(item_count),
        "createdAt": r["created_at"],
        "updatedAt": r["updated_at"],
    }


def _row_to_menu_item(r: sqlite3.Row) -> dict:
    return {
        "id": r["id"],
        "outletId": r["outlet_id"],
        "category": r["category"],
        "name": r["name"],
        "description": r["description"] or "",
        "pricePaise": int(r["price_paise"]),
        "isVeg": bool(r["is_veg"]),
        "inStock": bool(r["in_stock"]),
        "prepMinutes": int(r["prep_minutes"] or 15),
        "sortOrder": int(r["sort_order"] or 0),
    }


def _row_to_food_order(r: sqlite3.Row, conn: sqlite3.Connection) -> dict:
    outlet = conn.execute("SELECT id, name, address_text, lat, lng, cuisine FROM outlets WHERE id=?", (r["outlet_id"],)).fetchone()
    items = [
        {
            "id": it["id"],
            "menuItemId": it["menu_item_id"],
            "name": it["item_name_snapshot"],
            "qty": int(it["qty"]),
            "unitPricePaise": int(it["unit_price_paise"]),
            "prepMinutes": int(it["prep_minutes_snapshot"]),
            "lineTotalPaise": int(it["line_total_paise"]),
        }
        for it in conn.execute("SELECT * FROM food_order_items WHERE food_order_id=?", (r["id"],)).fetchall()
    ]
    driver = None
    if r["provider_id"]:
        p = conn.execute(
            "SELECT id, provider_code, full_name, phone_e164, vehicle_category, plate_number, vehicle_model, rating_avg, lat, lng FROM providers WHERE id=?",
            (r["provider_id"],),
        ).fetchone()
        if p:
            driver = dict(p)
    return {
        "id": r["id"],
        "orderCode": r["order_code"],
        "customerId": r["customer_id"],
        "outletId": r["outlet_id"],
        "outletName": outlet["name"] if outlet else "Restaurant",
        "outletAddress": outlet["address_text"] if outlet else "",
        "outletLat": float(outlet["lat"]) if outlet else 24.8074,
        "outletLng": float(outlet["lng"]) if outlet else 93.9410,
        "status": r["status"],
        "deliveryLabel": r["delivery_label"],
        "deliveryLat": float(r["delivery_lat"]),
        "deliveryLng": float(r["delivery_lng"]),
        "deliveryNote": r["delivery_note"] or "",
        "paymentMode": r["payment_mode"],
        "paymentStatus": r["payment_status"],
        "subtotalPaise": int(r["subtotal_paise"]),
        "packagingPaise": int(r["packaging_paise"]),
        "deliveryFeePaise": int(r["delivery_fee_paise"]),
        "gstPaise": int(r["gst_paise"]),
        "commissionPaise": int(r["commission_paise"]),
        "merchantNetPaise": int(r["merchant_net_paise"]),
        "driverEarningsPaise": int(r["driver_earnings_paise"]),
        "totalPaise": int(r["total_paise"]),
        "estimatedPrepMin": int(r["estimated_prep_min"]),
        "confirmedPrepMin": r["confirmed_prep_min"],
        "promisedPrepAt": r["promised_prep_at"],
        "dispatchAfterAt": r["dispatch_after_at"],
        "pickupOtp": r["pickup_otp"],
        "rejectReason": r["reject_reason"] or "",
        "items": items,
        "driver": driver,
        "acceptedAt": r["accepted_at"],
        "readyAt": r["ready_at"],
        "pickedUpAt": r["picked_up_at"],
        "deliveredAt": r["delivered_at"],
        "createdAt": r["created_at"],
        "updatedAt": r["updated_at"],
    }


def _fan_out_food_offers(conn: sqlite3.Connection, order_row: sqlite3.Row, now_iso: str) -> int:
    if order_row["provider_id"]:
        return 0
    existing = conn.execute(
        "SELECT COUNT(*) FROM food_delivery_offers WHERE food_order_id=? AND status='SENT' AND expires_at >= ?",
        (order_row["id"], now_iso),
    ).fetchone()[0]
    if existing > 0:
        return int(existing)
    candidates = conn.execute(
        """SELECT id FROM providers
           WHERE verification_status='APPROVED' AND is_online=1 AND current_status='IDLE'
           AND provider_type='DRIVER' AND cash_owed_paise < ?""",
        (config.MAX_CASH_OWED_PAISE,),
    ).fetchall()
    exp_iso = (datetime.now(timezone.utc) + timedelta(seconds=int(config.FOOD_OFFER_TTL_SECONDS))).strftime("%Y-%m-%dT%H:%M:%SZ")
    sent = 0
    for c in candidates:
        conn.execute(
            """INSERT INTO food_delivery_offers
               (id, food_order_id, provider_id, status, offered_earnings_paise, expires_at, created_at)
               VALUES (?, ?, ?, 'SENT', ?, ?, ?)""",
            (db.new_id(), order_row["id"], c["id"], int(order_row["driver_earnings_paise"]), exp_iso, now_iso),
        )
        sent += 1
    if sent > 0 and order_row["status"] == "ACCEPTED_PREPARING":
        conn.execute(
            "UPDATE food_orders SET status='OFFERING_DRIVER', updated_at=? WHERE id=?",
            (now_iso, order_row["id"]),
        )
        log_status(conn, "FOOD_ORDER", order_row["id"], "ACCEPTED_PREPARING", "OFFERING_DRIVER", "SYSTEM")
    return sent


def _sweep_and_dispatch_food_orders(conn: sqlite3.Connection, now_iso: str) -> None:
    conn.execute(
        "UPDATE food_delivery_offers SET status='EXPIRED', responded_at=? WHERE status='SENT' AND expires_at < ?",
        (now_iso, now_iso),
    )
    due = conn.execute(
        """SELECT * FROM food_orders
           WHERE status IN ('ACCEPTED_PREPARING', 'OFFERING_DRIVER')
           AND provider_id IS NULL
           AND dispatch_after_at IS NOT NULL
           AND dispatch_after_at <= ?""",
        (now_iso,),
    ).fetchall()
    for o in due:
        _fan_out_food_offers(conn, o, now_iso)


def _ensure_food_ledger_accounts(conn: sqlite3.Connection, outlet_id: str, outlet_name: str, provider_id: str) -> None:
    conn.execute(
        "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, 'MERCHANT', 'LIABILITY', ?)",
        (f"MERCHANT_PAYABLE:{outlet_id}", f"Earnings Payable — {outlet_name}"),
    )
    conn.execute(
        "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES ('PLATFORM_REVENUE', 'PLATFORM', 'REVENUE', 'Platform Commission')",
    )
    conn.execute(
        "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES ('GST_9_5_PAYABLE', 'TAX_AUTHORITY', 'LIABILITY', 'Section 9(5) GST Payable')",
    )
    conn.execute(
        "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, 'PROVIDER', 'LIABILITY', 'Provider Earnings Payable')",
        (f"PROVIDER_PAYABLE:{provider_id}",),
    )
    conn.execute(
        "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, 'PROVIDER', 'ASSET', 'Provider Cash In Hand')",
        (f"PROVIDER_CASH_IN_HAND:{provider_id}",),
    )


def _calculate_parcel_quote(size_code: str, dist_m: int) -> dict:
    tiers = config.PARCEL_SIZE_TIERS
    code = size_code.upper() if size_code and size_code.upper() in tiers else "SMALL"
    spec = tiers[code]
    safe_dist_m = max(500, int(dist_m))
    base_paise = int(spec["base_paise"])
    extra_m = max(0, safe_dist_m - int(config.PARCEL_BASE_DIST_M))
    distance_paise = int(round((extra_m / 1000.0) * int(spec["per_km_paise"])))
    subtotal_paise = base_paise + distance_paise
    gst_paise = (subtotal_paise * int(config.GST_9_5_BPS) + 5000) // 10000
    total_paise = subtotal_paise + gst_paise
    commission_paise = (subtotal_paise * int(config.PARCEL_COMMISSION_BPS) + 5000) // 10000
    driver_earnings_paise = max(0, subtotal_paise - commission_paise)
    eta_min = max(8, int(round(max(1000, safe_dist_m) / 350.0)) + 6)
    return {
        "packageSize": code,
        "label": spec["label"],
        "weightHint": spec["weightHint"],
        "maxWeightKg": float(spec["maxWeightKg"]),
        "distanceM": safe_dist_m,
        "basePaise": base_paise,
        "distancePaise": distance_paise,
        "subtotalPaise": subtotal_paise,
        "gstPaise": gst_paise,
        "commissionPaise": commission_paise,
        "driverEarningsPaise": driver_earnings_paise,
        "totalPaise": total_paise,
        "estimatedMinutes": eta_min,
    }


def _row_to_parcel_order(r: sqlite3.Row, conn: sqlite3.Connection) -> dict:
    driver = None
    if r["provider_id"]:
        p = conn.execute(
            "SELECT id, provider_code, full_name, phone_e164, vehicle_category, plate_number, vehicle_model, lat, lng, rating_avg FROM providers WHERE id=?",
            (r["provider_id"],),
        ).fetchone()
        if p:
            driver = dict(p)
    return {
        "id": r["id"],
        "orderCode": r["order_code"],
        "customerId": r["customer_id"],
        "providerId": r["provider_id"],
        "driver": driver,
        "zoneCode": r["zone_code"],
        "status": r["status"],
        "pickupLabel": r["pickup_label"],
        "pickupLat": float(r["pickup_lat"]),
        "pickupLng": float(r["pickup_lng"]),
        "senderName": r["sender_name"] or "",
        "senderPhone": r["sender_phone"] or "",
        "pickupNote": r["pickup_note"] or "",
        "dropLabel": r["drop_label"],
        "dropLat": float(r["drop_lat"]),
        "dropLng": float(r["drop_lng"]),
        "recipientName": r["recipient_name"] or "",
        "recipientPhone": r["recipient_phone"] or "",
        "dropNote": r["drop_note"] or "",
        "packageSize": r["package_size"],
        "packageDesc": r["package_desc"] or "",
        "weightKg": float(r["weight_kg"] or 1.0),
        "distanceM": int(r["distance_m"] or 0),
        "paymentMode": r["payment_mode"],
        "paymentStatus": r["payment_status"],
        "basePaise": int(r["base_paise"]),
        "distancePaise": int(r["distance_paise"]),
        "subtotalPaise": int(r["subtotal_paise"]),
        "gstPaise": int(r["gst_paise"]),
        "commissionPaise": int(r["commission_paise"]),
        "driverEarningsPaise": int(r["driver_earnings_paise"]),
        "totalPaise": int(r["total_paise"]),
        "pickupOtp": r["pickup_otp"],
        "deliveryOtp": r["delivery_otp"],
        "acceptedAt": r["accepted_at"],
        "pickedUpAt": r["picked_up_at"],
        "deliveredAt": r["delivered_at"],
        "createdAt": r["created_at"],
        "updatedAt": r["updated_at"],
    }


def _fan_out_parcel_offers(conn: sqlite3.Connection, order_row: sqlite3.Row, now_iso: str) -> int:
    if order_row["provider_id"]:
        return 0
    existing = conn.execute(
        "SELECT COUNT(*) FROM parcel_delivery_offers WHERE parcel_order_id=? AND status='SENT' AND expires_at >= ?",
        (order_row["id"], now_iso),
    ).fetchone()[0]
    if existing > 0:
        return int(existing)
    candidates = conn.execute(
        """SELECT id FROM providers
           WHERE verification_status='APPROVED' AND is_online=1 AND current_status='IDLE'
           AND provider_type='COURIER' AND cash_owed_paise < ?""",
        (config.MAX_CASH_OWED_PAISE,),
    ).fetchall()
    exp_iso = (datetime.now(timezone.utc) + timedelta(seconds=int(config.PARCEL_OFFER_TTL_SECONDS))).strftime("%Y-%m-%dT%H:%M:%SZ")
    sent = 0
    for c in candidates:
        conn.execute(
            """INSERT INTO parcel_delivery_offers
               (id, parcel_order_id, provider_id, status, offered_earnings_paise, expires_at, created_at)
               VALUES (?, ?, ?, 'SENT', ?, ?, ?)""",
            (db.new_id(), order_row["id"], c["id"], int(order_row["driver_earnings_paise"]), exp_iso, now_iso),
        )
        sent += 1
    if sent > 0 and order_row["status"] == "REQUESTED":
        conn.execute(
            "UPDATE parcel_orders SET status='OFFERING_DRIVER', updated_at=? WHERE id=?",
            (now_iso, order_row["id"]),
        )
        log_status(conn, "PARCEL_ORDER", order_row["id"], "REQUESTED", "OFFERING_DRIVER", "SYSTEM")
    return sent


def _sweep_parcel_offers(conn: sqlite3.Connection, now_iso: str) -> None:
    conn.execute(
        "UPDATE parcel_delivery_offers SET status='EXPIRED', responded_at=? WHERE status='SENT' AND expires_at < ?",
        (now_iso, now_iso),
    )
    unassigned = conn.execute(
        """SELECT * FROM parcel_orders
           WHERE status='OFFERING_DRIVER' AND provider_id IS NULL""",
    ).fetchall()
    for po in unassigned:
        live_offers = conn.execute(
            "SELECT COUNT(*) FROM parcel_delivery_offers WHERE parcel_order_id=? AND status='SENT' AND expires_at >= ?",
            (po["id"], now_iso),
        ).fetchone()[0]
        if live_offers == 0:
            sent = _fan_out_parcel_offers(conn, po, now_iso)
            if sent == 0:
                conn.execute(
                    "UPDATE parcel_orders SET status='NO_PROVIDER_AVAILABLE', updated_at=? WHERE id=?",
                    (now_iso, po["id"]),
                )
                log_status(conn, "PARCEL_ORDER", po["id"], "OFFERING_DRIVER", "NO_PROVIDER_AVAILABLE", "SYSTEM")


def _ensure_parcel_ledger_accounts(conn: sqlite3.Connection, provider_id: str) -> None:
    conn.execute(
        "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES ('PLATFORM_REVENUE', 'PLATFORM', 'REVENUE', 'Platform Commission')",
    )
    conn.execute(
        "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES ('GST_9_5_PAYABLE', 'TAX_AUTHORITY', 'LIABILITY', 'Section 9(5) GST Payable')",
    )
    conn.execute(
        "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, 'PROVIDER', 'LIABILITY', 'Provider Earnings Payable')",
        (f"PROVIDER_PAYABLE:{provider_id}",),
    )
    conn.execute(
        "INSERT OR IGNORE INTO ledger_accounts (code, owner_type, account_type, name) VALUES (?, 'PROVIDER', 'ASSET', 'Provider Cash In Hand')",
        (f"PROVIDER_CASH_IN_HAND:{provider_id}",),
    )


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


# Per-IP sliding-window rate limiter for auth endpoints over public tunnels
_AUTH_RATE_BUCKETS: dict[str, list[float]] = {}
_AUTH_RATE_LOCK = threading.Lock()
_AUTH_RATE_LIMIT = 15       # max requests
_AUTH_RATE_WINDOW_S = 60.0  # per 60 seconds


def _client_ip_from_headers(headers: dict) -> str:
    low = {str(k).lower(): str(v) for k, v in (headers or {}).items()}
    for h in ("cf-connecting-ip", "x-real-ip", "x-forwarded-for"):
        val = low.get(h, "").strip()
        if val:
            return val.split(",")[0].strip()
    return "local"


def _is_external_request(headers: dict) -> bool:
    low = {str(k).lower(): str(v) for k, v in (headers or {}).items()}
    return any(
        low.get(h, "").strip()
        for h in ("cf-connecting-ip", "cf-ray", "x-forwarded-for", "x-real-ip", "forwarded", "x-forwarded-host")
    )


def _check_auth_rate_limit(headers: dict) -> bool:
    ip = _client_ip_from_headers(headers)
    if ip == "local":
        return True
    now_m = time.monotonic()
    with _AUTH_RATE_LOCK:
        bucket = _AUTH_RATE_BUCKETS.get(ip, [])
        bucket = [t for t in bucket if now_m - t < _AUTH_RATE_WINDOW_S]
        if len(bucket) >= _AUTH_RATE_LIMIT:
            _AUTH_RATE_BUCKETS[ip] = bucket
            return False
        bucket.append(now_m)
        _AUTH_RATE_BUCKETS[ip] = bucket
    return True


def _handle_request_inner(method: str, path: str, qs: dict, headers: dict, raw_body: bytes, body: dict, reload_info: dict, store: dict):
    conn = db.get_conn()
    try:
        db.ensure_migrations(conn)
        if path == "/favicon.ico":
            return 204, {}
        # Enforce public-tunnel boundary: Admin & server-status endpoints are LOCALHOST-ONLY
        if _is_external_request(headers) and (
            path.startswith("/api/v1/admin/") or path == "/api/v1/server/status"
        ):
            return err("FORBIDDEN", "Admin endpoints are restricted to localhost on the host PC.", 403)
        # Rate-limit login / OTP / signup endpoints against brute-force attacks
        if method == "POST" and path in (
            "/api/v1/auth/login",
            "/api/v1/auth/otp/request",
            "/api/v1/auth/otp/verify",
            "/api/v1/merchant/signup",
        ):
            if not _check_auth_rate_limit(headers):
                return err("RATE_LIMITED", "Too many authentication attempts. Please wait 60 seconds.", 429)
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
            places_cnt = _places_db_count(store)
            map_meta = _gpkg_map_meta(store)
            gpkg_map_on = _gpkg_map_active()
            gpkg_route_on = _gpkg_graph_active()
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
                    "provider": "gpkg+" + provider if gpkg_map_on else provider,
                    "googlePlacesEnabled": google_on,
                    "osmSearchEnabled": osm_on,
                    "osrmRoutingEnabled": _osrm_route_active(),
                    "gpkgMapEnabled": gpkg_map_on,
                    "gpkgRoutingEnabled": gpkg_route_on,
                    "gpkgBounds": map_meta.get("bbox"),
                    "gpkgFeaturesCount": map_meta.get("features_count", 0),
                    "gpkgRoadNodes": map_meta.get("graph_nodes", 0),
                    "gpkgRoadEdges": map_meta.get("graph_edges", 0),
                    "offlinePlacesEnabled": places_cnt > 0,
                    "placesDbCount": places_cnt,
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

        if method == "POST" and path == "/api/v1/merchant/signup":
            username = str(body.get("username") or "").strip().lower()
            password = str(body.get("password") or "")
            outlet_name = str(body.get("outletName") or "").strip()
            if not username or len(password) < 4 or not outlet_name:
                return err("INVALID_SIGNUP", "username, password (4+ chars), and outletName are required", 400)
            if conn.execute("SELECT 1 FROM users WHERE LOWER(username)=?", (username,)).fetchone():
                return err("USERNAME_TAKEN", "Username is already registered", 409)
            now = db.utc_now_iso()
            new_uid = db.new_id()
            owner_name = str(body.get("ownerName") or outlet_name).strip()[:100]
            phone = str(body.get("phone") or username).strip()[:40]
            conn.execute(
                """INSERT INTO users (id, phone_e164, username, password_hash, full_name, role, is_adult_declared, created_at)
                   VALUES (?, ?, ?, ?, ?, 'MERCHANT_OWNER', 1, ?)""",
                (new_uid, phone, username, db.hash_password(password), owner_name, now),
            )
            oid = db.new_id()
            conn.execute(
                """INSERT INTO outlets
                   (id, owner_user_id, name, cuisine, description, address_text, lat, lng, zone_code,
                    fssai_number, fssai_status, is_open, open_time, close_time, default_prep_minutes, packaging_paise, status, created_at, updated_at)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'IMPHAL_CORE', ?, 'PENDING', 1, ?, ?, ?, ?, 'DRAFT', ?, ?)""",
                (
                    oid, new_uid, outlet_name[:120],
                    str(body.get("cuisine") or "").strip()[:80],
                    str(body.get("description") or "").strip()[:400],
                    str(body.get("addressText") or "").strip()[:200],
                    float(body.get("lat", 24.8039)),
                    float(body.get("lng", 93.9377)),
                    str(body.get("fssaiNumber") or "").strip()[:40],
                    str(body.get("openTime") or "09:00").strip()[:10],
                    str(body.get("closeTime") or "21:30").strip()[:10],
                    max(5, min(90, int(body.get("defaultPrepMinutes", 20)))),
                    max(0, int(body.get("packagingPaise", config.FOOD_DEFAULT_PACKAGING_PAISE))),
                    now, now,
                ),
            )
            log_audit(conn, new_uid, "MERCHANT_OWNER", "MERCHANT_SELF_SIGNUP", "OUTLET", oid, {"name": outlet_name})
            safe_user = {k: v for k, v in dict(conn.execute("SELECT * FROM users WHERE id=?", (new_uid,)).fetchone()).items() if k != "password_hash"}
            token = sign_token(new_uid, "MERCHANT_OWNER", phone)
            outlet_out = _row_to_outlet(conn.execute("SELECT * FROM outlets WHERE id=?", (oid,)).fetchone(), conn)
            return ok({"accessToken": token, "user": safe_user, "outlet": outlet_out}, reload_info, 201)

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
            q = (qs.get("q", [""])[0] or "").strip()
            norm_q = _normalize_search_text(q)
            raw_tokens = norm_q.split()
            core_tokens = [t for t in raw_tokens if t not in _SEARCH_QUALIFIERS] or raw_tokens
            phon_tokens = [_phonetic_search_word(t) for t in core_tokens if len(t) >= 2]
            rows = conn.execute("SELECT * FROM landmarks ORDER BY primary_name").fetchall()
            scored_local: list[tuple[float, dict]] = []
            for r in rows:
                alts = json.loads(r["alt_spellings"])
                item = {
                    "id": r["id"],
                    "locality": r["locality"],
                    "primaryName": r["primary_name"],
                    "nameMni": r["name_mni"],
                    "altSpellings": alts,
                    "pickupTip": r["pickup_tip"],
                    "lat": float(r["lat"]),
                    "lng": float(r["lng"]),
                    "category": r["category"],
                    "source": "local",
                    "_priority": 88,
                }
                if not norm_q:
                    scored_local.append((88.0, item))
                else:
                    sc = _score_place_match(item, norm_q, core_tokens, phon_tokens)
                    if sc >= 110.0:
                        scored_local.append((sc, item))
            scored_local.sort(key=lambda pair: -pair[0])
            matches = [{k: v for k, v in item.items() if not k.startswith("_")} for _, item in scored_local]
            top_local_score = scored_local[0][0] if scored_local else 0.0

            offline_osm_used = False
            google_used = False
            osm_used = False
            seen_norm_names = {_normalize_search_text(m["primaryName"]) for m in matches}

            def _merge_external(items: list[dict]) -> bool:
                added = False
                for g in items:
                    gnorm = _normalize_search_text(g["primaryName"])
                    is_dup = gnorm in seen_norm_names and any(
                        straight_distance_m(g["lat"], g["lng"], m["lat"], m["lng"]) <= 350
                        for m in matches
                        if _normalize_search_text(m["primaryName"]) == gnorm
                    )
                    if not is_dup:
                        is_dup = any(
                            straight_distance_m(g["lat"], g["lng"], m["lat"], m["lng"]) <= 50
                            and (gnorm == _normalize_search_text(m["primaryName"]) or g.get("category") == m.get("category"))
                            for m in matches
                        )
                    if not is_dup:
                        matches.append(g)
                        seen_norm_names.add(gnorm)
                        added = True
                return added

            # Offline detailed Manipur OSM database (FTS5 + trigram + phonetic + fuzzy)
            if q and len(norm_q) >= 2:
                offline_items = _search_manipur_places_db(q, limit=28)
                if _merge_external(offline_items):
                    offline_osm_used = True

            # Re-rank merged local + offline OSM results by true relevance
            if norm_q and len(matches) > 1:
                matches.sort(
                    key=lambda m: -_score_place_match(
                        {**m, "_priority": 88 if m.get("source") == "local" else m.get("_priority", 62)},
                        norm_q,
                        core_tokens,
                        phon_tokens,
                    )
                )

            if q and len(q) >= 2 and _google_geo_active():
                if _merge_external(_google_places_search(q, store)):
                    google_used = True
            if (
                q
                and len(norm_q) >= 3
                and (len(matches) < 8 or (top_local_score < 400.0 and not offline_osm_used))
                and _osm_geo_active()
            ):
                photon_items = _photon_search(q, store, conn)
                if _merge_external(photon_items):
                    osm_used = True
                if not photon_items and _merge_external(_osm_nominatim_search(q, store)):
                    osm_used = True

            # Cap payload so mobile/desktop search stays instant even for broad terms
            if norm_q and len(matches) > 35:
                matches = matches[:35]

            places_cnt = _places_db_count(store)
            parts = []
            if google_used:
                parts.append("google")
            if osm_used or offline_osm_used:
                parts.append("osm")
            parts.append("local")
            search_provider = "+".join(parts)
            return ok({
                "landmarks": matches,
                "count": len(matches),
                "provider": search_provider,
                "offlinePlacesEnabled": places_cnt > 0,
                "placesDbCount": places_cnt,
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
                local_osm_rev = _reverse_manipur_places_db(lat, lng, max_dist_m=220)
                if local_osm_rev:
                    provider = "osm"
                    label = local_osm_rev["label"]
                    label_mni = local_osm_rev["labelMni"]
                    locality = local_osm_rev["locality"] or (nearest["locality"] if nearest and nearest_dist and nearest_dist <= 1500 else "")
                    pickup_tip = nearest["pickup_tip"] if nearest and nearest_dist and nearest_dist <= 1500 else ""
                    landmark_id = nearest["id"] if snapped else None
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
                        near_osm = _reverse_manipur_places_db(lat, lng, max_dist_m=1500)
                        if near_osm:
                            provider = "osm"
                            label = f"Near {near_osm['label']} ({near_osm['distanceM']} m)"
                            label_mni = label
                            locality = near_osm["locality"]
                            pickup_tip = ""
                            landmark_id = None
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

        if method == "GET" and path == "/api/v1/locations/route":
            try:
                p_lat = float(qs.get("pickupLat", [None])[0])
                p_lng = float(qs.get("pickupLng", [None])[0])
                d_lat = float(qs.get("dropLat", [None])[0])
                d_lng = float(qs.get("dropLng", [None])[0])
            except (TypeError, ValueError):
                return err(
                    "INVALID_COORDS",
                    "Valid numeric pickupLat, pickupLng, dropLat, and dropLng query params are required",
                    400,
                )
            if not (
                -90.0 <= p_lat <= 90.0
                and -180.0 <= p_lng <= 180.0
                and -90.0 <= d_lat <= 90.0
                and -180.0 <= d_lng <= 180.0
            ):
                return err("INVALID_COORDS", "Coordinates out of range", 400)

            route = get_shortest_road_route(p_lat, p_lng, d_lat, d_lng, store, conn)
            return ok(route, reload_info)

        if method == "GET" and path == "/api/v1/map/features":
            try:
                min_lat = float(qs.get("minLat", [None])[0])
                min_lng = float(qs.get("minLng", [None])[0])
                max_lat = float(qs.get("maxLat", [None])[0])
                max_lng = float(qs.get("maxLng", [None])[0])
                zoom = float(qs.get("zoom", ["13.5"])[0])
            except (TypeError, ValueError):
                return err(
                    "INVALID_BOUNDS",
                    "Valid numeric minLat, minLng, maxLat, maxLng query params are required",
                    400,
                )
            if (
                not (-90.0 <= min_lat <= max_lat <= 90.0)
                or not (-180.0 <= min_lng <= max_lng <= 180.0)
            ):
                return err("INVALID_BOUNDS", "Bounding box out of range", 400)
            # Clamp overly wide requests to stay snappy
            if (max_lat - min_lat) > 3.0 or (max_lng - min_lng) > 3.5:
                c_lat = (min_lat + max_lat) * 0.5
                c_lng = (min_lng + max_lng) * 0.5
                min_lat, max_lat = c_lat - 1.5, c_lat + 1.5
                min_lng, max_lng = c_lng - 1.75, c_lng + 1.75
            features = get_gpkg_map_features(min_lat, min_lng, max_lat, max_lng, zoom, store)
            return ok(features, reload_info)

        # ---- Feature-Flagged Phase 6 Services (Food / Parcel) ----
        if method == "GET" and path == "/api/v1/food/outlets":
            flags = get_flags(conn)
            if not flags.get("food_enabled"):
                return err("FEATURE_DISABLED", "Food ordering is disabled until FSSAI Central License gate passes.", 403)
            rows = conn.execute(
                "SELECT * FROM outlets WHERE status='LIVE' AND fssai_status='APPROVED' ORDER BY is_open DESC, name ASC"
            ).fetchall()
            return ok({"outlets": [_row_to_outlet(r, conn) for r in rows]}, reload_info)

        m = re.fullmatch(r"/api/v1/food/outlets/([^/]+)/menu", path)
        if method == "GET" and m:
            flags = get_flags(conn)
            if not flags.get("food_enabled"):
                return err("FEATURE_DISABLED", "Food ordering is disabled until FSSAI Central License gate passes.", 403)
            oid = m.group(1)
            outlet = conn.execute("SELECT * FROM outlets WHERE id=? AND status='LIVE' AND fssai_status='APPROVED'", (oid,)).fetchone()
            if not outlet:
                return err("OUTLET_NOT_FOUND", "Restaurant not found or not live", 404)
            items = conn.execute(
                "SELECT * FROM menu_items WHERE outlet_id=? ORDER BY category ASC, sort_order ASC, name ASC",
                (oid,),
            ).fetchall()
            return ok({
                "outlet": _row_to_outlet(outlet, conn),
                "items": [_row_to_menu_item(i) for i in items],
            }, reload_info)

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
            route = get_shortest_road_route(p_lat, p_lng, d_lat, d_lng, store, conn)
            dist_m = max(500, route["distanceM"])
            route_eta_min = route["etaMin"] if route["isRoadRoute"] else max(3, int(dist_m / 450))
            raw_mult = float(body.get("multiplier", 1.0))
            flags = get_flags(conn)
            raw_avail_only = body.get("availableOnly", True)
            if isinstance(raw_avail_only, str):
                available_only = raw_avail_only.strip().lower() not in ("0", "false", "no")
            else:
                available_only = bool(raw_avail_only)

            avail_rows = conn.execute(
                """SELECT vehicle_category, COUNT(*) AS cnt
                   FROM providers
                   WHERE verification_status='APPROVED' AND is_online=1 AND current_status='IDLE'
                   AND cash_owed_paise < ?
                   GROUP BY vehicle_category""",
                (config.MAX_CASH_OWED_PAISE,),
            ).fetchall()
            available_counts = {
                r["vehicle_category"]: int(r["cnt"])
                for r in avail_rows
                if not (r["vehicle_category"] == "BIKE" and not flags.get("bike_taxi_enabled"))
            }

            quotes = []
            expires = (datetime.now(timezone.utc) + timedelta(seconds=config.QUOTE_TTL_SECONDS)).strftime("%Y-%m-%dT%H:%M:%SZ")
            for vcat, rinfo in config.VEHICLE_RATES.items():
                if vcat == "BIKE" and not flags.get("bike_taxi_enabled"):
                    continue
                avail_count = available_counts.get(vcat, 0)
                if available_only and avail_count <= 0:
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
                    "etaMin": route_eta_min,
                    "totalPaise": total,
                    "availableCount": avail_count,
                    "breakdown": breakdown,
                    "expiresAt": expires,
                })
            return ok({
                "pickupLabel": p_label,
                "dropLabel": d_label,
                "distanceM": dist_m,
                "straightDistanceM": route["straightDistanceM"],
                "distanceSource": route["provider"],
                "isRoadRoute": route["isRoadRoute"],
                "availableOnly": available_only,
                "availableCounts": available_counts,
                "quotes": quotes,
            }, reload_info)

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

                # Fan out offers to eligible approved online idle drivers of matching vehicle class (below cash cap)
                candidates = conn.execute(
                    """SELECT * FROM providers
                       WHERE verification_status='APPROVED' AND is_online=1 AND current_status='IDLE'
                       AND provider_type='DRIVER' AND vehicle_category=? AND cash_owed_paise < ?""",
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
                if not _is_ops_role() and caller_prov and (caller_prov["provider_type"] or "DRIVER") == "COURIER":
                    conn.execute("ROLLBACK")
                    return err("ROLE_MISMATCH", "Courier accounts cannot accept passenger ride offers", 403)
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
            ptype = str(body.get("providerType") or "DRIVER").upper().strip()
            if ptype not in ("DRIVER", "COURIER"):
                ptype = "DRIVER"
            if not full_name or vcat not in config.VEHICLE_RATES or not plate or not model:
                return err("INVALID_REGISTRATION", "fullName, valid vehicleCategory, plateNumber, and vehicleModel are required", 400)
            u = conn.execute("SELECT phone_e164 FROM users WHERE id=?", (uid,)).fetchone()
            phone = u["phone_e164"] if u else ""
            pid = db.new_id()
            pcode = f"IMP-{'CUR' if ptype == 'COURIER' else 'DRV'}-{secrets.randbelow(9000)+1000}"
            lat = float(body["lat"]) if body.get("lat") is not None else 0.0
            lng = float(body["lng"]) if body.get("lng") is not None else 0.0
            try:
                conn.execute(
                    """INSERT INTO providers
                       (id, user_id, provider_code, full_name, phone_e164, vehicle_category, plate_number, vehicle_model, verification_status, is_online, current_status, lat, lng, zone_code, provider_type)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'PENDING', 0, 'IDLE', ?, ?, 'IMPHAL_CORE', ?)""",
                    (pid, uid, pcode, full_name, phone, vcat, plate, model, lat, lng, ptype),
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
            route = get_shortest_road_route(float(p_lm["lat"]), float(p_lm["lng"]), float(d_lm["lat"]), float(d_lm["lng"]), store, conn)
            dist_m = max(500, route["distanceM"])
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
                        "SELECT id FROM providers WHERE is_online=1 AND current_status='IDLE' AND provider_type='DRIVER' AND vehicle_category=? AND cash_owed_paise < ?",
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
                    "SELECT id, provider_code, full_name, vehicle_category, plate_number, is_online, current_status, cash_owed_paise, lat, lng, last_location_at, provider_type FROM providers WHERE is_online=1 AND current_status='IDLE' AND provider_type='DRIVER' ORDER BY provider_code"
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
            provs = [dict(p) for p in conn.execute("SELECT id, provider_code, full_name, vehicle_category, plate_number, verification_status, is_online, current_status, cash_owed_paise, rating_avg, provider_type FROM providers ORDER BY provider_code").fetchall()]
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

        # ===================================================================
        # Food Delivery: Customer Quote / Order / Tracking
        # ===================================================================
        def _resolve_food_cart(outlet_id: str, raw_items: list) -> tuple[sqlite3.Row | None, list[dict], str | None]:
            outlet = conn.execute("SELECT * FROM outlets WHERE id=? AND status='LIVE' AND fssai_status='APPROVED'", (outlet_id,)).fetchone()
            if not outlet:
                return None, [], "Restaurant not found or not yet verified"
            if not outlet["is_open"]:
                return outlet, [], "Restaurant is currently closed"
            if not isinstance(raw_items, list) or not raw_items:
                return outlet, [], "Cart is empty"
            resolved = []
            for entry in raw_items:
                mid = str(entry.get("menuItemId") or entry.get("id") or "").strip()
                qty = int(entry.get("qty") or 0)
                if not mid or qty <= 0 or qty > 30:
                    return outlet, [], "Invalid item or quantity (1–30)"
                mi = conn.execute("SELECT * FROM menu_items WHERE id=? AND outlet_id=?", (mid, outlet_id)).fetchone()
                if not mi:
                    return outlet, [], f"Menu item not found: {mid}"
                if not mi["in_stock"]:
                    return outlet, [], f"'{mi['name']}' is currently sold out"
                resolved.append({
                    "menuItemId": mi["id"],
                    "name": mi["name"],
                    "qty": qty,
                    "unitPricePaise": int(mi["price_paise"]),
                    "prepMinutes": int(mi["prep_minutes"] or outlet["default_prep_minutes"] or 15),
                    "lineTotalPaise": int(mi["price_paise"]) * qty,
                })
            return outlet, resolved, None

        if method == "POST" and path == "/api/v1/food/quotes":
            flags = get_flags(conn)
            if not flags.get("food_enabled"):
                return err("FEATURE_DISABLED", "Food ordering is disabled", 403)
            oid = str(body.get("outletId") or "").strip()
            outlet, cart, cerr = _resolve_food_cart(oid, body.get("items") or [])
            if cerr or not outlet:
                return err("INVALID_CART", cerr or "Invalid cart", 400)
            d_lat = float(body.get("deliveryLat", 24.8074))
            d_lng = float(body.get("deliveryLng", 93.9410))
            route = get_shortest_road_route(float(outlet["lat"]), float(outlet["lng"]), d_lat, d_lng, store, conn)
            active_prep = conn.execute(
                "SELECT COUNT(*) FROM food_orders WHERE outlet_id=? AND status IN ('ACCEPTED_PREPARING','OFFERING_DRIVER','DRIVER_ASSIGNED')",
                (oid,),
            ).fetchone()[0]
            q = _calculate_food_quote(cart, outlet, max(500, route["distanceM"]), int(active_prep))
            q["distanceM"] = max(500, route["distanceM"])
            q["outletId"] = oid
            q["items"] = cart
            return ok(q, reload_info)

        if method == "POST" and path == "/api/v1/food/orders":
            flags = get_flags(conn)
            if not flags.get("food_enabled"):
                return err("FEATURE_DISABLED", "Food ordering is disabled", 403)
            ikey, req_hash, cached = check_idempotency(conn, headers, uid, path, raw_body)
            if cached:
                return cached
            oid = str(body.get("outletId") or "").strip()
            outlet, cart, cerr = _resolve_food_cart(oid, body.get("items") or [])
            if cerr or not outlet:
                return err("INVALID_CART", cerr or "Invalid cart", 400)
            d_label = str(body.get("deliveryLabel") or "Delivery Pin").strip()[:160]
            d_lat = float(body.get("deliveryLat", 24.8074))
            d_lng = float(body.get("deliveryLng", 93.9410))
            d_note = str(body.get("deliveryNote") or "").strip()[:300]
            payment_mode = str(body.get("paymentMode") or "CASH").upper()
            if payment_mode == "UPI_ONLINE" and not flags.get("upi_online_enabled"):
                return err("UPI_DISABLED", "Online UPI gateway is not enabled yet; use CASH.", 400)
            route = get_shortest_road_route(float(outlet["lat"]), float(outlet["lng"]), d_lat, d_lng, store, conn)
            active_prep = conn.execute(
                "SELECT COUNT(*) FROM food_orders WHERE outlet_id=? AND status IN ('ACCEPTED_PREPARING','OFFERING_DRIVER','DRIVER_ASSIGNED')",
                (oid,),
            ).fetchone()[0]
            q = _calculate_food_quote(cart, outlet, max(500, route["distanceM"]), int(active_prep))
            now = db.utc_now_iso()
            fid = db.new_id()
            ocode = f"MF-{datetime.now(timezone.utc).strftime('%y%m%d')}-{secrets.randbelow(9000)+1000}"
            otp = f"{secrets.randbelow(9000)+1000}"
            conn.execute(
                """INSERT INTO food_orders
                   (id, order_code, customer_id, outlet_id, zone_code, status, delivery_label, delivery_lat, delivery_lng,
                    delivery_note, payment_mode, payment_status, subtotal_paise, packaging_paise, delivery_fee_paise,
                    gst_paise, commission_paise, merchant_net_paise, driver_earnings_paise, total_paise,
                    estimated_prep_min, pickup_otp, created_at, updated_at)
                   VALUES (?, ?, ?, ?, 'IMPHAL_CORE', 'PLACED', ?, ?, ?, ?, ?, 'PENDING', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (
                    fid, ocode, uid, oid, d_label, d_lat, d_lng, d_note, payment_mode,
                    q["subtotalPaise"], q["packagingPaise"], q["deliveryFeePaise"], q["gstPaise"],
                    q["commissionPaise"], q["merchantNetPaise"], q["driverEarningsPaise"], q["totalPaise"],
                    q["estimatedPrepMin"], otp, now, now,
                ),
            )
            for it in cart:
                conn.execute(
                    """INSERT INTO food_order_items
                       (id, food_order_id, menu_item_id, item_name_snapshot, qty, unit_price_paise, prep_minutes_snapshot, line_total_paise)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
                    (db.new_id(), fid, it["menuItemId"], it["name"], it["qty"], it["unitPricePaise"], it["prepMinutes"], it["lineTotalPaise"]),
                )
            log_status(conn, "FOOD_ORDER", fid, None, "PLACED", uid)
            log_audit(conn, uid, role, "FOOD_ORDER_PLACED", "FOOD_ORDER", fid, {"outletId": oid, "totalPaise": q["totalPaise"]})
            order_data = _row_to_food_order(conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone(), conn)
            st_c, resp = ok(order_data, reload_info, 201)
            save_idempotency(conn, ikey, uid, path, req_hash, st_c, resp)
            return st_c, resp

        if method == "GET" and path == "/api/v1/food/orders":
            now = db.utc_now_iso()
            _sweep_and_dispatch_food_orders(conn, now)
            rows = conn.execute(
                "SELECT * FROM food_orders WHERE customer_id=? ORDER BY created_at DESC LIMIT 30",
                (uid,),
            ).fetchall()
            return ok({"orders": [_row_to_food_order(r, conn) for r in rows]}, reload_info)

        m = re.fullmatch(r"/api/v1/food/orders/([^/]+)", path)
        if method == "GET" and m:
            now = db.utc_now_iso()
            _sweep_and_dispatch_food_orders(conn, now)
            r = conn.execute("SELECT * FROM food_orders WHERE id=?", (m.group(1),)).fetchone()
            if not r:
                return err("NOT_FOUND", "Food order not found", 404)
            if r["customer_id"] != uid and not _is_ops_role() and role not in ("MERCHANT_OWNER", "MERCHANT_STAFF"):
                return err("FORBIDDEN", "Not allowed to view this order", 403)
            return ok(_row_to_food_order(r, conn), reload_info)

        m = re.fullmatch(r"/api/v1/food/orders/([^/]+)/cancel", path)
        if method == "POST" and m:
            fid = m.group(1)
            r = conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Food order not found", 404)
            if r["customer_id"] != uid and not _is_ops_role():
                return err("FORBIDDEN", "Only the customer or ops can cancel", 403)
            if r["status"] in ("PICKED_UP", "DELIVERED", "REJECTED", "CANCELLED"):
                return err("INVALID_STATE", f"Cannot cancel order in state {r['status']}", 409)
            now = db.utc_now_iso()
            conn.execute("UPDATE food_orders SET status='CANCELLED', updated_at=? WHERE id=?", (now, fid))
            conn.execute("UPDATE food_delivery_offers SET status='CANCELLED', responded_at=? WHERE food_order_id=? AND status='SENT'", (now, fid))
            log_status(conn, "FOOD_ORDER", fid, r["status"], "CANCELLED", uid)
            return ok(_row_to_food_order(conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone(), conn), reload_info)

        # ===================================================================
        # Merchant / Restaurant Console APIs (Menu + Prep Time + Order Board)
        # ===================================================================
        def _is_merchant_or_admin() -> bool:
            return role in ("MERCHANT_OWNER", "MERCHANT_STAFF", "SUPER_ADMIN", "OPS_AGENT", "ONBOARDING_AGENT")

        def _can_manage_outlet(outlet_row: sqlite3.Row) -> bool:
            return _is_ops_role() or role == "ONBOARDING_AGENT" or outlet_row["owner_user_id"] == uid

        if method == "POST" and path == "/api/v1/merchant/outlets":
            if not _is_merchant_or_admin():
                return err("FORBIDDEN", "Merchant or admin role required", 403)
            name = str(body.get("name") or "").strip()
            if not name:
                return err("INVALID_OUTLET", "Restaurant name is required", 400)
            oid = db.new_id()
            now = db.utc_now_iso()
            fssai = str(body.get("fssaiNumber") or "").strip()
            owner_id = str(body.get("ownerUserId") or uid).strip()
            conn.execute(
                """INSERT INTO outlets
                   (id, owner_user_id, name, cuisine, description, address_text, lat, lng, zone_code,
                    fssai_number, fssai_expires_at, fssai_status, is_open, default_prep_minutes, packaging_paise, status, created_at, updated_at)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'IMPHAL_CORE', ?, ?, 'PENDING', 1, ?, ?, 'DRAFT', ?, ?)""",
                (
                    oid, owner_id, name[:120],
                    str(body.get("cuisine") or "").strip()[:80],
                    str(body.get("description") or "").strip()[:400],
                    str(body.get("addressText") or "").strip()[:200],
                    float(body.get("lat", 24.8074)),
                    float(body.get("lng", 93.9410)),
                    fssai[:40],
                    body.get("fssaiExpiresAt") or None,
                    max(5, min(90, int(body.get("defaultPrepMinutes", 20)))),
                    max(0, int(body.get("packagingPaise", config.FOOD_DEFAULT_PACKAGING_PAISE))),
                    now, now,
                ),
            )
            log_audit(conn, uid, role, "OUTLET_CREATE", "OUTLET", oid, {"name": name, "fssai": fssai})
            return ok(_row_to_outlet(conn.execute("SELECT * FROM outlets WHERE id=?", (oid,)).fetchone(), conn), reload_info, 201)

        if method == "GET" and path == "/api/v1/merchant/outlets":
            if not _is_merchant_or_admin():
                return err("FORBIDDEN", "Merchant or admin role required", 403)
            if _is_ops_role() or role == "ONBOARDING_AGENT":
                rows = conn.execute("SELECT * FROM outlets ORDER BY created_at DESC").fetchall()
            else:
                rows = conn.execute("SELECT * FROM outlets WHERE owner_user_id=? ORDER BY created_at DESC", (uid,)).fetchall()
            return ok({"outlets": [_row_to_outlet(r, conn) for r in rows]}, reload_info)

        m = re.fullmatch(r"/api/v1/merchant/outlets/([^/]+)/status", path)
        if method == "PATCH" and m:
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (m.group(1),)).fetchone()
            if not outlet:
                return err("OUTLET_NOT_FOUND", "Outlet not found", 404)
            if not _can_manage_outlet(outlet):
                return err("FORBIDDEN", "Not allowed to edit this outlet", 403)
            is_open = 1 if body.get("isOpen", bool(outlet["is_open"])) else 0
            open_time = str(body.get("openTime", outlet["open_time"] if "open_time" in outlet.keys() else "09:00") or "09:00").strip()[:10]
            close_time = str(body.get("closeTime", outlet["close_time"] if "close_time" in outlet.keys() else "21:30") or "21:30").strip()[:10]
            def_prep = max(5, min(90, int(body.get("defaultPrepMinutes", outlet["default_prep_minutes"]))))
            pkg = max(0, int(body.get("packagingPaise", outlet["packaging_paise"])))
            now = db.utc_now_iso()
            conn.execute(
                "UPDATE outlets SET is_open=?, open_time=?, close_time=?, default_prep_minutes=?, packaging_paise=?, updated_at=? WHERE id=?",
                (is_open, open_time, close_time, def_prep, pkg, now, outlet["id"]),
            )
            return ok(_row_to_outlet(conn.execute("SELECT * FROM outlets WHERE id=?", (outlet["id"],)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/merchant/outlets/([^/]+)/menu", path)
        if method == "GET" and m:
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (m.group(1),)).fetchone()
            if not outlet:
                return err("OUTLET_NOT_FOUND", "Outlet not found", 404)
            if not _can_manage_outlet(outlet):
                return err("FORBIDDEN", "Not allowed to view this outlet menu", 403)
            items = conn.execute("SELECT * FROM menu_items WHERE outlet_id=? ORDER BY category ASC, sort_order ASC, name ASC", (outlet["id"],)).fetchall()
            return ok({"outlet": _row_to_outlet(outlet, conn), "items": [_row_to_menu_item(i) for i in items]}, reload_info)

        m = re.fullmatch(r"/api/v1/merchant/outlets/([^/]+)/items", path)
        if method == "POST" and m:
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (m.group(1),)).fetchone()
            if not outlet:
                return err("OUTLET_NOT_FOUND", "Outlet not found", 404)
            if not _can_manage_outlet(outlet):
                return err("FORBIDDEN", "Not allowed to edit this menu", 403)
            name = str(body.get("name") or "").strip()
            price_paise = body.get("pricePaise")
            if price_paise is None and body.get("priceRs") is not None:
                price_paise = int(round(float(body.get("priceRs")) * 100))
            if not name or price_paise is None or int(price_paise) <= 0:
                return err("INVALID_ITEM", "name and positive pricePaise/priceRs are required", 400)
            prep_min = max(5, min(120, int(body.get("prepMinutes", outlet["default_prep_minutes"] or 15))))
            mid = db.new_id()
            now = db.utc_now_iso()
            conn.execute(
                """INSERT INTO menu_items
                   (id, outlet_id, category, name, description, price_paise, is_veg, in_stock, prep_minutes, sort_order, created_at, updated_at)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (
                    mid, outlet["id"],
                    str(body.get("category") or "Main Course").strip()[:60],
                    name[:120],
                    str(body.get("description") or "").strip()[:300],
                    int(price_paise),
                    1 if body.get("isVeg", False) else 0,
                    1 if body.get("inStock", True) else 0,
                    prep_min,
                    int(body.get("sortOrder", 0)),
                    now, now,
                ),
            )
            return ok(_row_to_menu_item(conn.execute("SELECT * FROM menu_items WHERE id=?", (mid,)).fetchone()), reload_info, 201)

        m = re.fullmatch(r"/api/v1/merchant/outlets/([^/]+)/items/bulk", path)
        if method == "POST" and m:
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (m.group(1),)).fetchone()
            if not outlet:
                return err("OUTLET_NOT_FOUND", "Outlet not found", 404)
            if not _can_manage_outlet(outlet):
                return err("FORBIDDEN", "Not allowed to upload menu", 403)
            raw_csv = body.get("csv")
            items_in = body.get("items") or []
            parsed_rows: list[dict] = []
            errors_out: list[str] = []
            if raw_csv and isinstance(raw_csv, str):
                reader = csv.DictReader(io.StringIO(raw_csv.strip()))
                for idx, row in enumerate(reader, start=2):
                    norm = {(k or "").strip().lower(): (v or "").strip() for k, v in row.items()}
                    nm = norm.get("name", "")
                    pr_str = norm.get("price_rs") or norm.get("price") or norm.get("price_inr") or ""
                    pp_str = norm.get("price_paise") or ""
                    if not nm or (not pr_str and not pp_str):
                        errors_out.append(f"Row {idx}: missing name or price")
                        continue
                    try:
                        price_p = int(pp_str) if pp_str else int(round(float(pr_str) * 100))
                        prep_m = int(norm.get("prep_minutes") or norm.get("prep_min") or outlet["default_prep_minutes"] or 15)
                    except ValueError:
                        errors_out.append(f"Row {idx}: invalid numeric price/prep_minutes")
                        continue
                    is_v_str = (norm.get("is_veg") or norm.get("veg") or "false").lower()
                    parsed_rows.append({
                        "name": nm,
                        "category": norm.get("category") or "Main Course",
                        "description": norm.get("description") or "",
                        "pricePaise": price_p,
                        "prepMinutes": max(5, min(120, prep_m)),
                        "isVeg": is_v_str in ("1", "true", "yes", "veg"),
                    })
            elif isinstance(items_in, list):
                for idx, row in enumerate(items_in, start=1):
                    nm = str(row.get("name") or "").strip()
                    pp = row.get("pricePaise")
                    if pp is None and row.get("priceRs") is not None:
                        pp = int(round(float(row["priceRs"]) * 100))
                    if not nm or pp is None or int(pp) <= 0:
                        errors_out.append(f"Item {idx}: invalid name or price")
                        continue
                    parsed_rows.append({
                        "name": nm,
                        "category": str(row.get("category") or "Main Course").strip(),
                        "description": str(row.get("description") or "").strip(),
                        "pricePaise": int(pp),
                        "prepMinutes": max(5, min(120, int(row.get("prepMinutes", outlet["default_prep_minutes"] or 15)))),
                        "isVeg": bool(row.get("isVeg", False)),
                    })
            now = db.utc_now_iso()
            created_items = []
            for idx, item in enumerate(parsed_rows):
                mid = db.new_id()
                conn.execute(
                    """INSERT INTO menu_items
                       (id, outlet_id, category, name, description, price_paise, is_veg, in_stock, prep_minutes, sort_order, created_at, updated_at)
                       VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?)""",
                    (mid, outlet["id"], item["category"][:60], item["name"][:120], item["description"][:300],
                     item["pricePaise"], 1 if item["isVeg"] else 0, item["prepMinutes"], idx, now, now),
                )
                created_items.append(mid)
            return ok({"imported": len(created_items), "errors": errors_out, "itemIds": created_items}, reload_info, 201)

        m = re.fullmatch(r"/api/v1/merchant/outlets/([^/]+)/items/([^/]+)/stock", path)
        if method == "POST" and m:
            oid, mid = m.group(1), m.group(2)
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (oid,)).fetchone()
            if not outlet or not _can_manage_outlet(outlet):
                return err("FORBIDDEN", "Not allowed to edit this item", 403)
            mi = conn.execute("SELECT * FROM menu_items WHERE id=? AND outlet_id=?", (mid, oid)).fetchone()
            if not mi:
                return err("NOT_FOUND", "Menu item not found", 404)
            in_stock = 1 if body.get("inStock", bool(mi["in_stock"])) else 0
            prep_min = max(5, min(120, int(body.get("prepMinutes", mi["prep_minutes"]))))
            price_p = int(body.get("pricePaise", mi["price_paise"]))
            conn.execute(
                "UPDATE menu_items SET in_stock=?, prep_minutes=?, price_paise=?, updated_at=? WHERE id=?",
                (in_stock, prep_min, price_p, db.utc_now_iso(), mid),
            )
            return ok(_row_to_menu_item(conn.execute("SELECT * FROM menu_items WHERE id=?", (mid,)).fetchone()), reload_info)

        m = re.fullmatch(r"/api/v1/merchant/outlets/([^/]+)/items/([^/]+)", path)
        if method == "DELETE" and m:
            oid, mid = m.group(1), m.group(2)
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (oid,)).fetchone()
            if not outlet or not _can_manage_outlet(outlet):
                return err("FORBIDDEN", "Not allowed to delete this item", 403)
            conn.execute("DELETE FROM menu_items WHERE id=? AND outlet_id=?", (mid, oid))
            return ok({"deleted": True, "itemId": mid}, reload_info)

        if method == "GET" and path == "/api/v1/merchant/orders":
            if not _is_merchant_or_admin():
                return err("FORBIDDEN", "Merchant or admin role required", 403)
            now = db.utc_now_iso()
            _sweep_and_dispatch_food_orders(conn, now)
            oid_filter = (qs.get("outletId", [None])[0] or "").strip()
            if _is_ops_role() or role == "ONBOARDING_AGENT":
                if oid_filter:
                    rows = conn.execute("SELECT * FROM food_orders WHERE outlet_id=? ORDER BY created_at DESC LIMIT 50", (oid_filter,)).fetchall()
                else:
                    rows = conn.execute("SELECT * FROM food_orders ORDER BY created_at DESC LIMIT 50").fetchall()
            else:
                my_outlets = [r["id"] for r in conn.execute("SELECT id FROM outlets WHERE owner_user_id=?", (uid,)).fetchall()]
                if not my_outlets:
                    return ok({"orders": []}, reload_info)
                placeholders = ",".join("?" for _ in my_outlets)
                rows = conn.execute(f"SELECT * FROM food_orders WHERE outlet_id IN ({placeholders}) ORDER BY created_at DESC LIMIT 50", tuple(my_outlets)).fetchall()
            return ok({"orders": [_row_to_food_order(r, conn) for r in rows]}, reload_info)

        m = re.fullmatch(r"/api/v1/merchant/orders/([^/]+)/accept", path)
        if method == "POST" and m:
            fid = m.group(1)
            r = conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Food order not found", 404)
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (r["outlet_id"],)).fetchone()
            if not outlet or not _can_manage_outlet(outlet):
                return err("FORBIDDEN", "Not allowed to accept this order", 403)
            if r["status"] != "PLACED":
                return err("INVALID_STATE", f"Order is already {r['status']}", 409)
            prep_min = max(5, min(120, int(body.get("prepMinutes", r["estimated_prep_min"] or 20))))
            travel_min = _estimate_driver_to_outlet_min(conn, float(outlet["lat"]), float(outlet["lng"]))
            buffer_min = int(getattr(config, "FOOD_DISPATCH_BUFFER_MIN", 2))
            dispatch_delay = max(0, prep_min - travel_min - buffer_min)
            now = db.utc_now_iso()
            promised_at = _iso_after_minutes(prep_min)
            dispatch_at = _iso_after_minutes(dispatch_delay)
            conn.execute(
                """UPDATE food_orders
                   SET status='ACCEPTED_PREPARING', confirmed_prep_min=?, promised_prep_at=?,
                       dispatch_after_at=?, accepted_at=?, updated_at=?
                   WHERE id=?""",
                (prep_min, promised_at, dispatch_at, now, now, fid),
            )
            log_status(conn, "FOOD_ORDER", fid, "PLACED", "ACCEPTED_PREPARING", uid)
            log_audit(conn, uid, role, "FOOD_ORDER_ACCEPT", "FOOD_ORDER", fid, {"prepMin": prep_min, "dispatchDelayMin": dispatch_delay})
            _sweep_and_dispatch_food_orders(conn, now)
            return ok(_row_to_food_order(conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/merchant/orders/([^/]+)/reject", path)
        if method == "POST" and m:
            fid = m.group(1)
            r = conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Food order not found", 404)
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (r["outlet_id"],)).fetchone()
            if not outlet or not _can_manage_outlet(outlet):
                return err("FORBIDDEN", "Not allowed to reject this order", 403)
            if r["status"] != "PLACED":
                return err("INVALID_STATE", f"Cannot reject order in state {r['status']}", 409)
            now = db.utc_now_iso()
            reason = str(body.get("reason") or body.get("reasonCode") or "OUT_OF_STOCK").strip()[:160]
            conn.execute(
                "UPDATE food_orders SET status='REJECTED', reject_reason=?, updated_at=? WHERE id=?",
                (reason, now, fid),
            )
            log_status(conn, "FOOD_ORDER", fid, "PLACED", "REJECTED", uid)
            return ok(_row_to_food_order(conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/merchant/orders/([^/]+)/ready", path)
        if method == "POST" and m:
            fid = m.group(1)
            r = conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Food order not found", 404)
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (r["outlet_id"],)).fetchone()
            if not outlet or not _can_manage_outlet(outlet):
                return err("FORBIDDEN", "Not allowed to update this order", 403)
            if r["status"] not in ("ACCEPTED_PREPARING", "OFFERING_DRIVER", "DRIVER_ASSIGNED"):
                return err("INVALID_STATE", f"Order cannot be marked ready from {r['status']}", 409)
            now = db.utc_now_iso()
            next_status = "READY_FOR_PICKUP" if r["provider_id"] else r["status"]
            conn.execute(
                "UPDATE food_orders SET status=?, ready_at=?, dispatch_after_at=?, updated_at=? WHERE id=?",
                (next_status, now, now, now, fid),
            )
            log_status(conn, "FOOD_ORDER", fid, r["status"], next_status, uid)
            if not r["provider_id"]:
                _sweep_and_dispatch_food_orders(conn, now)
            return ok(_row_to_food_order(conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone(), conn), reload_info)

        # ---- Admin FSSAI Verification Gate ----
        m = re.fullmatch(r"/api/v1/admin/outlets/([^/]+)/verify-fssai", path)
        if method == "POST" and m:
            if role not in ("SUPER_ADMIN", "OPS_AGENT", "ONBOARDING_AGENT"):
                return err("FORBIDDEN", "Admin/onboarding role required", 403)
            outlet = conn.execute("SELECT * FROM outlets WHERE id=?", (m.group(1),)).fetchone()
            if not outlet:
                return err("OUTLET_NOT_FOUND", "Outlet not found", 404)
            approved = bool(body.get("approved", True))
            now = db.utc_now_iso()
            fssai_status = "APPROVED" if approved else "REJECTED"
            outlet_status = "LIVE" if approved else "SUSPENDED"
            conn.execute(
                "UPDATE outlets SET fssai_status=?, status=?, updated_at=? WHERE id=?",
                (fssai_status, outlet_status, now, outlet["id"]),
            )
            log_audit(conn, uid, role, f"OUTLET_FSSAI_{fssai_status}", "OUTLET", outlet["id"])
            return ok(_row_to_outlet(conn.execute("SELECT * FROM outlets WHERE id=?", (outlet["id"],)).fetchone(), conn), reload_info)

        # ===================================================================
        # Provider / Driver Food Delivery Offers & Active Food Jobs
        # ===================================================================
        if method == "GET" and path == "/api/v1/providers/food-offers":
            prov = _caller_provider_row()
            if not prov and not _is_ops_role():
                return err("PROVIDER_NOT_FOUND", "No provider profile linked to this account", 404)
            now = db.utc_now_iso()
            _sweep_and_dispatch_food_orders(conn, now)
            pid = prov["id"] if prov else (qs.get("providerId", [None])[0] or "")
            rows = conn.execute(
                """SELECT fdo.id AS offer_id, fdo.status AS offer_status, fdo.offered_earnings_paise, fdo.expires_at,
                          fo.id AS order_id, fo.order_code, fo.status AS order_status, fo.delivery_label,
                          fo.delivery_lat, fo.delivery_lng, fo.promised_prep_at, fo.total_paise, fo.payment_mode,
                          o.name AS outlet_name, o.address_text AS outlet_address, o.lat AS outlet_lat, o.lng AS outlet_lng
                   FROM food_delivery_offers fdo
                   JOIN food_orders fo ON fo.id = fdo.food_order_id
                   JOIN outlets o ON o.id = fo.outlet_id
                   WHERE fdo.provider_id=? AND fdo.status='SENT' AND fo.provider_id IS NULL
                   ORDER BY fdo.created_at DESC""",
                (pid,),
            ).fetchall()
            upcoming_prep = conn.execute(
                "SELECT COUNT(*) FROM food_orders WHERE status='ACCEPTED_PREPARING' AND provider_id IS NULL"
            ).fetchone()[0]
            offers_out = [
                {
                    "id": r["offer_id"],
                    "foodOrderId": r["order_id"],
                    "orderCode": r["order_code"],
                    "outletName": r["outlet_name"],
                    "outletAddress": r["outlet_address"] or "",
                    "outletLat": float(r["outlet_lat"]),
                    "outletLng": float(r["outlet_lng"]),
                    "deliveryLabel": r["delivery_label"],
                    "deliveryLat": float(r["delivery_lat"]),
                    "deliveryLng": float(r["delivery_lng"]),
                    "offeredEarningsPaise": int(r["offered_earnings_paise"]),
                    "totalPaise": int(r["total_paise"]),
                    "paymentMode": r["payment_mode"],
                    "orderStatus": r["order_status"],
                    "promisedPrepAt": r["promised_prep_at"],
                    "expiresAt": r["expires_at"],
                }
                for r in rows
            ]
            return ok({"offers": offers_out, "upcomingPreparingCount": int(upcoming_prep)}, reload_info)

        m = re.fullmatch(r"/api/v1/providers/food-offers/([^/]+)/accept", path)
        if method == "POST" and m:
            offer_id = m.group(1)
            prov = _caller_provider_row()
            if not prov:
                return err("PROVIDER_NOT_FOUND", "Provider profile required", 404)
            now = db.utc_now_iso()
            conn.execute("BEGIN IMMEDIATE")
            try:
                offer = conn.execute("SELECT * FROM food_delivery_offers WHERE id=?", (offer_id,)).fetchone()
                if not offer:
                    conn.execute("ROLLBACK")
                    return err("OFFER_NOT_FOUND", "Food offer not found", 404)
                if offer["provider_id"] != prov["id"]:
                    conn.execute("ROLLBACK")
                    return err("FORBIDDEN", "Offer belongs to another driver", 403)
                if (prov["provider_type"] or "DRIVER") == "COURIER":
                    conn.execute("ROLLBACK")
                    return err("ROLE_MISMATCH", "Courier accounts cannot accept food delivery offers", 403)
                if offer["status"] != "SENT":
                    conn.execute("ROLLBACK")
                    return err("OFFER_UNAVAILABLE", f"Offer is already {offer['status']}", 409)
                order = conn.execute("SELECT * FROM food_orders WHERE id=?", (offer["food_order_id"],)).fetchone()
                if not order or order["provider_id"] is not None:
                    conn.execute("ROLLBACK")
                    return err("ALREADY_ASSIGNED", "Another driver already accepted this delivery", 409)
                next_st = "READY_FOR_PICKUP" if order["ready_at"] else "DRIVER_ASSIGNED"
                upd = conn.execute(
                    "UPDATE food_orders SET provider_id=?, status=?, updated_at=? WHERE id=? AND provider_id IS NULL",
                    (prov["id"], next_st, now, order["id"]),
                )
                if upd.rowcount != 1:
                    conn.execute("ROLLBACK")
                    return err("ALREADY_ASSIGNED", "Another driver already accepted this delivery", 409)
                conn.execute("UPDATE food_delivery_offers SET status='ACCEPTED', responded_at=? WHERE id=?", (now, offer_id))
                conn.execute(
                    "UPDATE food_delivery_offers SET status='CANCELLED', responded_at=? WHERE food_order_id=? AND id!=? AND status='SENT'",
                    (now, order["id"], offer_id),
                )
                conn.execute("UPDATE providers SET current_status='ON_TRIP' WHERE id=?", (prov["id"],))
                log_status(conn, "FOOD_ORDER", order["id"], order["status"], next_st, uid)
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
            return ok(_row_to_food_order(conn.execute("SELECT * FROM food_orders WHERE id=?", (offer["food_order_id"],)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/providers/food-offers/([^/]+)/decline", path)
        if method == "POST" and m:
            prov = _caller_provider_row()
            offer = conn.execute("SELECT * FROM food_delivery_offers WHERE id=?", (m.group(1),)).fetchone()
            if not offer:
                return err("OFFER_NOT_FOUND", "Offer not found", 404)
            if not _is_ops_role() and (not prov or offer["provider_id"] != prov["id"]):
                return err("FORBIDDEN", "Offer belongs to another driver", 403)
            if offer["status"] == "SENT":
                conn.execute("UPDATE food_delivery_offers SET status='DECLINED', responded_at=? WHERE id=?", (db.utc_now_iso(), offer["id"]))
            return ok({"offerId": offer["id"], "status": "DECLINED"}, reload_info)

        if method == "GET" and path == "/api/v1/providers/food-jobs/active":
            prov = _caller_provider_row()
            if not prov:
                return ok({"activeJob": None}, reload_info)
            r = conn.execute(
                """SELECT * FROM food_orders
                   WHERE provider_id=? AND status IN ('DRIVER_ASSIGNED','READY_FOR_PICKUP','PICKED_UP')
                   ORDER BY updated_at DESC LIMIT 1""",
                (prov["id"],),
            ).fetchone()
            return ok({"activeJob": _row_to_food_order(r, conn) if r else None}, reload_info)

        m = re.fullmatch(r"/api/v1/providers/food-jobs/([^/]+)/pickup", path)
        if method == "POST" and m:
            fid = m.group(1)
            prov = _caller_provider_row()
            r = conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Food order not found", 404)
            if not _is_ops_role() and (not prov or r["provider_id"] != prov["id"]):
                return err("FORBIDDEN", "Only the assigned driver can pick up", 403)
            if r["status"] not in ("DRIVER_ASSIGNED", "READY_FOR_PICKUP"):
                return err("INVALID_STATE", f"Cannot pick up order in state {r['status']}", 409)
            otp_in = str(body.get("otp") or "").strip()
            if otp_in != r["pickup_otp"]:
                return err("INVALID_OTP", "Pickup OTP does not match the restaurant order code.", 400)
            now = db.utc_now_iso()
            conn.execute("UPDATE food_orders SET status='PICKED_UP', picked_up_at=?, updated_at=? WHERE id=?", (now, now, fid))
            log_status(conn, "FOOD_ORDER", fid, r["status"], "PICKED_UP", uid)
            return ok(_row_to_food_order(conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/providers/food-jobs/([^/]+)/deliver", path)
        if method == "POST" and m:
            fid = m.group(1)
            prov = _caller_provider_row()
            r = conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Food order not found", 404)
            if not _is_ops_role() and (not prov or r["provider_id"] != prov["id"]):
                return err("FORBIDDEN", "Only the assigned driver can complete delivery", 403)
            if r["status"] != "PICKED_UP":
                return err("INVALID_STATE", "Verify pickup OTP before marking delivered.", 409)
            outlet = conn.execute("SELECT name FROM outlets WHERE id=?", (r["outlet_id"],)).fetchone()
            now = db.utc_now_iso()
            jid = db.new_id()
            _ensure_food_ledger_accounts(conn, r["outlet_id"], outlet["name"] if outlet else "Restaurant", r["provider_id"])
            total_p = int(r["total_paise"])
            driver_p = int(r["driver_earnings_paise"])
            merchant_p = int(r["merchant_net_paise"])
            comm_p = int(r["commission_paise"])
            gst_p = int(r["gst_paise"])
            # Ensure exact DR == CR balance
            cr_sum = driver_p + merchant_p + comm_p + gst_p
            if cr_sum != total_p:
                comm_p += (total_p - cr_sum)
            entries = [
                (f"PROVIDER_CASH_IN_HAND:{r['provider_id']}", "DR", total_p, "CASH_COLLECTED"),
                (f"MERCHANT_PAYABLE:{r['outlet_id']}", "CR", merchant_p, "MERCHANT_NET"),
                (f"PROVIDER_PAYABLE:{r['provider_id']}", "CR", driver_p, "DELIVERY_EARNINGS"),
                ("PLATFORM_REVENUE", "CR", comm_p, "FOOD_COMMISSION"),
                ("GST_9_5_PAYABLE", "CR", gst_p, "GST_9_5"),
            ]
            for acct, direction, amt, etype in entries:
                if amt > 0:
                    conn.execute(
                        """INSERT INTO ledger_entries
                           (id, journal_id, account_code, direction, amount_paise, entry_type, booking_id, memo, created_by, created_at)
                           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                        (db.new_id(), jid, acct, direction, amt, etype, fid, f"Food order {r['order_code']}", uid, now),
                    )
            conn.execute(
                "UPDATE food_orders SET status='DELIVERED', payment_status='CASH_COLLECTED', delivered_at=?, updated_at=? WHERE id=?",
                (now, now, fid),
            )
            owed_delta = max(0, total_p - driver_p)
            conn.execute(
                "UPDATE providers SET current_status='IDLE', cash_owed_paise = cash_owed_paise + ? WHERE id=?",
                (owed_delta, r["provider_id"]),
            )
            log_status(conn, "FOOD_ORDER", fid, "PICKED_UP", "DELIVERED", uid)
            log_audit(conn, uid, role, "FOOD_ORDER_DELIVERED", "FOOD_ORDER", fid, {"totalPaise": total_p})
            return ok(_row_to_food_order(conn.execute("SELECT * FROM food_orders WHERE id=?", (fid,)).fetchone(), conn), reload_info)

        # ===================================================================
        # Parcel / Courier Delivery APIs (Customer + Courier + Admin)
        # ===================================================================
        if method == "POST" and path == "/api/v1/parcels/quotes":
            flags = get_flags(conn)
            if not flags.get("parcel_enabled"):
                return err("FEATURE_DISABLED", "Parcel delivery is currently disabled.", 403)
            p_lat = float(body.get("pickupLat", 24.8074))
            p_lng = float(body.get("pickupLng", 93.9410))
            d_lat = float(body.get("dropLat", 24.8039))
            d_lng = float(body.get("dropLng", 93.9377))
            route = get_shortest_road_route(p_lat, p_lng, d_lat, d_lng, store, conn)
            dist_m = max(500, int(route["distanceM"]))
            avail = conn.execute(
                """SELECT COUNT(*) FROM providers
                   WHERE verification_status='APPROVED' AND is_online=1 AND current_status='IDLE'
                   AND provider_type='COURIER' AND cash_owed_paise < ?""",
                (config.MAX_CASH_OWED_PAISE,),
            ).fetchone()[0]
            quotes = [_calculate_parcel_quote(code, dist_m) for code in ("SMALL", "MEDIUM", "LARGE")]
            return ok({"distanceM": dist_m, "availableDrivers": int(avail), "availableCouriers": int(avail), "quotes": quotes}, reload_info)

        if method == "POST" and path == "/api/v1/parcels/orders":
            flags = get_flags(conn)
            if not flags.get("parcel_enabled"):
                return err("FEATURE_DISABLED", "Parcel delivery is currently disabled.", 403)
            ikey, req_hash, cached = check_idempotency(conn, headers, uid, path, raw_body)
            if cached:
                return cached
            pickup_label = str(body.get("pickupLabel") or "").strip()[:160]
            drop_label = str(body.get("dropLabel") or "").strip()[:160]
            if not pickup_label or not drop_label:
                return err("INVALID_ADDRESS", "Pickup and drop-off addresses are required.", 400)
            p_lat = float(body.get("pickupLat", 24.8074))
            p_lng = float(body.get("pickupLng", 93.9410))
            d_lat = float(body.get("dropLat", 24.8039))
            d_lng = float(body.get("dropLng", 93.9377))
            sender_name = str(body.get("senderName") or "").strip()[:80]
            sender_phone = str(body.get("senderPhone") or "").strip()[:24]
            pickup_note = str(body.get("pickupNote") or "").strip()[:240]
            recipient_name = str(body.get("recipientName") or "").strip()[:80]
            recipient_phone = str(body.get("recipientPhone") or "").strip()[:24]
            drop_note = str(body.get("dropNote") or "").strip()[:240]
            if not recipient_name or not recipient_phone:
                return err("INVALID_RECIPIENT", "Recipient name and phone number are required.", 400)
            pkg_size = str(body.get("packageSize") or "SMALL").upper()
            if pkg_size not in config.PARCEL_SIZE_TIERS:
                return err("INVALID_SIZE", "Package size must be SMALL, MEDIUM, or LARGE.", 400)
            pkg_desc = str(body.get("packageDesc") or "General parcel").strip()[:200]
            try:
                weight_kg = max(0.1, min(float(config.PARCEL_SIZE_TIERS[pkg_size]["maxWeightKg"]), float(body.get("weightKg", 1.0))))
            except (TypeError, ValueError):
                weight_kg = 1.0
            payment_mode = str(body.get("paymentMode") or "CASH").upper()
            if payment_mode == "UPI_ONLINE" and not flags.get("upi_online_enabled"):
                return err("UPI_DISABLED", "Online UPI gateway is not enabled yet; use CASH.", 400)
            route = get_shortest_road_route(p_lat, p_lng, d_lat, d_lng, store, conn)
            q = _calculate_parcel_quote(pkg_size, max(500, int(route["distanceM"])))
            now = db.utc_now_iso()
            pid_order = db.new_id()
            code = f"PCL-{secrets.randbelow(9000) + 1000}"
            pickup_otp = f"{secrets.randbelow(9000) + 1000}"
            delivery_otp = f"{secrets.randbelow(9000) + 1000}"
            conn.execute(
                """INSERT INTO parcel_orders
                   (id, order_code, customer_id, provider_id, zone_code, status,
                    pickup_label, pickup_lat, pickup_lng, sender_name, sender_phone, pickup_note,
                    drop_label, drop_lat, drop_lng, recipient_name, recipient_phone, drop_note,
                    package_size, package_desc, weight_kg, distance_m, payment_mode, payment_status,
                    base_paise, distance_paise, subtotal_paise, gst_paise, commission_paise, driver_earnings_paise, total_paise,
                    pickup_otp, delivery_otp, created_at, updated_at)
                   VALUES (?, ?, ?, NULL, 'IMPHAL_CORE', 'REQUESTED',
                           ?, ?, ?, ?, ?, ?,
                           ?, ?, ?, ?, ?, ?,
                           ?, ?, ?, ?, ?, 'PENDING',
                           ?, ?, ?, ?, ?, ?, ?,
                           ?, ?, ?, ?)""",
                (
                    pid_order, code, uid,
                    pickup_label, p_lat, p_lng, sender_name, sender_phone, pickup_note,
                    drop_label, d_lat, d_lng, recipient_name, recipient_phone, drop_note,
                    pkg_size, pkg_desc, weight_kg, q["distanceM"], payment_mode,
                    q["basePaise"], q["distancePaise"], q["subtotalPaise"], q["gstPaise"], q["commissionPaise"], q["driverEarningsPaise"], q["totalPaise"],
                    pickup_otp, delivery_otp, now, now,
                ),
            )
            log_status(conn, "PARCEL_ORDER", pid_order, None, "REQUESTED", uid)
            po_row = conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone()
            offers_sent = _fan_out_parcel_offers(conn, po_row, now)
            res_data = _row_to_parcel_order(conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone(), conn)
            res_data["offersSent"] = offers_sent
            log_audit(conn, uid, role, "PARCEL_ORDER_PLACED", "PARCEL_ORDER", pid_order, {"packageSize": pkg_size, "totalPaise": q["totalPaise"]})
            st_c, resp = ok(res_data, reload_info, 201)
            save_idempotency(conn, ikey, uid, path, req_hash, st_c, resp)
            return st_c, resp

        if method == "GET" and path == "/api/v1/parcels/orders":
            now = db.utc_now_iso()
            _sweep_parcel_offers(conn, now)
            rows = conn.execute(
                "SELECT * FROM parcel_orders WHERE customer_id=? ORDER BY created_at DESC LIMIT 30",
                (uid,),
            ).fetchall()
            return ok({"orders": [_row_to_parcel_order(r, conn) for r in rows]}, reload_info)

        m = re.fullmatch(r"/api/v1/parcels/orders/([^/]+)", path)
        if method == "GET" and m:
            now = db.utc_now_iso()
            _sweep_parcel_offers(conn, now)
            r = conn.execute("SELECT * FROM parcel_orders WHERE id=?", (m.group(1),)).fetchone()
            if not r:
                return err("NOT_FOUND", "Parcel order not found", 404)
            prov = _caller_provider_row()
            if r["customer_id"] != uid and not _is_ops_role() and (not prov or r["provider_id"] != prov["id"]):
                return err("FORBIDDEN", "Not allowed to view this parcel", 403)
            return ok(_row_to_parcel_order(r, conn), reload_info)

        m = re.fullmatch(r"/api/v1/parcels/orders/([^/]+)/cancel", path)
        if method == "POST" and m:
            pid_order = m.group(1)
            r = conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Parcel order not found", 404)
            if r["customer_id"] != uid and not _is_ops_role():
                return err("FORBIDDEN", "Only the sender or ops can cancel", 403)
            if r["status"] in ("PICKED_UP", "DELIVERED", "CANCELLED"):
                return err("INVALID_STATE", f"Cannot cancel parcel in state {r['status']}", 409)
            now = db.utc_now_iso()
            conn.execute("UPDATE parcel_orders SET status='CANCELLED', updated_at=? WHERE id=?", (now, pid_order))
            conn.execute("UPDATE parcel_delivery_offers SET status='CANCELLED', responded_at=? WHERE parcel_order_id=? AND status='SENT'", (now, pid_order))
            if r["provider_id"]:
                conn.execute("UPDATE providers SET current_status='IDLE' WHERE id=?", (r["provider_id"],))
            log_status(conn, "PARCEL_ORDER", pid_order, r["status"], "CANCELLED", uid)
            return ok(_row_to_parcel_order(conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone(), conn), reload_info)

        # ---- Provider / Courier Parcel Offers & Active Parcel Jobs ----
        if method == "GET" and path == "/api/v1/providers/parcel-offers":
            prov = _caller_provider_row()
            if not prov and not _is_ops_role():
                return err("PROVIDER_NOT_FOUND", "No provider profile linked to this account", 404)
            now = db.utc_now_iso()
            _sweep_parcel_offers(conn, now)
            pid = prov["id"] if prov else (qs.get("providerId", [None])[0] or "")
            rows = conn.execute(
                """SELECT pdo.id AS offer_id, pdo.offered_earnings_paise, pdo.expires_at,
                          po.id AS order_id, po.order_code, po.status AS order_status,
                          po.pickup_label, po.pickup_lat, po.pickup_lng,
                          po.drop_label, po.drop_lat, po.drop_lng,
                          po.package_size, po.package_desc, po.weight_kg, po.distance_m,
                          po.total_paise, po.payment_mode, po.sender_name, po.recipient_name
                   FROM parcel_delivery_offers pdo
                   JOIN parcel_orders po ON po.id = pdo.parcel_order_id
                   WHERE pdo.provider_id=? AND pdo.status='SENT' AND po.provider_id IS NULL
                   ORDER BY pdo.created_at DESC""",
                (pid,),
            ).fetchall()
            offers_out = [
                {
                    "id": r["offer_id"],
                    "parcelOrderId": r["order_id"],
                    "orderCode": r["order_code"],
                    "pickupLabel": r["pickup_label"],
                    "pickupLat": float(r["pickup_lat"]),
                    "pickupLng": float(r["pickup_lng"]),
                    "dropLabel": r["drop_label"],
                    "dropLat": float(r["drop_lat"]),
                    "dropLng": float(r["drop_lng"]),
                    "packageSize": r["package_size"],
                    "packageDesc": r["package_desc"] or "",
                    "weightKg": float(r["weight_kg"] or 1.0),
                    "distanceM": int(r["distance_m"] or 0),
                    "senderName": r["sender_name"] or "",
                    "recipientName": r["recipient_name"] or "",
                    "offeredEarningsPaise": int(r["offered_earnings_paise"]),
                    "totalPaise": int(r["total_paise"]),
                    "paymentMode": r["payment_mode"],
                    "orderStatus": r["order_status"],
                    "expiresAt": r["expires_at"],
                }
                for r in rows
            ]
            return ok({"offers": offers_out}, reload_info)

        m = re.fullmatch(r"/api/v1/providers/parcel-offers/([^/]+)/accept", path)
        if method == "POST" and m:
            offer_id = m.group(1)
            prov = _caller_provider_row()
            if not prov:
                return err("PROVIDER_NOT_FOUND", "Provider profile required", 404)
            now = db.utc_now_iso()
            conn.execute("BEGIN IMMEDIATE")
            try:
                offer = conn.execute("SELECT * FROM parcel_delivery_offers WHERE id=?", (offer_id,)).fetchone()
                if not offer:
                    conn.execute("ROLLBACK")
                    return err("OFFER_NOT_FOUND", "Parcel offer not found", 404)
                if offer["provider_id"] != prov["id"]:
                    conn.execute("ROLLBACK")
                    return err("FORBIDDEN", "Offer belongs to another courier", 403)
                if (prov["provider_type"] or "DRIVER") != "COURIER":
                    conn.execute("ROLLBACK")
                    return err("ROLE_MISMATCH", "Only dedicated parcel courier accounts can accept parcel offers", 403)
                if offer["status"] != "SENT":
                    conn.execute("ROLLBACK")
                    return err("OFFER_UNAVAILABLE", f"Offer is already {offer['status']}", 409)
                order = conn.execute("SELECT * FROM parcel_orders WHERE id=?", (offer["parcel_order_id"],)).fetchone()
                if not order or order["provider_id"] is not None:
                    conn.execute("ROLLBACK")
                    return err("ALREADY_ASSIGNED", "Another courier already accepted this parcel", 409)
                upd = conn.execute(
                    "UPDATE parcel_orders SET provider_id=?, status='DRIVER_ASSIGNED', accepted_at=?, updated_at=? WHERE id=? AND provider_id IS NULL",
                    (prov["id"], now, now, order["id"]),
                )
                if upd.rowcount != 1:
                    conn.execute("ROLLBACK")
                    return err("ALREADY_ASSIGNED", "Another courier already accepted this parcel", 409)
                conn.execute("UPDATE parcel_delivery_offers SET status='ACCEPTED', responded_at=? WHERE id=?", (now, offer_id))
                conn.execute(
                    "UPDATE parcel_delivery_offers SET status='CANCELLED', responded_at=? WHERE parcel_order_id=? AND id!=? AND status='SENT'",
                    (now, order["id"], offer_id),
                )
                conn.execute("UPDATE providers SET current_status='ON_TRIP' WHERE id=?", (prov["id"],))
                log_status(conn, "PARCEL_ORDER", order["id"], order["status"], "DRIVER_ASSIGNED", uid)
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
            return ok(_row_to_parcel_order(conn.execute("SELECT * FROM parcel_orders WHERE id=?", (offer["parcel_order_id"],)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/providers/parcel-offers/([^/]+)/decline", path)
        if method == "POST" and m:
            prov = _caller_provider_row()
            offer = conn.execute("SELECT * FROM parcel_delivery_offers WHERE id=?", (m.group(1),)).fetchone()
            if not offer:
                return err("OFFER_NOT_FOUND", "Offer not found", 404)
            if not _is_ops_role() and (not prov or offer["provider_id"] != prov["id"]):
                return err("FORBIDDEN", "Offer belongs to another courier", 403)
            if offer["status"] == "SENT":
                conn.execute("UPDATE parcel_delivery_offers SET status='DECLINED', responded_at=? WHERE id=?", (db.utc_now_iso(), offer["id"]))
            return ok({"offerId": offer["id"], "status": "DECLINED"}, reload_info)

        if method == "GET" and path == "/api/v1/providers/parcel-jobs/active":
            prov = _caller_provider_row()
            if not prov:
                return ok({"activeJob": None}, reload_info)
            r = conn.execute(
                """SELECT * FROM parcel_orders
                   WHERE provider_id=? AND status IN ('DRIVER_ASSIGNED','PICKED_UP')
                   ORDER BY updated_at DESC LIMIT 1""",
                (prov["id"],),
            ).fetchone()
            return ok({"activeJob": _row_to_parcel_order(r, conn) if r else None}, reload_info)

        m = re.fullmatch(r"/api/v1/providers/parcel-jobs/([^/]+)/pickup", path)
        if method == "POST" and m:
            pid_order = m.group(1)
            prov = _caller_provider_row()
            r = conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Parcel order not found", 404)
            if not _is_ops_role() and (not prov or r["provider_id"] != prov["id"]):
                return err("FORBIDDEN", "Only the assigned courier can pick up", 403)
            if r["status"] != "DRIVER_ASSIGNED":
                return err("INVALID_STATE", f"Cannot pick up parcel in state {r['status']}", 409)
            otp_in = str(body.get("otp") or "").strip()
            if otp_in != r["pickup_otp"]:
                return err("INVALID_OTP", "Pickup OTP does not match the sender code.", 400)
            now = db.utc_now_iso()
            conn.execute("UPDATE parcel_orders SET status='PICKED_UP', picked_up_at=?, updated_at=? WHERE id=?", (now, now, pid_order))
            log_status(conn, "PARCEL_ORDER", pid_order, "DRIVER_ASSIGNED", "PICKED_UP", uid)
            return ok(_row_to_parcel_order(conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone(), conn), reload_info)

        m = re.fullmatch(r"/api/v1/providers/parcel-jobs/([^/]+)/deliver", path)
        if method == "POST" and m:
            pid_order = m.group(1)
            prov = _caller_provider_row()
            r = conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Parcel order not found", 404)
            if not _is_ops_role() and (not prov or r["provider_id"] != prov["id"]):
                return err("FORBIDDEN", "Only the assigned courier can complete delivery", 403)
            if r["status"] != "PICKED_UP":
                return err("INVALID_STATE", "Verify pickup OTP before marking delivered.", 409)
            otp_in = str(body.get("otp") or "").strip()
            if otp_in != r["delivery_otp"]:
                return err("INVALID_OTP", "Delivery OTP does not match the recipient code.", 400)
            now = db.utc_now_iso()
            jid = db.new_id()
            _ensure_parcel_ledger_accounts(conn, r["provider_id"])
            total_p = int(r["total_paise"])
            driver_p = int(r["driver_earnings_paise"])
            comm_p = int(r["commission_paise"])
            gst_p = int(r["gst_paise"])
            cr_sum = driver_p + comm_p + gst_p
            if cr_sum != total_p:
                comm_p += (total_p - cr_sum)
            entries = [
                (f"PROVIDER_CASH_IN_HAND:{r['provider_id']}", "DR", total_p, "PARCEL_CASH_COLLECTED"),
                (f"PROVIDER_PAYABLE:{r['provider_id']}", "CR", driver_p, "PARCEL_EARNINGS"),
                ("PLATFORM_REVENUE", "CR", comm_p, "PARCEL_COMMISSION"),
                ("GST_9_5_PAYABLE", "CR", gst_p, "GST_9_5"),
            ]
            for acct, direction, amt, etype in entries:
                if amt > 0:
                    conn.execute(
                        """INSERT INTO ledger_entries
                           (id, journal_id, account_code, direction, amount_paise, entry_type, booking_id, memo, created_by, created_at)
                           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                        (db.new_id(), jid, acct, direction, amt, etype, pid_order, f"Parcel order {r['order_code']}", uid, now),
                    )
            conn.execute(
                "UPDATE parcel_orders SET status='DELIVERED', payment_status='CASH_COLLECTED', delivered_at=?, updated_at=? WHERE id=?",
                (now, now, pid_order),
            )
            owed_delta = max(0, total_p - driver_p)
            conn.execute(
                "UPDATE providers SET current_status='IDLE', cash_owed_paise = cash_owed_paise + ? WHERE id=?",
                (owed_delta, r["provider_id"]),
            )
            log_status(conn, "PARCEL_ORDER", pid_order, "PICKED_UP", "DELIVERED", uid)
            log_audit(conn, uid, role, "PARCEL_ORDER_DELIVERED", "PARCEL_ORDER", pid_order, {"totalPaise": total_p})
            return ok(_row_to_parcel_order(conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone(), conn), reload_info)

        # ---- Admin Parcel Courier Board ----
        if method == "GET" and path == "/api/v1/admin/parcels":
            if not _is_ops_role():
                return err("FORBIDDEN", "Ops/Admin role required", 403)
            now = db.utc_now_iso()
            _sweep_parcel_offers(conn, now)
            rows = conn.execute("SELECT * FROM parcel_orders ORDER BY created_at DESC LIMIT 60").fetchall()
            return ok({"orders": [_row_to_parcel_order(r, conn) for r in rows]}, reload_info)

        m = re.fullmatch(r"/api/v1/admin/parcels/([^/]+)/cancel", path)
        if method == "POST" and m:
            if not _is_ops_role():
                return err("FORBIDDEN", "Ops/Admin role required", 403)
            pid_order = m.group(1)
            r = conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone()
            if not r:
                return err("NOT_FOUND", "Parcel order not found", 404)
            if r["status"] in ("DELIVERED", "CANCELLED"):
                return err("INVALID_STATE", f"Cannot cancel parcel in state {r['status']}", 409)
            now = db.utc_now_iso()
            conn.execute("UPDATE parcel_orders SET status='CANCELLED', updated_at=? WHERE id=?", (now, pid_order))
            conn.execute("UPDATE parcel_delivery_offers SET status='CANCELLED', responded_at=? WHERE parcel_order_id=? AND status='SENT'", (now, pid_order))
            if r["provider_id"]:
                conn.execute("UPDATE providers SET current_status='IDLE' WHERE id=?", (r["provider_id"],))
            log_status(conn, "PARCEL_ORDER", pid_order, r["status"], "CANCELLED", uid)
            log_audit(conn, uid, role, "PARCEL_OPS_CANCEL", "PARCEL_ORDER", pid_order)
            return ok(_row_to_parcel_order(conn.execute("SELECT * FROM parcel_orders WHERE id=?", (pid_order,)).fetchone(), conn), reload_info)

        return err("NOT_FOUND", f"No route for {method} {path}", 404)
    finally:
        conn.close()
