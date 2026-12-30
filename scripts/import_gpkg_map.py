#!/usr/bin/env python3
"""
Import the Manipur OpenStreetMap GeoPackage (.gpkg) into lightweight,
zero-dependency SQLite databases for the live dev-server:

1. dev-server/data/manipur_map.db
   - Spatially indexed vector map layers (water, wood, landuse, park, aeroway,
     building, waterway, road, labels) for offline flutter_map rendering.
   - Contracted drivable road-network graph (graph_nodes + graph_edges with
     packed binary polylines) for fast offline A* shortest-road-distance routing.

2. dev-server/data/manipur_places.db (enriched in place via atomic swap)
   - Preserves all existing Wikidata (name:mni), India Post PIN codes, and
     out-of-bbox Manipur places, while merging new/updated named points,
     multipolygons, and roads from the GeoPackage.

Zero external dependencies — Python standard library only!
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import sqlite3
import struct
import sys
import time
import unicodedata
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_GPKG = (
    ROOT
    / "assets"
    / "planet_93.102,24.137_95.132,25.576-geopackage"
    / "planet_93.102,24.137_95.132,25.576.gpkg"
)
DEFAULT_MAP_DB = ROOT / "dev-server" / "data" / "manipur_map.db"
DEFAULT_PLACES_DB = ROOT / "dev-server" / "data" / "manipur_places.db"

# Default bounding box from the BBBike GeoPackage extract
EXTRACT_BBOX = (24.137, 93.102, 25.576, 95.132)  # min_lat, min_lng, max_lat, max_lng

# ---------------------------------------------------------------------------
# Helpers: Hstore, normalization, phonetic key, distance, simplification
# ---------------------------------------------------------------------------

_HSTORE_RE = re.compile(r'"((?:\\.|[^"\\])*)"=>"((?:\\.|[^"\\])*)"')
_NON_ALNUM_RE = re.compile(r"[^a-z0-9\s]+")
_SPACE_RE = re.compile(r"\s+")


def parse_hstore(raw: str | None) -> dict[str, str]:
    if not raw:
        return {}
    out: dict[str, str] = {}
    for k, v in _HSTORE_RE.findall(raw):
        out[k.replace('\\"', '"').replace("\\\\", "\\")] = (
            v.replace('\\"', '"').replace("\\\\", "\\")
        )
    return out


def normalize_text(text: str) -> str:
    if not text:
        return ""
    s = unicodedata.normalize("NFKD", text)
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    s = s.lower().replace("&", " and ")
    s = _NON_ALNUM_RE.sub(" ", s)
    return _SPACE_RE.sub(" ", s).strip()


def phonetic_word(word: str) -> str:
    w = normalize_text(word)
    if not w:
        return ""
    w = w.replace("bazaar", "bazar").replace("bazaars", "bazar")
    w = w.replace("keithel", "kethel").replace("keithal", "kethel")
    w = w.replace("ph", "f").replace("sh", "s").replace("ch", "z").replace("zh", "z")
    w = w.replace("kh", "k").replace("gh", "g").replace("bh", "b").replace("dh", "d").replace("th", "t")
    w = w.replace("ee", "i").replace("oo", "u").replace("aa", "a").replace("ei", "i").replace("ai", "a")
    w = w.replace("ey", "i").replace("ay", "a").replace("y", "i").replace("w", "v").replace("q", "k")
    w = w.replace("j", "z").replace("c", "k").replace("e", "i").replace("o", "u")
    out: list[str] = []
    for ch in w:
        if not out or out[-1] != ch:
            out.append(ch)
    return "".join(out)


def phonetic_text(text: str) -> str:
    norm = normalize_text(text)
    if not norm:
        return ""
    return " ".join(phonetic_word(t) for t in norm.split() if t)


def haversine_m(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lng2 - lng1)
    a = math.sin(dp * 0.5) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl * 0.5) ** 2
    return 12742000.0 * math.asin(math.sqrt(min(1.0, a)))


def pack_coords(latlng_pts: list[tuple[float, float]]) -> bytes:
    """Pack list of (lat, lng) into compact little-endian int32 pairs (scaled 1e6)."""
    buf = bytearray(len(latlng_pts) * 8)
    for i, (lat, lng) in enumerate(latlng_pts):
        struct.pack_into("<ii", buf, i * 8, int(round(lat * 1_000_000)), int(round(lng * 1_000_000)))
    return bytes(buf)


def simplify_dp(pts: list[tuple[float, float]], tol: float) -> list[tuple[float, float]]:
    """Iterative Ramer-Douglas-Peucker simplification for (lat, lng) polylines."""
    n = len(pts)
    if n <= 2 or tol <= 0.0:
        return pts
    tol_sq = tol * tol
    keep = bytearray(n)
    keep[0] = 1
    keep[n - 1] = 1
    stack = [(0, n - 1)]
    while stack:
        a, b = stack.pop()
        if b - a <= 1:
            continue
        ay, ax = pts[a]
        by, bx = pts[b]
        dx = bx - ax
        dy = by - ay
        denom = dx * dx + dy * dy
        max_d2 = -1.0
        idx = a
        for i in range(a + 1, b):
            py, px = pts[i]
            if denom == 0.0:
                d2 = (px - ax) ** 2 + (py - ay) ** 2
            else:
                t = ((px - ax) * dx + (py - ay) * dy) / denom
                if t < 0.0:
                    t = 0.0
                elif t > 1.0:
                    t = 1.0
                cx = ax + t * dx
                cy = ay + t * dy
                d2 = (px - cx) ** 2 + (py - cy) ** 2
            if d2 > max_d2:
                max_d2 = d2
                idx = i
        if max_d2 > tol_sq:
            keep[idx] = 1
            stack.append((a, idx))
            stack.append((idx, b))
    return [pts[i] for i in range(n) if keep[i]]


def bbox_of(pts: list[tuple[float, float]]) -> tuple[float, float, float, float]:
    min_lat = min(p[0] for p in pts)
    max_lat = max(p[0] for p in pts)
    min_lng = min(p[1] for p in pts)
    max_lng = max(p[1] for p in pts)
    return min_lat, min_lng, max_lat, max_lng


def ring_area_approx(pts: list[tuple[float, float]]) -> float:
    if len(pts) < 3:
        return 0.0
    s = 0.0
    j = len(pts) - 1
    for i in range(len(pts)):
        s += (pts[j][1] + pts[i][1]) * (pts[j][0] - pts[i][0])
        j = i
    return abs(s) * 0.5


def centroid_of(pts: list[tuple[float, float]]) -> tuple[float, float]:
    n = len(pts)
    if n == 0:
        return 0.0, 0.0
    return (sum(p[0] for p in pts) / n, sum(p[1] for p in pts) / n)


# ---------------------------------------------------------------------------
# Pure-Python GeoPackage Binary (GPB) + WKB geometry decoder
# ---------------------------------------------------------------------------

_ENV_SIZES = {0: 0, 1: 32, 2: 48, 3: 48, 4: 64}


def _strip_gpkg_header(blob: bytes | None) -> bytes | None:
    if not blob or len(blob) < 13 or blob[:2] != b"GP":
        return None
    flags = blob[3]
    if flags & 0x10:  # empty geometry bit
        return None
    env_ind = (flags >> 1) & 0x07
    offset = 8 + _ENV_SIZES.get(env_ind, 0)
    if offset + 5 > len(blob):
        return None
    return blob[offset:]


def _coord_dim(wkb_type: int) -> int:
    z_m = wkb_type // 1000
    if z_m == 1:  # Z
        return 3
    if z_m == 2:  # M
        return 3
    if z_m == 3:  # ZM
        return 4
    return 2


def parse_point(blob: bytes | None) -> tuple[float, float] | None:
    wkb = _strip_gpkg_header(blob)
    if not wkb or len(wkb) < 21:
        return None
    endian = "<" if wkb[0] == 1 else ">"
    gtype = struct.unpack_from(endian + "I", wkb, 1)[0]
    if (gtype % 1000) != 1:
        return None
    lng, lat = struct.unpack_from(endian + "dd", wkb, 5)
    return (lat, lng)


def parse_linestring(blob: bytes | None) -> list[tuple[float, float]]:
    wkb = _strip_gpkg_header(blob)
    if not wkb:
        return []
    endian = "<" if wkb[0] == 1 else ">"
    gtype = struct.unpack_from(endian + "I", wkb, 1)[0]
    if (gtype % 1000) != 2:
        return []
    n = struct.unpack_from(endian + "I", wkb, 5)[0]
    dim = _coord_dim(gtype)
    stride = dim * 8
    pos = 9
    if pos + n * stride > len(wkb):
        return []
    pts: list[tuple[float, float]] = []
    for _ in range(n):
        lng, lat = struct.unpack_from(endian + "dd", wkb, pos)
        pts.append((lat, lng))
        pos += stride
    return pts


def _parse_wkb_polygon_at(wkb: bytes, pos: int) -> tuple[list[list[tuple[float, float]]], int]:
    endian = "<" if wkb[pos] == 1 else ">"
    gtype = struct.unpack_from(endian + "I", wkb, pos + 1)[0]
    pos += 5
    dim = _coord_dim(gtype)
    stride = dim * 8
    num_rings = struct.unpack_from(endian + "I", wkb, pos)[0]
    pos += 4
    rings: list[list[tuple[float, float]]] = []
    for _ in range(num_rings):
        n = struct.unpack_from(endian + "I", wkb, pos)[0]
        pos += 4
        ring: list[tuple[float, float]] = []
        for _ in range(n):
            lng, lat = struct.unpack_from(endian + "dd", wkb, pos)
            ring.append((lat, lng))
            pos += stride
        if len(ring) >= 3:
            rings.append(ring)
    return rings, pos


def parse_multipolygon_outers(blob: bytes | None) -> list[list[tuple[float, float]]]:
    """Return outer rings (as (lat, lng) lists) from Polygon or MultiPolygon WKB."""
    wkb = _strip_gpkg_header(blob)
    if not wkb:
        return []
    endian = "<" if wkb[0] == 1 else ">"
    gtype = struct.unpack_from(endian + "I", wkb, 1)[0]
    base = gtype % 1000
    outers: list[list[tuple[float, float]]] = []
    try:
        if base == 3:  # Polygon
            rings, _ = _parse_wkb_polygon_at(wkb, 0)
            if rings:
                outers.append(rings[0])
        elif base == 6:  # MultiPolygon
            count = struct.unpack_from(endian + "I", wkb, 5)[0]
            pos = 9
            for _ in range(count):
                rings, pos = _parse_wkb_polygon_at(wkb, pos)
                if rings:
                    outers.append(rings[0])
    except struct.error:
        return outers
    return outers


# ---------------------------------------------------------------------------
# Classification rules for vector map styling & routing speeds
# ---------------------------------------------------------------------------

DRIVABLE_SPEED_MPS: dict[str, float] = {
    "motorway": 22.0,
    "motorway_link": 14.0,
    "trunk": 15.0,       # ~54 km/h
    "trunk_link": 10.0,
    "primary": 13.0,     # ~47 km/h
    "primary_link": 9.0,
    "secondary": 11.0,   # ~40 km/h
    "secondary_link": 8.0,
    "tertiary": 9.5,     # ~34 km/h
    "tertiary_link": 7.5,
    "unclassified": 7.5, # ~27 km/h
    "residential": 6.5,  # ~23 km/h
    "living_street": 5.0,
    "service": 5.0,
    "road": 7.0,
}

ROAD_STYLE: dict[str, tuple[float, int, float]] = {
    # highway: (min_zoom, z_order, simplify_tol_deg)
    "motorway": (8.0, 95, 0.00018),
    "motorway_link": (11.0, 88, 0.00012),
    "trunk": (8.0, 90, 0.00018),
    "trunk_link": (11.5, 84, 0.00010),
    "primary": (8.5, 85, 0.00015),
    "primary_link": (12.0, 80, 0.00010),
    "secondary": (10.0, 75, 0.00012),
    "secondary_link": (12.5, 70, 0.00009),
    "tertiary": (11.5, 65, 0.00010),
    "tertiary_link": (13.0, 60, 0.00008),
    "unclassified": (12.8, 50, 0.00008),
    "residential": (13.2, 45, 0.00006),
    "living_street": (14.2, 40, 0.00005),
    "service": (14.5, 35, 0.00005),
    "road": (13.0, 42, 0.00008),
    "track": (14.6, 25, 0.00009),
    "pedestrian": (14.5, 30, 0.00005),
    "footway": (15.5, 20, 0.00005),
    "path": (15.5, 18, 0.00007),
    "steps": (16.0, 15, 0.00004),
}

WATERWAY_STYLE: dict[str, tuple[float, int, float]] = {
    "river": (9.5, 18, 0.00020),
    "canal": (12.0, 16, 0.00012),
    "stream": (13.2, 14, 0.00012),
    "drain": (14.8, 12, 0.00008),
    "ditch": (15.2, 11, 0.00008),
}

# Keep vector features strictly close to Manipur + slight buffer so huge regional
# border polygons don't bloat the map DB.
CLIP_MIN_LAT, CLIP_MAX_LAT = 23.75, 25.80
CLIP_MIN_LNG, CLIP_MAX_LNG = 92.85, 95.30


def bbox_intersects_clip(min_lat: float, min_lng: float, max_lat: float, max_lng: float) -> bool:
    return not (
        max_lat < CLIP_MIN_LAT
        or min_lat > CLIP_MAX_LAT
        or max_lng < CLIP_MIN_LNG
        or min_lng > CLIP_MAX_LNG
    )


def classify_place_from_tags(
    name: str,
    place: str | None,
    highway: str | None,
    amenity: str | None,
    building: str | None,
    leisure: str | None,
    tourism: str | None,
    aeroway: str | None,
    natural: str | None,
    landuse: str | None,
    office: str | None,
    shop: str | None,
    historic: str | None,
    tags: dict[str, str],
) -> tuple[str, str, int] | None:
    if not name or not name.strip():
        return None
    p = (place or tags.get("place") or "").lower()
    if p == "city":
        return ("CITY", "place=city", 100)
    if p == "town":
        return ("TOWN", "place=town", 92)
    if p in ("district", "county"):
        return ("LOCALITY", f"place={p}", 85)
    if p in ("suburb", "quarter", "neighbourhood", "neighborhood"):
        return ("LOCALITY", f"place={p}", 82)
    if p == "village":
        return ("VILLAGE", "place=village", 78)
    if p in ("hamlet", "locality", "isolated_dwelling"):
        return ("VILLAGE", f"place={p}", 70)

    aw = (aeroway or tags.get("aeroway") or "").lower()
    if aw in ("aerodrome", "terminal"):
        return ("AIRPORT", f"aeroway={aw}", 98)
    if aw == "helipad":
        return ("AIRPORT", "aeroway=helipad", 66)

    rw = (tags.get("railway") or "").lower()
    if rw in ("station", "halt"):
        return ("TRANSIT", f"railway={rw}", 88)

    am = (amenity or tags.get("amenity") or "").lower()
    hc = (tags.get("healthcare") or "").lower()
    if am == "hospital" or hc == "hospital":
        return ("HOSPITAL", "amenity=hospital", 90)
    if am in ("clinic", "doctors", "pharmacy") or hc in ("clinic", "pharmacy", "centre", "doctor"):
        return ("HOSPITAL", f"amenity={am or hc}", 66)
    if am == "university":
        return ("SCHOOL", "amenity=university", 90)
    if am == "college":
        return ("SCHOOL", "amenity=college", 84)
    if am in ("school", "kindergarten", "training"):
        return ("SCHOOL", f"amenity={am}", 68)
    if am in ("marketplace", "market"):
        return ("MARKET", "amenity=marketplace", 86)
    if am == "bus_station":
        return ("TRANSIT", "amenity=bus_station", 86)
    if am == "bus_stop":
        return ("TRANSIT", "amenity=bus_stop", 60)
    if am in ("police", "courthouse", "townhall", "post_office", "fire_station"):
        return ("GOVT", f"amenity={am}", 76)
    if am == "place_of_worship":
        return ("TEMPLE", "amenity=place_of_worship", 72)
    if am in ("bank", "atm"):
        return ("BANK", f"amenity={am}", 58)
    if am == "fuel":
        return ("FUEL", "amenity=fuel", 62)
    if am in ("restaurant", "cafe", "fast_food", "food_court"):
        return ("FOOD", f"amenity={am}", 56)
    if am in ("community_centre", "library", "cinema", "theatre"):
        return ("LANDMARK", f"amenity={am}", 65)
    if am:
        return ("OSM_PLACE", f"amenity={am}", 50)

    to = (tourism or tags.get("tourism") or "").lower()
    if to in ("hotel", "guest_house", "hostel", "motel", "resort"):
        return ("HOTEL", f"tourism={to}", 70)
    if to in ("attraction", "museum", "viewpoint", "monument", "memorial", "theme_park"):
        return ("LANDMARK", f"tourism={to}", 78)
    if to:
        return ("LANDMARK", f"tourism={to}", 55)

    hi = (historic or tags.get("historic") or "").lower()
    if hi:
        return ("LANDMARK", f"historic={hi}", 74)

    le = (leisure or tags.get("leisure") or "").lower()
    if le in ("stadium", "sports_centre", "park", "playground", "garden", "ground"):
        return ("LANDMARK", f"leisure={le}", 68)
    if le:
        return ("LANDMARK", f"leisure={le}", 55)

    na = (natural or tags.get("natural") or "").lower()
    if na in ("peak", "water", "lake", "waterfall", "spring", "cave_entrance", "hot_spring"):
        return ("LANDMARK", f"natural={na}", 64)

    lu = (landuse or tags.get("landuse") or "").lower()
    if lu in ("residential", "commercial", "industrial", "institutional", "retail", "education"):
        return ("LOCALITY", f"landuse={lu}", 62)

    of = (office or tags.get("office") or "").lower()
    if of in ("government", "administrative"):
        return ("GOVT", f"office={of}", 78)
    if of:
        return ("GOVT", f"office={of}", 58)

    sh = (shop or tags.get("shop") or "").lower()
    if sh in ("mall", "department_store", "supermarket"):
        return ("MARKET", f"shop={sh}", 76)
    if sh:
        return ("SHOP", f"shop={sh}", 50)

    hw = (highway or tags.get("highway") or "").lower()
    if hw == "bus_stop":
        return ("TRANSIT", "highway=bus_stop", 60)
    if hw in ("trunk", "primary", "secondary", "tertiary"):
        return ("ROAD", f"highway={hw}", 64)
    if hw in ("unclassified", "residential", "living_street", "pedestrian", "service"):
        return ("ROAD", f"highway={hw}", 48)

    bu = (building or tags.get("building") or "").lower()
    if bu in ("hospital", "university", "college", "school", "train_station", "transportation"):
        return ("LANDMARK", f"building={bu}", 66)
    if bu and bu != "yes":
        return ("OSM_PLACE", f"building={bu}", 45)
    if bu == "yes":
        return ("OSM_PLACE", "building=yes", 42)
    return None


def extract_locality(name: str, tags: dict[str, str], is_in: str | None = None) -> str:
    parts: list[str] = []
    seen = {name.lower()}
    for k in (
        "addr:suburb",
        "addr:neighbourhood",
        "addr:street",
        "addr:village",
        "addr:town",
        "addr:city",
        "addr:subdistrict",
        "addr:district",
    ):
        raw = (tags.get(k) or "").strip()
        if raw:
            for seg in raw.split(","):
                s = seg.strip()
                if s and s.lower() not in seen and s.lower() != "india":
                    parts.append(s)
                    seen.add(s.lower())
    if is_in:
        for seg in is_in.split(","):
            s = seg.strip()
            if s and s.lower() not in seen and s.lower() != "india":
                parts.append(s)
                seen.add(s.lower())
    out = ", ".join(parts[:3])
    return re.sub(r"\bImpal\b", "Imphal", out, flags=re.IGNORECASE)


# ---------------------------------------------------------------------------
# Build contracted road-network graph (for blazing-fast offline A* routing)
# ---------------------------------------------------------------------------

def build_road_graph(gpkg_conn: sqlite3.Connection):
    """
    Build a contracted directed graph from drivable GeoPackage road lines.
    Degree-2 intermediate nodes are collapsed into full-geometry edges so memory
    stays tiny and A* runs in a few milliseconds across all of Manipur.
    """
    t0 = time.monotonic()
    raw_node_id: dict[tuple[float, float], int] = {}
    raw_ll: list[tuple[float, float]] = []
    # adj_out / adj_in counts to detect true intersections & endpoints
    deg: list[int] = []
    segments: list[tuple[list[int], str, bool]] = []  # (node_ids, highway, oneway)

    # First collect all raw vertices & ways
    for hw, other_raw, blob in gpkg_conn.execute(
        "SELECT highway, other_tags, geom FROM lines WHERE highway IS NOT NULL"
    ):
        if hw not in DRIVABLE_SPEED_MPS:
            continue
        pts = parse_linestring(blob)
        if len(pts) < 2:
            continue
        tags = parse_hstore(other_raw)
        oneway = tags.get("oneway", "").lower() in ("yes", "true", "1")
        nids: list[int] = []
        for lat, lng in pts:
            key = (round(lat, 6), round(lng, 6))
            nid = raw_node_id.get(key)
            if nid is None:
                nid = len(raw_ll)
                raw_node_id[key] = nid
                raw_ll.append(key)
                deg.append(0)
            if not nids or nids[-1] != nid:
                nids.append(nid)
        if len(nids) < 2:
            continue
        segments.append((nids, hw, oneway))
        deg[nids[0]] += 2  # endpoints are always kept
        deg[nids[-1]] += 2
        for i in range(1, len(nids) - 1):
            deg[nids[i]] += 1

    # Split each way at any node whose degree >= 2 (junctions/endpoints/self-intersections)
    # and map only kept nodes into compact IDs.
    keep_map: dict[int, int] = {}
    graph_nodes: list[tuple[float, float]] = []  # (lat, lng)

    def get_compact_id(raw_id: int) -> int:
        cid = keep_map.get(raw_id)
        if cid is None:
            cid = len(graph_nodes)
            keep_map[raw_id] = cid
            graph_nodes.append(raw_ll[raw_id])
        return cid

    graph_edges: list[tuple[int, int, int, float, str, int, bytes]] = []
    # (u, v, dist_m, speed_mps, highway, oneway_int, packed_pts_blob)
    for nids, hw, oneway in segments:
        speed = DRIVABLE_SPEED_MPS[hw]
        ow = 1 if oneway else 0
        start = 0
        n = len(nids)
        for i in range(1, n):
            if i == n - 1 or deg[nids[i]] >= 2:
                chain = nids[start : i + 1]
                u_raw = chain[0]
                v_raw = chain[-1]
                if u_raw != v_raw or len(chain) >= 3:
                    pts = [raw_ll[r] for r in chain]
                    dist_m = 0.0
                    for k in range(1, len(pts)):
                        dist_m += haversine_m(pts[k - 1][0], pts[k - 1][1], pts[k][0], pts[k][1])
                    if dist_m > 0.0:
                        u = get_compact_id(u_raw)
                        v = get_compact_id(v_raw)
                        # Mildly simplify very dense edge geometry (2m precision) for compact storage
                        s_pts = simplify_dp(pts, 0.000018) if len(pts) > 6 else pts
                        graph_edges.append((u, v, int(round(dist_m)), speed, hw, ow, pack_coords(s_pts)))
                start = i

    dt = time.monotonic() - t0
    print(
        f"  Road graph contracted in {dt:.2f}s: "
        f"{len(raw_ll):,} raw nodes -> {len(graph_nodes):,} compact nodes, "
        f"{len(graph_edges):,} edges"
    )
    return graph_nodes, graph_edges


# ---------------------------------------------------------------------------
# Build manipur_map.db (vector features + labels + routing graph)
# ---------------------------------------------------------------------------

def build_map_db(gpkg_conn: sqlite3.Connection, out_path: Path) -> dict[str, int]:
    t0 = time.monotonic()
    tmp_path = out_path.with_suffix(".db.tmp")
    if tmp_path.exists():
        tmp_path.unlink()

    out_path.parent.mkdir(parents=True, exist_ok=True)
    mconn = sqlite3.connect(str(tmp_path))
    mconn.execute("PRAGMA journal_mode=OFF")
    mconn.execute("PRAGMA synchronous=OFF")

    mconn.executescript(
        """
        CREATE TABLE meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE features (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            layer TEXT NOT NULL,
            kind TEXT NOT NULL,
            name TEXT NOT NULL DEFAULT '',
            min_lat REAL NOT NULL,
            min_lng REAL NOT NULL,
            max_lat REAL NOT NULL,
            max_lng REAL NOT NULL,
            min_zoom REAL NOT NULL,
            z_order INTEGER NOT NULL,
            area_rank REAL NOT NULL DEFAULT 0,
            coords_blob BLOB NOT NULL
        );

        CREATE TABLE labels (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            kind TEXT NOT NULL,
            lat REAL NOT NULL,
            lng REAL NOT NULL,
            min_zoom REAL NOT NULL,
            priority INTEGER NOT NULL DEFAULT 50
        );

        CREATE TABLE graph_nodes (
            id INTEGER PRIMARY KEY,
            lat REAL NOT NULL,
            lng REAL NOT NULL,
            cell_y INTEGER NOT NULL,
            cell_x INTEGER NOT NULL
        );

        CREATE TABLE graph_edges (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            u INTEGER NOT NULL,
            v INTEGER NOT NULL,
            dist_m INTEGER NOT NULL,
            speed_mps REAL NOT NULL,
            highway TEXT NOT NULL,
            oneway INTEGER NOT NULL DEFAULT 0,
            pts_blob BLOB NOT NULL
        );
        """
    )

    counts: dict[str, int] = defaultdict(int)
    feat_batch: list[tuple] = []

    def flush_features():
        if not feat_batch:
            return
        mconn.executemany(
            """
            INSERT INTO features
            (layer, kind, name, min_lat, min_lng, max_lat, max_lng, min_zoom, z_order, area_rank, coords_blob)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            feat_batch,
        )
        feat_batch.clear()

    # 1. Multipolygons: water, wood, landuse, park/leisure, aeroway, buildings
    print("  Importing multipolygons (water, forest, landuse, parks, buildings)...")
    for (
        name,
        aeroway,
        amenity,
        building,
        landuse,
        leisure,
        military,
        natural,
        other_raw,
        blob,
    ) in gpkg_conn.execute(
        """
        SELECT name, aeroway, amenity, building, landuse, leisure, military, natural, other_tags, geom
        FROM multipolygons
        """
    ):
        tags = parse_hstore(other_raw)
        layer = None
        kind = ""
        min_zoom = 14.0
        z_order = 10
        tol = 0.00005

        na = (natural or "").lower()
        lu = (landuse or "").lower()
        le = (leisure or "").lower()
        aw = (aeroway or "").lower()
        bu = (building or "").lower()
        mi = (military or "").lower()
        am = (amenity or "").lower()

        if na in ("water", "wetland") or (tags.get("water") or "").lower() in ("lake", "river", "pond", "reservoir"):
            layer = "water"
            kind = "wetland" if na == "wetland" else "water"
            min_zoom = 9.0
            z_order = 15
            tol = 0.00018
        elif aw in ("aerodrome", "apron", "hangar", "terminal"):
            layer = "aeroway"
            kind = aw
            min_zoom = 11.0
            z_order = 12
            tol = 0.00006
        elif le in ("park", "garden", "nature_reserve", "pitch", "playground", "golf_course", "stadium"):
            layer = "park"
            kind = le
            min_zoom = 10.5 if le == "nature_reserve" else (12.0 if le in ("park", "garden", "stadium") else 13.8)
            z_order = 8
            tol = 0.00010 if le == "nature_reserve" else 0.00005
        elif na in ("wood", "scrub", "heath"):
            layer = "wood"
            kind = na
            min_zoom = 10.8
            z_order = 4
            tol = 0.00018
        elif lu in ("residential", "commercial", "industrial", "retail", "institutional", "education", "farmland", "meadow", "cemetery", "farmyard"):
            layer = "landuse"
            kind = lu
            min_zoom = 11.2 if lu in ("residential", "commercial", "industrial", "farmland", "meadow") else 12.6
            z_order = 3 if lu in ("farmland", "meadow", "farmyard") else 5
            tol = 0.00015
        elif mi:
            layer = "landuse"
            kind = "military"
            min_zoom = 11.8
            z_order = 6
            tol = 0.00012
        elif am in ("hospital", "university", "college", "school", "marketplace", "parking"):
            layer = "amenity"
            kind = am
            min_zoom = 13.2 if am in ("hospital", "university", "college") else 14.0
            z_order = 11
            tol = 0.00004
        elif bu:
            layer = "building"
            kind = bu
            min_zoom = 14.6
            z_order = 22
            tol = 0.000015
        else:
            continue

        outers = parse_multipolygon_outers(blob)
        if not outers:
            continue
        clean_name = (name or "").strip()
        for ring in outers:
            if len(ring) < 3:
                continue
            min_lat, min_lng, max_lat, max_lng = bbox_of(ring)
            if not bbox_intersects_clip(min_lat, min_lng, max_lat, max_lng):
                continue
            area = ring_area_approx(ring)
            # Tune min_zoom dynamically for huge water bodies / tiny ponds / forests
            eff_zoom = min_zoom
            if layer == "water":
                if area >= 1e-3:
                    eff_zoom = 8.0
                elif area >= 1e-5:
                    eff_zoom = 10.5
                elif area >= 2e-6:
                    eff_zoom = 12.2
                else:
                    eff_zoom = 13.6
            elif layer == "wood":
                eff_zoom = 9.5 if area >= 2e-3 else (11.2 if area >= 2e-4 else 12.8)
            elif layer == "landuse" and kind == "residential":
                eff_zoom = 10.6 if area >= 5e-4 else (12.0 if area >= 5e-5 else 13.2)

            s_ring = simplify_dp(ring, tol) if len(ring) > 8 else ring
            if len(s_ring) < 3:
                continue
            feat_batch.append(
                (
                    layer,
                    kind,
                    clean_name,
                    round(min_lat, 6),
                    round(min_lng, 6),
                    round(max_lat, 6),
                    round(max_lng, 6),
                    eff_zoom,
                    z_order,
                    area,
                    pack_coords(s_ring),
                )
            )
            counts[f"poly:{layer}"] += 1
            if len(feat_batch) >= 2000:
                flush_features()

    # 2. Lines: roads + waterways
    print("  Importing lines (roads & waterways)...")
    for name, highway, waterway, blob in gpkg_conn.execute(
        "SELECT name, highway, waterway, geom FROM lines WHERE highway IS NOT NULL OR waterway IS NOT NULL"
    ):
        clean_name = (name or "").strip()
        if highway and highway in ROAD_STYLE:
            min_zoom, z_order, tol = ROAD_STYLE[highway]
            layer = "road"
            kind = highway
        elif waterway and waterway in WATERWAY_STYLE:
            min_zoom, z_order, tol = WATERWAY_STYLE[waterway]
            layer = "waterway"
            kind = waterway
        else:
            continue

        pts = parse_linestring(blob)
        if len(pts) < 2:
            continue
        min_lat, min_lng, max_lat, max_lng = bbox_of(pts)
        if not bbox_intersects_clip(min_lat, min_lng, max_lat, max_lng):
            continue
        s_pts = simplify_dp(pts, tol) if len(pts) > 4 else pts
        if len(s_pts) < 2:
            continue
        feat_batch.append(
            (
                layer,
                kind,
                clean_name,
                round(min_lat, 6),
                round(min_lng, 6),
                round(max_lat, 6),
                round(max_lng, 6),
                min_zoom,
                z_order,
                0.0,
                pack_coords(s_pts),
            )
        )
        counts[f"line:{layer}"] += 1
        if len(feat_batch) >= 2000:
            flush_features()

    flush_features()

    # 3. Labels from GeoPackage named points
    print("  Importing cartographic labels...")
    label_batch: list[tuple] = []
    for name, place, other_raw, blob in gpkg_conn.execute(
        "SELECT name, place, other_tags, geom FROM points WHERE name IS NOT NULL AND trim(name) != ''"
    ):
        pt = parse_point(blob)
        if pt is None:
            continue
        lat, lng = pt
        if not (CLIP_MIN_LAT <= lat <= CLIP_MAX_LAT and CLIP_MIN_LNG <= lng <= CLIP_MAX_LNG):
            continue
        tags = parse_hstore(other_raw)
        clean_name = name.strip()
        p = (place or "").lower()
        am = (tags.get("amenity") or "").lower()
        aw = (tags.get("aeroway") or "").lower()
        if p == "city":
            kind, mz, prio = "city", 8.0, 100
        elif p == "town":
            kind, mz, prio = "town", 9.8, 90
        elif p in ("suburb", "quarter", "neighbourhood"):
            kind, mz, prio = "locality", 12.2, 76
        elif p == "village":
            kind, mz, prio = "village", 12.8, 70
        elif p == "hamlet":
            kind, mz, prio = "hamlet", 13.8, 60
        elif aw in ("aerodrome", "terminal"):
            kind, mz, prio = "airport", 11.0, 95
        elif am == "hospital":
            kind, mz, prio = "hospital", 13.5, 80
        elif am in ("university", "college"):
            kind, mz, prio = "university", 13.5, 74
        elif am == "marketplace":
            kind, mz, prio = "market", 13.6, 72
        else:
            continue
        label_batch.append((clean_name, kind, round(lat, 6), round(lng, 6), mz, prio))
        counts["labels"] += 1

    mconn.executemany(
        "INSERT INTO labels (name, kind, lat, lng, min_zoom, priority) VALUES (?, ?, ?, ?, ?, ?)",
        label_batch,
    )

    # 4. Contracted road routing graph
    print("  Building contracted road-routing graph...")
    graph_nodes, graph_edges = build_road_graph(gpkg_conn)
    mconn.executemany(
        "INSERT INTO graph_nodes (id, lat, lng, cell_y, cell_x) VALUES (?, ?, ?, ?, ?)",
        [
            (i, lat, lng, int(math.floor(lat * 100.0)), int(math.floor(lng * 100.0)))
            for i, (lat, lng) in enumerate(graph_nodes)
        ],
    )
    mconn.executemany(
        "INSERT INTO graph_edges (u, v, dist_m, speed_mps, highway, oneway, pts_blob) VALUES (?, ?, ?, ?, ?, ?, ?)",
        graph_edges,
    )
    counts["graph_nodes"] = len(graph_nodes)
    counts["graph_edges"] = len(graph_edges)

    # Spatial indexes
    print("  Creating spatial indexes...")
    mconn.executescript(
        """
        CREATE INDEX idx_features_zoom_bbox ON features(min_zoom, min_lat, max_lat, min_lng, max_lng);
        CREATE INDEX idx_features_layer_bbox ON features(layer, min_zoom, min_lat, max_lat, min_lng, max_lng);
        CREATE INDEX idx_labels_zoom_lat_lng ON labels(min_zoom, lat, lng);
        CREATE INDEX idx_gnodes_cell ON graph_nodes(cell_y, cell_x);
        CREATE INDEX idx_gedges_u ON graph_edges(u);
        CREATE INDEX idx_gedges_v ON graph_edges(v);
        """
    )

    now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    meta_rows = [
        ("source", "planet_93.102,24.137_95.132,25.576.gpkg (BBBike OSM extract)"),
        ("bbox", json.dumps({
            "minLat": EXTRACT_BBOX[0],
            "minLng": EXTRACT_BBOX[1],
            "maxLat": EXTRACT_BBOX[2],
            "maxLng": EXTRACT_BBOX[3],
        })),
        ("extracted_at", now_iso),
        ("features_count", str(sum(v for k, v in counts.items() if k.startswith(("poly:", "line:"))))),
        ("labels_count", str(counts["labels"])),
        ("graph_nodes", str(counts["graph_nodes"])),
        ("graph_edges", str(counts["graph_edges"])),
    ]
    mconn.executemany("INSERT INTO meta (key, value) VALUES (?, ?)", meta_rows)
    mconn.commit()
    mconn.close()

    os.replace(tmp_path, out_path)
    sz_mb = out_path.stat().st_size / (1024 * 1024)
    print(f"  Wrote {out_path.name} ({sz_mb:.2f} MB) in {time.monotonic() - t0:.2f}s")
    return dict(counts)


# ---------------------------------------------------------------------------
# Merge & enrich manipur_places.db (preserving Wikidata/IndiaPost/out-of-bbox)
# ---------------------------------------------------------------------------

def enrich_places_db(gpkg_conn: sqlite3.Connection, places_path: Path) -> dict[str, int]:
    t0 = time.monotonic()
    existing_rows: list[dict] = []
    seen_ids: set[str] = set()
    grid: dict[tuple[int, int], list[tuple[str, float, float]]] = defaultdict(list)

    def register(norm_name: str, lat: float, lng: float):
        cy, cx = int(math.floor(lat * 200.0)), int(math.floor(lng * 200.0))
        grid[(cy, cx)].append((norm_name, lat, lng))

    def is_duplicate(norm_name: str, lat: float, lng: float, max_m: float = 300.0) -> bool:
        cy, cx = int(math.floor(lat * 200.0)), int(math.floor(lng * 200.0))
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                for ename, elat, elng in grid.get((cy + dy, cx + dx), ()):
                    if ename == norm_name and haversine_m(lat, lng, elat, elng) <= max_m:
                        return True
        return False

    if places_path.exists():
        old = sqlite3.connect(str(places_path))
        old.row_factory = sqlite3.Row
        for r in old.execute("SELECT * FROM places"):
            d = dict(r)
            existing_rows.append(d)
            seen_ids.add(d["id"])
            register(d["norm_name"], float(d["lat"]), float(d["lng"]))
        old.close()

    kept_existing = len(existing_rows)
    added_points = 0
    added_polys = 0
    added_roads = 0

    new_rows: list[dict] = []

    def try_add(pid: str, name: str, name_mni: str, alts: list[str], locality: str, cat: str, osm_tag: str, lat: float, lng: float, prio: int, bucket: str):
        nonlocal added_points, added_polys, added_roads
        if pid in seen_ids:
            return
        if not (CLIP_MIN_LAT <= lat <= CLIP_MAX_LAT and CLIP_MIN_LNG <= lng <= CLIP_MAX_LNG):
            return
        norm = normalize_text(name)
        if len(norm) < 2:
            return
        if is_duplicate(norm, lat, lng, 350.0 if cat == "ROAD" else 280.0):
            return
        seen_ids.add(pid)
        register(norm, lat, lng)
        new_rows.append({
            "id": pid,
            "primary_name": name.strip(),
            "name_mni": name_mni.strip(),
            "norm_name": norm,
            "phonetic_key": phonetic_text(name),
            "locality": locality.strip(),
            "alt_names": " | ".join(a for a in alts if a and a.lower() != name.lower()),
            "category": cat,
            "osm_tag": osm_tag,
            "lat": round(lat, 6),
            "lng": round(lng, 6),
            "priority": prio,
        })
        if bucket == "pt":
            added_points += 1
        elif bucket == "poly":
            added_polys += 1
        else:
            added_roads += 1

    # 1. GeoPackage points
    for osm_id, name, highway, address, is_in, place, other_raw, blob in gpkg_conn.execute(
        "SELECT osm_id, name, highway, address, is_in, place, other_tags, geom FROM points WHERE name IS NOT NULL AND trim(name) != ''"
    ):
        pt = parse_point(blob)
        if pt is None:
            continue
        tags = parse_hstore(other_raw)
        clean_name = (tags.get("name:en") or name).strip()
        cls = classify_place_from_tags(
            clean_name, place, highway, None, None, None, None, None, None, None, None, None, None, tags
        )
        if cls is None:
            continue
        cat, osm_tag, prio = cls
        alts = []
        for k in ("name", "official_name", "alt_name", "loc_name", "short_name"):
            v = (tags.get(k) or "").strip()
            if v and v.lower() != clean_name.lower():
                alts.append(v)
        loc = extract_locality(clean_name, tags, is_in or address)
        mni = (tags.get("name:mni") or "").strip()
        try_add(f"osm:n:{osm_id}", clean_name, mni, alts, loc, cat, osm_tag, pt[0], pt[1], prio, "pt")

    # 2. GeoPackage multipolygons (centroids)
    for (
        osm_id,
        osm_way_id,
        name,
        aeroway,
        amenity,
        building,
        historic,
        landuse,
        leisure,
        natural,
        office,
        place,
        shop,
        tourism,
        other_raw,
        blob,
    ) in gpkg_conn.execute(
        """
        SELECT osm_id, osm_way_id, name, aeroway, amenity, building, historic,
               landuse, leisure, natural, office, place, shop, tourism, other_tags, geom
        FROM multipolygons
        WHERE name IS NOT NULL AND trim(name) != ''
        """
    ):
        outers = parse_multipolygon_outers(blob)
        if not outers:
            continue
        lat, lng = centroid_of(outers[0])
        tags = parse_hstore(other_raw)
        clean_name = (tags.get("name:en") or name).strip()
        cls = classify_place_from_tags(
            clean_name, place, None, amenity, building, leisure, tourism, aeroway, natural, landuse, office, shop, historic, tags
        )
        if cls is None:
            continue
        cat, osm_tag, prio = cls
        alts = []
        for k in ("name", "official_name", "alt_name", "loc_name", "short_name"):
            v = (tags.get(k) or "").strip()
            if v and v.lower() != clean_name.lower():
                alts.append(v)
        loc = extract_locality(clean_name, tags)
        mni = (tags.get("name:mni") or "").strip()
        pid = f"osm:w:{osm_way_id}" if osm_way_id else f"osm:r:{osm_id}"
        try_add(pid, clean_name, mni, alts, loc, cat, osm_tag, lat, lng, prio, "poly")

    # 3. GeoPackage named roads (midpoint)
    for osm_id, name, highway, other_raw, blob in gpkg_conn.execute(
        "SELECT osm_id, name, highway, other_tags, geom FROM lines WHERE name IS NOT NULL AND trim(name) != '' AND highway IS NOT NULL"
    ):
        pts = parse_linestring(blob)
        if len(pts) < 2:
            continue
        mid = pts[len(pts) // 2]
        tags = parse_hstore(other_raw)
        clean_name = (tags.get("name:en") or name).strip()
        cls = classify_place_from_tags(
            clean_name, None, highway, None, None, None, None, None, None, None, None, None, None, tags
        )
        if cls is None:
            continue
        cat, osm_tag, prio = cls
        alts = []
        for k in ("name", "alt_name", "ref"):
            v = (tags.get(k) or "").strip()
            if v and v.lower() != clean_name.lower():
                alts.append(v)
        loc = extract_locality(clean_name, tags)
        mni = (tags.get("name:mni") or "").strip()
        try_add(f"osm:w:{osm_id}", clean_name, mni, alts, loc, cat, osm_tag, mid[0], mid[1], prio, "road")

    all_rows = existing_rows + new_rows
    tmp_path = places_path.with_suffix(".db.tmp")
    if tmp_path.exists():
        tmp_path.unlink()

    pconn = sqlite3.connect(str(tmp_path))
    pconn.execute("PRAGMA journal_mode=OFF")
    pconn.execute("PRAGMA synchronous=OFF")
    pconn.executescript(
        """
        CREATE TABLE meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE places (
            id TEXT PRIMARY KEY,
            primary_name TEXT NOT NULL,
            name_mni TEXT NOT NULL DEFAULT '',
            norm_name TEXT NOT NULL,
            phonetic_key TEXT NOT NULL,
            locality TEXT NOT NULL DEFAULT '',
            alt_names TEXT NOT NULL DEFAULT '',
            category TEXT NOT NULL,
            osm_tag TEXT NOT NULL DEFAULT '',
            lat REAL NOT NULL,
            lng REAL NOT NULL,
            priority INTEGER NOT NULL DEFAULT 50
        );

        CREATE VIRTUAL TABLE places_fts USING fts5(
            primary_name,
            alt_names,
            locality,
            norm_name,
            phonetic_key,
            content='places',
            content_rowid='rowid',
            tokenize='unicode61 remove_diacritics 2'
        );

        CREATE VIRTUAL TABLE places_trigram USING fts5(
            norm_name,
            alt_names,
            content='places',
            content_rowid='rowid',
            tokenize='trigram'
        );
        """
    )

    pconn.executemany(
        """
        INSERT INTO places
        (id, primary_name, name_mni, norm_name, phonetic_key, locality, alt_names, category, osm_tag, lat, lng, priority)
        VALUES (:id, :primary_name, :name_mni, :norm_name, :phonetic_key, :locality, :alt_names, :category, :osm_tag, :lat, :lng, :priority)
        """,
        all_rows,
    )
    pconn.execute("INSERT INTO places_fts(places_fts) VALUES('rebuild')")
    pconn.execute("INSERT INTO places_trigram(places_trigram) VALUES('rebuild')")
    pconn.executescript(
        """
        CREATE INDEX idx_places_cat ON places(category);
        CREATE INDEX idx_places_lat_lng ON places(lat, lng);
        CREATE INDEX idx_places_norm ON places(norm_name);
        """
    )

    now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    pconn.executemany(
        "INSERT INTO meta (key, value) VALUES (?, ?)",
        [
            ("source", f"manipur-latest.osm.pbf + wikidata + indiapost_pins + gpkg_2026-12-25 (+{len(new_rows)})"),
            ("boundary", "OSM relation/2027869 (Manipur) + BBBike GeoPackage 93.102,24.137..95.132,25.576"),
            ("extracted_at", now_iso),
            ("count", str(len(all_rows))),
        ],
    )
    pconn.commit()
    pconn.close()

    os.replace(tmp_path, places_path)
    sz_mb = places_path.stat().st_size / (1024 * 1024)
    print(
        f"  Enriched {places_path.name} ({sz_mb:.2f} MB) in {time.monotonic() - t0:.2f}s: "
        f"kept={kept_existing}, +{added_points} pts, +{added_polys} polys, +{added_roads} roads "
        f"-> total={len(all_rows):,}"
    )
    return {
        "kept": kept_existing,
        "added_points": added_points,
        "added_polys": added_polys,
        "added_roads": added_roads,
        "total": len(all_rows),
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Import BBBike OSM GeoPackage into dev-server SQLite DBs.")
    ap.add_argument("--gpkg", default=str(DEFAULT_GPKG), help="Path to .gpkg file")
    ap.add_argument("--map-out", default=str(DEFAULT_MAP_DB), help="Output vector map + routing graph DB")
    ap.add_argument("--places-out", default=str(DEFAULT_PLACES_DB), help="Output/enrich places DB")
    ap.add_argument("--skip-places", action="store_true", help="Do not touch manipur_places.db")
    args = ap.parse_args()

    gpkg_path = Path(args.gpkg)
    if not gpkg_path.exists():
        print(f"ERROR: GeoPackage not found: {gpkg_path}", file=sys.stderr)
        return 1

    print(f"Opening {gpkg_path.name} ({gpkg_path.stat().st_size / (1024*1024):.1f} MB)...")
    gconn = sqlite3.connect(f"file:{gpkg_path}?mode=ro", uri=True)
    try:
        map_counts = build_map_db(gconn, Path(args.map_out))
        print("  Map DB counts:", json.dumps(map_counts, sort_keys=True))
        if not args.skip_places:
            place_counts = enrich_places_db(gconn, Path(args.places_out))
            print("  Places DB counts:", json.dumps(place_counts, sort_keys=True))
    finally:
        gconn.close()
    print("Done!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
