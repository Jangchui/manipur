#!/usr/bin/env python3
"""
Stream an OpenStreetMap .osm.pbf extract (e.g., Geofabrik north-eastern-zone-latest.osm.pbf)
and build a lightweight, offline, FTS5 + trigram searchable SQLite database strictly
scoped to Manipur state: dev-server/data/manipur_places.db.

Zero external dependencies — uses Python standard library only!
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import re
import sqlite3
import struct
import sys
import time
import unicodedata
import zlib
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

# Default bounding box around Manipur state (expanded slightly for safety; polygon filters exact)
BBOX_MIN_LAT = 23.75
BBOX_MAX_LAT = 25.75
BBOX_MIN_LNG = 92.90
BBOX_MAX_LNG = 94.85

NAME_KEYS = (
    "name:en",
    "name",
    "official_name",
    "alt_name",
    "loc_name",
    "old_name",
    "short_name",
    "name:mni",
)

# ---------------------------------------------------------------------------
# Normalization & Manipuri/Indian phonetic key (handles transliteration variants)
# ---------------------------------------------------------------------------

_NON_ALNUM_RE = re.compile(r"[^a-z0-9\s]+")
_SPACE_RE = re.compile(r"\s+")


def normalize_text(text: str) -> str:
    if not text:
        return ""
    s = unicodedata.normalize("NFKD", text)
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    s = s.lower()
    s = s.replace("&", " and ")
    s = _NON_ALNUM_RE.sub(" ", s)
    return _SPACE_RE.sub(" ", s).strip()


def phonetic_word(word: str) -> str:
    w = normalize_text(word)
    if not w:
        return ""
    # Common spelling variants in Manipur / NE India Romanization
    w = w.replace("bazaar", "bazar").replace("bazaars", "bazar")
    w = w.replace("keithel", "kethel").replace("keithal", "kethel")
    w = w.replace("ph", "f").replace("sh", "s").replace("ch", "z").replace("zh", "z")
    w = w.replace("kh", "k").replace("gh", "g").replace("bh", "b").replace("dh", "d").replace("th", "t")
    w = w.replace("ee", "i").replace("oo", "u").replace("aa", "a").replace("ei", "i").replace("ai", "a")
    w = w.replace("ey", "i").replace("ay", "a").replace("y", "i").replace("w", "v").replace("q", "k")
    w = w.replace("j", "z").replace("c", "k").replace("e", "i").replace("o", "u")
    # Collapse consecutive duplicate chars (e.g. "lall" -> "lal")
    out = []
    for ch in w:
        if not out or out[-1] != ch:
            out.append(ch)
    return "".join(out)


def phonetic_text(text: str) -> str:
    norm = normalize_text(text)
    if not norm:
        return ""
    return " ".join(phonetic_word(tok) for tok in norm.split() if tok)


# ---------------------------------------------------------------------------
# Fast point-in-polygon check for Manipur state boundary
# ---------------------------------------------------------------------------

def load_boundary_rings(path: Path) -> list[list[tuple[float, float]]]:
    data = json.loads(path.read_text(encoding="utf-8"))
    obj = data[0] if isinstance(data, list) else data
    geom = obj.get("geojson", obj)
    gtype = geom.get("type")
    coords = geom.get("coordinates", [])
    rings: list[list[tuple[float, float]]] = []
    if gtype == "Polygon" and coords:
        rings.append([(float(p[0]), float(p[1])) for p in coords[0]])
    elif gtype == "MultiPolygon":
        for poly in coords:
            if poly:
                rings.append([(float(p[0]), float(p[1])) for p in poly[0]])
    return rings


def _point_in_ring(lng: float, lat: float, ring: list[tuple[float, float]]) -> bool:
    inside = False
    n = len(ring)
    j = n - 1
    for i in range(n):
        xi, yi = ring[i]
        xj, yj = ring[j]
        if ((yi > lat) != (yj > lat)) and (lng < (xj - xi) * (lat - yi) / ((yj - yi) or 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def make_inside_manipur(boundary_path: Path | None):
    if boundary_path and boundary_path.exists():
        rings = load_boundary_rings(boundary_path)
        if rings:
            # Simplify very dense rings slightly by stride=2? Actually keep full rings for accuracy,
            # prefilter with bbox first so 99% of NE India points skip polygon check!
            min_lng = min(p[0] for r in rings for p in r) - 0.01
            max_lng = max(p[0] for r in rings for p in r) + 0.01
            min_lat = min(p[1] for r in rings for p in r) - 0.01
            max_lat = max(p[1] for r in rings for p in r) + 0.01

            def _inside(lat: float, lng: float) -> bool:
                if lat < min_lat or lat > max_lat or lng < min_lng or lng > max_lng:
                    return False
                return any(_point_in_ring(lng, lat, r) for r in rings)

            return _inside

    def _bbox_inside(lat: float, lng: float) -> bool:
        return BBOX_MIN_LAT <= lat <= BBOX_MAX_LAT and BBOX_MIN_LNG <= lng <= BBOX_MAX_LNG

    return _bbox_inside


# ---------------------------------------------------------------------------
# Minimal, ultra-fast pure-Python protobuf / OSM PBF wire decoder
# ---------------------------------------------------------------------------

def read_varint(buf: memoryview | bytes, pos: int, end: int) -> tuple[int, int]:
    val = 0
    shift = 0
    while pos < end:
        b = buf[pos]
        pos += 1
        val |= (b & 0x7F) << shift
        if b < 0x80:
            return val, pos
        shift += 7
    raise EOFError("Truncated varint")


def zigzag(n: int) -> int:
    return (n >> 1) ^ -(n & 1)


def skip_field(buf: memoryview | bytes, pos: int, end: int, wire: int) -> int:
    if wire == 0:
        while pos < end and buf[pos] >= 0x80:
            pos += 1
        return pos + 1
    if wire == 1:
        return pos + 8
    if wire == 2:
        ln, pos = read_varint(buf, pos, end)
        return pos + ln
    if wire == 5:
        return pos + 4
    raise ValueError(f"Unsupported wire type {wire}")


def iter_packed_varints(buf: memoryview | bytes, start: int, end: int):
    pos = start
    while pos < end:
        v, pos = read_varint(buf, pos, end)
        yield v


def iter_pbf_blocks(pbf_path: Path):
    with pbf_path.open("rb") as f:
        while True:
            hdr_len_bytes = f.read(4)
            if not hdr_len_bytes:
                break
            hdr_len = struct.unpack(">I", hdr_len_bytes)[0]
            hdr_raw = f.read(hdr_len)
            btype = b""
            datasize = 0
            pos = 0
            end = len(hdr_raw)
            while pos < end:
                tag, pos = read_varint(hdr_raw, pos, end)
                fnum, wire = tag >> 3, tag & 7
                if fnum == 1 and wire == 2:
                    ln, pos = read_varint(hdr_raw, pos, end)
                    btype = hdr_raw[pos:pos + ln]
                    pos += ln
                elif fnum == 3 and wire == 0:
                    datasize, pos = read_varint(hdr_raw, pos, end)
                else:
                    pos = skip_field(hdr_raw, pos, end, wire)
            blob_raw = f.read(datasize)
            if btype != b"OSMData":
                continue
            pos = 0
            end = len(blob_raw)
            raw_bytes = None
            zlib_bytes = None
            while pos < end:
                tag, pos = read_varint(blob_raw, pos, end)
                fnum, wire = tag >> 3, tag & 7
                if fnum == 1 and wire == 2:
                    ln, pos = read_varint(blob_raw, pos, end)
                    raw_bytes = blob_raw[pos:pos + ln]
                    pos += ln
                elif fnum == 3 and wire == 2:
                    ln, pos = read_varint(blob_raw, pos, end)
                    zlib_bytes = blob_raw[pos:pos + ln]
                    pos += ln
                else:
                    pos = skip_field(blob_raw, pos, end, wire)
            if raw_bytes is not None:
                yield raw_bytes
            elif zlib_bytes is not None:
                yield zlib.decompress(zlib_bytes)


def parse_stringtable(buf: bytes, start: int, end: int) -> list[str]:
    strings: list[str] = []
    pos = start
    while pos < end:
        tag, pos = read_varint(buf, pos, end)
        fnum, wire = tag >> 3, tag & 7
        if fnum == 1 and wire == 2:
            ln, pos = read_varint(buf, pos, end)
            strings.append(buf[pos:pos + ln].decode("utf-8", errors="replace"))
            pos += ln
        else:
            pos = skip_field(buf, pos, end, wire)
    return strings


def parse_primitive_block(block: bytes):
    pos = 0
    end = len(block)
    st: list[str] = []
    groups: list[tuple[int, int]] = []
    granularity = 100
    lat_offset = 0
    lon_offset = 0
    while pos < end:
        tag, pos = read_varint(block, pos, end)
        fnum, wire = tag >> 3, tag & 7
        if fnum == 1 and wire == 2:
            ln, pos = read_varint(block, pos, end)
            st = parse_stringtable(block, pos, pos + ln)
            pos += ln
        elif fnum == 2 and wire == 2:
            ln, pos = read_varint(block, pos, end)
            groups.append((pos, pos + ln))
            pos += ln
        elif fnum == 17 and wire == 0:
            granularity, pos = read_varint(block, pos, end)
        elif fnum == 19 and wire == 0:
            lat_offset, pos = read_varint(block, pos, end)
        elif fnum == 20 and wire == 0:
            lon_offset, pos = read_varint(block, pos, end)
        else:
            pos = skip_field(block, pos, end, wire)
    return st, groups, granularity, lat_offset, lon_offset


def parse_dense_nodes(buf: bytes, start: int, end: int, st: list[str], granularity: int, lat_off: int, lon_off: int):
    """Yield (node_id, lat, lng, tags_dict_or_None) for dense nodes."""
    ids_span = lat_span = lon_span = kv_span = None
    pos = start
    while pos < end:
        tag, pos = read_varint(buf, pos, end)
        fnum, wire = tag >> 3, tag & 7
        if wire == 2:
            ln, pos = read_varint(buf, pos, end)
            if fnum == 1:
                ids_span = (pos, pos + ln)
            elif fnum == 8:
                lat_span = (pos, pos + ln)
            elif fnum == 9:
                lon_span = (pos, pos + ln)
            elif fnum == 10:
                kv_span = (pos, pos + ln)
            pos += ln
        else:
            pos = skip_field(buf, pos, end, wire)

    if not (ids_span and lat_span and lon_span):
        return

    ids_it = iter_packed_varints(buf, ids_span[0], ids_span[1])
    lat_it = iter_packed_varints(buf, lat_span[0], lat_span[1])
    lon_it = iter_packed_varints(buf, lon_span[0], lon_span[1])
    kv_it = iter_packed_varints(buf, kv_span[0], kv_span[1]) if kv_span else None

    nid = 0
    rlat = 0
    rlon = 0
    for di, dla, dlo in zip(ids_it, lat_it, lon_it):
        nid += zigzag(di)
        rlat += zigzag(dla)
        rlon += zigzag(dlo)
        lat = 1e-9 * (lat_off + granularity * rlat)
        lng = 1e-9 * (lon_off + granularity * rlon)
        tags = None
        if kv_it is not None:
            while True:
                try:
                    k_idx = next(kv_it)
                except StopIteration:
                    break
                if k_idx == 0:
                    break
                try:
                    v_idx = next(kv_it)
                except StopIteration:
                    break
                if tags is None:
                    tags = {}
                tags[st[k_idx]] = st[v_idx]
        yield nid, lat, lng, tags


def parse_single_node(buf: bytes, start: int, end: int, st: list[str], granularity: int, lat_off: int, lon_off: int):
    pos = start
    nid = 0
    rlat = 0
    rlon = 0
    keys: list[int] = []
    vals: list[int] = []
    while pos < end:
        tag, pos = read_varint(buf, pos, end)
        fnum, wire = tag >> 3, tag & 7
        if fnum == 1 and wire == 0:
            nid, pos = read_varint(buf, pos, end)
        elif fnum == 2 and wire == 2:
            ln, pos = read_varint(buf, pos, end)
            keys.extend(iter_packed_varints(buf, pos, pos + ln))
            pos += ln
        elif fnum == 3 and wire == 2:
            ln, pos = read_varint(buf, pos, end)
            vals.extend(iter_packed_varints(buf, pos, pos + ln))
            pos += ln
        elif fnum == 8 and wire == 0:
            v, pos = read_varint(buf, pos, end)
            rlat = zigzag(v)
        elif fnum == 9 and wire == 0:
            v, pos = read_varint(buf, pos, end)
            rlon = zigzag(v)
        else:
            pos = skip_field(buf, pos, end, wire)
    lat = 1e-9 * (lat_off + granularity * rlat)
    lng = 1e-9 * (lon_off + granularity * rlon)
    tags = {st[k]: st[v] for k, v in zip(keys, vals)} if keys else None
    return nid, lat, lng, tags


def parse_way(buf: bytes, start: int, end: int, st: list[str]):
    pos = start
    wid = 0
    keys: list[int] = []
    vals: list[int] = []
    refs: list[int] = []
    while pos < end:
        tag, pos = read_varint(buf, pos, end)
        fnum, wire = tag >> 3, tag & 7
        if fnum == 1 and wire == 0:
            wid, pos = read_varint(buf, pos, end)
        elif fnum == 2 and wire == 2:
            ln, pos = read_varint(buf, pos, end)
            keys.extend(iter_packed_varints(buf, pos, pos + ln))
            pos += ln
        elif fnum == 3 and wire == 2:
            ln, pos = read_varint(buf, pos, end)
            vals.extend(iter_packed_varints(buf, pos, pos + ln))
            pos += ln
        elif fnum == 8 and wire == 2:
            ln, pos = read_varint(buf, pos, end)
            cur = 0
            for d in iter_packed_varints(buf, pos, pos + ln):
                cur += zigzag(d)
                refs.append(cur)
            pos += ln
        else:
            pos = skip_field(buf, pos, end, wire)
    if not keys:
        return wid, None, refs
    tags = {st[k]: st[v] for k, v in zip(keys, vals)}
    return wid, tags, refs


# ---------------------------------------------------------------------------
# Feature classification & priority ranking
# ---------------------------------------------------------------------------

def classify_feature(tags: dict[str, str]) -> tuple[str, str, int] | None:
    """Return (category, osm_tag, priority) if relevant for ride pickup/drop search."""
    has_name = any(tags.get(k) for k in ("name", "name:en", "official_name", "alt_name", "loc_name"))
    if not has_name:
        return None

    place = tags.get("place", "").lower()
    if place in ("city",):
        return ("CITY", f"place={place}", 100)
    if place in ("town",):
        return ("TOWN", f"place={place}", 92)
    if place in ("district", "county", "state"):
        return ("LOCALITY", f"place={place}", 85)
    if place in ("suburb", "quarter", "neighbourhood", "neighborhood"):
        return ("LOCALITY", f"place={place}", 82)
    if place in ("village",):
        return ("VILLAGE", f"place={place}", 78)
    if place in ("hamlet", "locality", "isolated_dwelling", "farm"):
        return ("VILLAGE", f"place={place}", 70)

    aeroway = tags.get("aeroway", "").lower()
    if aeroway in ("aerodrome", "terminal"):
        return ("AIRPORT", f"aeroway={aeroway}", 98)
    if aeroway in ("helipad",):
        return ("AIRPORT", f"aeroway={aeroway}", 66)

    railway = tags.get("railway", "").lower()
    if railway in ("station", "halt"):
        return ("TRANSIT", f"railway={railway}", 88)

    education = tags.get("education", "").lower()
    if education in ("university", "college"):
        return ("SCHOOL", f"education={education}", 84)
    if education:
        return ("SCHOOL", f"education={education}", 68)

    amenity = tags.get("amenity", "").lower()
    healthcare = tags.get("healthcare", "").lower()
    if amenity == "hospital" or healthcare == "hospital":
        return ("HOSPITAL", "amenity=hospital", 90)
    if amenity in ("clinic", "doctors", "pharmacy") or healthcare in ("clinic", "pharmacy", "centre", "doctor"):
        return ("HOSPITAL", f"amenity={amenity or healthcare}", 66)
    if amenity in ("university",):
        return ("SCHOOL", "amenity=university", 90)
    if amenity in ("college",):
        return ("SCHOOL", "amenity=college", 84)
    if amenity in ("school", "kindergarten", "training"):
        return ("SCHOOL", f"amenity={amenity}", 68)
    if amenity in ("marketplace", "market"):
        return ("MARKET", "amenity=marketplace", 86)
    if amenity in ("bus_station",):
        return ("TRANSIT", "amenity=bus_station", 86)
    if amenity in ("bus_stop",):
        return ("TRANSIT", "amenity=bus_stop", 60)
    if amenity in ("police", "courthouse", "townhall", "post_office", "fire_station"):
        return ("GOVT", f"amenity={amenity}", 76)
    if amenity in ("place_of_worship",):
        return ("TEMPLE", "amenity=place_of_worship", 72)
    if amenity in ("bank", "atm"):
        return ("BANK", f"amenity={amenity}", 58)
    if amenity in ("fuel",):
        return ("FUEL", "amenity=fuel", 62)
    if amenity in ("restaurant", "cafe", "fast_food", "food_court"):
        return ("FOOD", f"amenity={amenity}", 56)
    if amenity in ("community_centre", "library", "cinema", "theatre"):
        return ("LANDMARK", f"amenity={amenity}", 65)
    if amenity:
        return ("OSM_PLACE", f"amenity={amenity}", 50)

    tourism = tags.get("tourism", "").lower()
    if tourism in ("hotel", "guest_house", "hostel", "motel", "resort"):
        return ("HOTEL", f"tourism={tourism}", 70)
    if tourism in ("attraction", "museum", "viewpoint", "monument", "memorial", "theme_park"):
        return ("LANDMARK", f"tourism={tourism}", 78)
    if tourism:
        return ("LANDMARK", f"tourism={tourism}", 55)

    historic = tags.get("historic", "").lower()
    if historic:
        return ("LANDMARK", f"historic={historic}", 74)

    leisure = tags.get("leisure", "").lower()
    if leisure in ("stadium", "sports_centre", "park", "playground", "garden", "ground"):
        return ("LANDMARK", f"leisure={leisure}", 68)
    if leisure:
        return ("LANDMARK", f"leisure={leisure}", 55)

    natural = tags.get("natural", "").lower()
    if natural in ("peak", "water", "lake", "waterfall", "spring", "cave_entrance", "hot_spring"):
        return ("LANDMARK", f"natural={natural}", 64)

    landuse = tags.get("landuse", "").lower()
    if landuse in ("residential", "commercial", "industrial", "institutional", "retail", "education"):
        return ("LOCALITY", f"landuse={landuse}", 62)

    man_made = tags.get("man_made", "").lower()
    if man_made in ("bridge", "tower", "monument", "water_works"):
        return ("LANDMARK", f"man_made={man_made}", 60)

    military = tags.get("military", "").lower()
    if military in ("base", "barracks", "office"):
        return ("GOVT", f"military={military}", 62)

    office = tags.get("office", "").lower()
    if office in ("government", "administrative"):
        return ("GOVT", f"office={office}", 78)
    if office:
        return ("GOVT", f"office={office}", 58)

    shop = tags.get("shop", "").lower()
    if shop in ("mall", "department_store", "supermarket"):
        return ("MARKET", f"shop={shop}", 76)
    if shop:
        return ("SHOP", f"shop={shop}", 50)

    public_transport = tags.get("public_transport", "").lower()
    if public_transport in ("station", "stop_position", "platform"):
        return ("TRANSIT", f"public_transport={public_transport}", 58)

    highway = tags.get("highway", "").lower()
    if highway in ("bus_stop",):
        return ("TRANSIT", "highway=bus_stop", 60)
    if highway in ("trunk", "primary", "secondary", "tertiary"):
        return ("ROAD", f"highway={highway}", 64)
    if highway in ("unclassified", "residential", "living_street", "pedestrian", "service"):
        return ("ROAD", f"highway={highway}", 48)

    building = tags.get("building", "").lower()
    if building in ("hospital", "university", "college", "school", "train_station", "transportation"):
        return ("LANDMARK", f"building={building}", 66)
    if building and building != "yes":
        return ("OSM_PLACE", f"building={building}", 45)
    if building == "yes":
        return ("OSM_PLACE", "building=yes", 42)

    return None


def extract_names_and_locality(tags: dict[str, str]) -> tuple[str, str, list[str], str]:
    primary = (tags.get("name:en") or tags.get("name") or tags.get("official_name") or tags.get("alt_name") or "").strip()
    name_mni = (tags.get("name:mni") or "").strip()
    alts: list[str] = []
    seen = {primary.lower()}
    for k in NAME_KEYS:
        raw = (tags.get(k) or "").strip()
        if not raw:
            continue
        for part in re.split(r"[;,/]+", raw):
            p = part.strip()
            if p and p.lower() not in seen:
                alts.append(p)
                seen.add(p.lower())

    loc_parts: list[str] = []
    seen_loc: set[str] = set()
    for k in ("addr:suburb", "addr:neighbourhood", "addr:street", "addr:village", "addr:town", "addr:city", "addr:subdistrict", "addr:district", "is_in"):
        raw = (tags.get(k) or "").strip()
        if not raw:
            continue
        for seg in raw.split(","):
            s = seg.strip()
            if s and s.lower() not in seen_loc and s.lower() != primary.lower() and s.lower() != "india":
                loc_parts.append(s)
                seen_loc.add(s.lower())
    locality = ", ".join(loc_parts[:3])
    return primary, name_mni, alts, locality


def haversine_m(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


def _clean_locality_typos(locality: str) -> str:
    if not locality:
        return ""
    s = re.sub(r"\bImpal\b", "Imphal", locality, flags=re.IGNORECASE)
    return s


def _classify_wikidata_instance(inst: str) -> tuple[str, int]:
    low = (inst or "").lower()
    if any(k in low for k in ("city",)):
        return ("CITY", 96)
    if any(k in low for k in ("town", "municipality", "nagar panchayat")):
        return ("TOWN", 90)
    if any(k in low for k in ("airport", "aerodrome")):
        return ("AIRPORT", 96)
    if any(k in low for k in ("railway station",)):
        return ("TRANSIT", 86)
    if any(k in low for k in ("hospital", "medical college", "health")):
        return ("HOSPITAL", 86)
    if any(k in low for k in ("university",)):
        return ("SCHOOL", 88)
    if any(k in low for k in ("college", "school", "academy", "institute")):
        return ("SCHOOL", 76)
    if any(k in low for k in ("market", "bazaar", "bazar")):
        return ("MARKET", 82)
    if any(k in low for k in ("temple", "church", "mosque", "monastery", "shrine", "synagogue")):
        return ("TEMPLE", 74)
    if any(k in low for k in ("hotel", "resort")):
        return ("HOTEL", 70)
    if any(k in low for k in ("stadium", "park", "museum", "memorial", "monument", "fort", "palace", "lake", "waterfall", "mountain", "peak", "hill", "cave", "national park", "wildlife sanctuary")):
        return ("LANDMARK", 76)
    if any(k in low for k in ("village", "hamlet", "human settlement", "census town", "locality")):
        return ("VILLAGE", 76)
    if any(k in low for k in ("district", "subdistrict", "block", "tehsil", "neighbourhood", "suburb")):
        return ("LOCALITY", 80)
    if any(k in low for k in ("government", "court", "assembly", "office", "constituency")):
        return ("GOVT", 68)
    return ("OSM_PLACE", 56)


def load_wikidata_places(paths: list[Path], inside_manipur) -> list[dict]:
    items_by_qid: dict[str, dict] = {}
    coord_re = re.compile(r"Point\(\s*([+-]?\d+(?:\.\d+)?)\s+([+-]?\d+(?:\.\d+)?)\s*\)")
    for wp in paths:
        if not wp.exists():
            continue
        data = json.loads(wp.read_text(encoding="utf-8"))
        for b in (data.get("results") or {}).get("bindings") or []:
            uri = (b.get("item") or {}).get("value", "")
            qid = uri.rsplit("/", 1)[-1]
            if not qid.startswith("Q"):
                continue
            label = ((b.get("itemLabel") or {}).get("value") or "").strip()
            # Skip raw Q-ids with no English label
            if not label or re.fullmatch(r"Q\d+", label):
                continue
            cval = ((b.get("coord") or {}).get("value") or "").strip()
            m = coord_re.search(cval)
            if not m:
                continue
            lng = float(m.group(1))
            lat = float(m.group(2))
            if not inside_manipur(lat, lng):
                continue
            inst = ((b.get("instanceLabel") or {}).get("value") or "").strip()
            # Skip administrative/non-place entities like constituencies, species, battles, events
            inst_low = inst.lower()
            if any(skip in inst_low for skip in (
                "battle", "conflict", "election", "assembly constituency", "lok sabha",
                "film", "album", "person", "human", "organisation", "organization",
                "political party", "riot", "attack", "massacre", "earthquake",
                "highway", "state of india", "road in",
            )):
                continue
            mni = ((b.get("mniLabel") or {}).get("value") or "").strip()
            alt = ((b.get("alt") or {}).get("value") or "").strip()
            dist = ((b.get("districtLabel") or {}).get("value") or "").strip()
            if dist and re.fullmatch(r"Q\d+", dist):
                dist = ""
            cat, prio = _classify_wikidata_instance(inst)

            rec = items_by_qid.get(qid)
            if rec is None:
                rec = {
                    "id": f"wd:{qid}",
                    "primary_name": label,
                    "name_mni": mni,
                    "alts": [],
                    "locality": f"{dist}, Manipur" if dist and "manipur" not in dist.lower() else (dist or ""),
                    "category": cat,
                    "osm_tag": f"wikidata={inst[:40]}",
                    "lat": round(lat, 6),
                    "lng": round(lng, 6),
                    "priority": prio,
                    "source_tag": "wikidata",
                }
                items_by_qid[qid] = rec
            else:
                if not rec["name_mni"] and mni:
                    rec["name_mni"] = mni
                if not rec["locality"] and dist:
                    rec["locality"] = f"{dist}, Manipur" if "manipur" not in dist.lower() else dist
                if prio > rec["priority"]:
                    rec["category"] = cat
                    rec["priority"] = prio
                    rec["osm_tag"] = f"wikidata={inst[:40]}"
            if alt and alt.lower() != label.lower() and alt.lower() not in {a.lower() for a in rec["alts"]}:
                rec["alts"].append(alt)
    return list(items_by_qid.values())


def load_postal_enrichment(csv_path: Path | None) -> dict[str, tuple[str, str]]:
    """Map normalized Manipur place name -> (pincode, District Title)."""
    mapping: dict[str, tuple[str, str]] = {}
    if not csv_path or not csv_path.exists():
        return mapping
    suffix_re = re.compile(r"\s+(b\.?o\.?|s\.?o\.?|h\.?o\.?|g\.?p\.?o\.?)$", re.IGNORECASE)
    with csv_path.open(newline="", encoding="utf-8", errors="replace") as f:
        for r in csv.DictReader(f):
            st = (r.get("StateName") or r.get("statename") or "").upper()
            pc = (r.get("Pincode") or r.get("pincode") or "").strip()
            if "MANIPUR" not in st or not pc.startswith("795"):
                continue
            office = (r.get("OfficeName") or r.get("officename") or "").strip()
            office_clean = suffix_re.sub("", office).strip()
            norm = normalize_text(office_clean)
            if len(norm) < 3:
                continue
            district = (r.get("District") or r.get("district") or "").strip().title()
            if norm not in mapping:
                mapping[norm] = (pc, district)
    return mapping


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pbf", required=True, help="Path to .osm.pbf file")
    ap.add_argument("--boundary", default="", help="Optional Nominatim GeoJSON polygon JSON file for Manipur")
    ap.add_argument("--wikidata", action="append", default=[], help="Optional Wikidata SPARQL JSON file(s) to merge")
    ap.add_argument("--post-csv", default="", help="Optional India Post CSV for PIN code + district enrichment only")
    ap.add_argument("--out", default="dev-server/data/manipur_places.db", help="Output SQLite DB path")
    args = ap.parse_args()

    pbf_path = Path(args.pbf)
    boundary_path = Path(args.boundary) if args.boundary else None
    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)

    inside_manipur = make_inside_manipur(boundary_path)
    t0 = time.monotonic()

    print(f"Pass 1: scanning named nodes & ways in {pbf_path.name} ...")
    raw_places: list[dict] = []
    pending_ways: list[tuple[int, str, str, list[str], str, str, str, int, list[int]]] = []
    needed_node_ids: set[int] = set()
    node_count = 0
    way_count = 0

    for block in iter_pbf_blocks(pbf_path):
        st, groups, gran, lat_off, lon_off = parse_primitive_block(block)
        for gstart, gend in groups:
            pos = gstart
            while pos < gend:
                tag, pos = read_varint(block, pos, gend)
                fnum, wire = tag >> 3, tag & 7
                if fnum == 2 and wire == 2:  # DenseNodes
                    ln, pos = read_varint(block, pos, gend)
                    for nid, lat, lng, tags in parse_dense_nodes(block, pos, pos + ln, st, gran, lat_off, lon_off):
                        node_count += 1
                        if tags and inside_manipur(lat, lng):
                            cls = classify_feature(tags)
                            if cls:
                                primary, name_mni, alts, locality = extract_names_and_locality(tags)
                                if primary:
                                    cat, osm_tag, prio = cls
                                    raw_places.append({
                                        "id": f"osm:n:{nid}",
                                        "primary_name": primary,
                                        "name_mni": name_mni,
                                        "alts": alts,
                                        "locality": locality,
                                        "category": cat,
                                        "osm_tag": osm_tag,
                                        "lat": round(lat, 6),
                                        "lng": round(lng, 6),
                                        "priority": prio,
                                    })
                    pos += ln
                elif fnum == 1 and wire == 2:  # Single Node
                    ln, pos = read_varint(block, pos, gend)
                    nid, lat, lng, tags = parse_single_node(block, pos, pos + ln, st, gran, lat_off, lon_off)
                    node_count += 1
                    if tags and inside_manipur(lat, lng):
                        cls = classify_feature(tags)
                        if cls:
                            primary, name_mni, alts, locality = extract_names_and_locality(tags)
                            if primary:
                                cat, osm_tag, prio = cls
                                raw_places.append({
                                    "id": f"osm:n:{nid}",
                                    "primary_name": primary,
                                    "name_mni": name_mni,
                                    "alts": alts,
                                    "locality": locality,
                                    "category": cat,
                                    "osm_tag": osm_tag,
                                    "lat": round(lat, 6),
                                    "lng": round(lng, 6),
                                    "priority": prio,
                                })
                    pos += ln
                elif fnum == 3 and wire == 2:  # Way
                    ln, pos = read_varint(block, pos, gend)
                    wid, tags, refs = parse_way(block, pos, pos + ln, st)
                    way_count += 1
                    if tags and refs:
                        cls = classify_feature(tags)
                        if cls:
                            primary, name_mni, alts, locality = extract_names_and_locality(tags)
                            if primary:
                                cat, osm_tag, prio = cls
                                # Sample up to 3 nodes per way (start, middle, end) for cheap centroid & RAM!
                                sample_refs = [refs[0]]
                                if len(refs) >= 3:
                                    sample_refs.append(refs[len(refs) // 2])
                                if len(refs) >= 2:
                                    sample_refs.append(refs[-1])
                                pending_ways.append((wid, primary, name_mni, alts, locality, cat, osm_tag, prio, sample_refs))
                                needed_node_ids.update(sample_refs)
                    pos += ln
                else:
                    pos = skip_field(block, pos, gend, wire)

    print(
        f"  Pass 1 done in {time.monotonic() - t0:.1f}s: "
        f"{node_count:,} nodes, {way_count:,} ways scanned; "
        f"{len(raw_places):,} Manipur nodes, {len(pending_ways):,} candidate named ways "
        f"({len(needed_node_ids):,} sample refs)"
    )

    t1 = time.monotonic()
    print("Pass 2: resolving coordinates for named ways ...")
    ref_coords: dict[int, tuple[float, float]] = {}
    for block in iter_pbf_blocks(pbf_path):
        st, groups, gran, lat_off, lon_off = parse_primitive_block(block)
        for gstart, gend in groups:
            pos = gstart
            while pos < gend:
                tag, pos = read_varint(block, pos, gend)
                fnum, wire = tag >> 3, tag & 7
                if fnum == 2 and wire == 2:
                    ln, pos = read_varint(block, pos, gend)
                    for nid, lat, lng, _ in parse_dense_nodes(block, pos, pos + ln, st, gran, lat_off, lon_off):
                        if nid in needed_node_ids:
                            ref_coords[nid] = (lat, lng)
                    pos += ln
                elif fnum == 1 and wire == 2:
                    ln, pos = read_varint(block, pos, gend)
                    nid, lat, lng, _ = parse_single_node(block, pos, pos + ln, st, gran, lat_off, lon_off)
                    if nid in needed_node_ids:
                        ref_coords[nid] = (lat, lng)
                    pos += ln
                else:
                    pos = skip_field(block, pos, gend, wire)
    print(f"  Pass 2 done in {time.monotonic() - t1:.1f}s: resolved {len(ref_coords):,} refs")

    way_places = 0
    for wid, primary, name_mni, alts, locality, cat, osm_tag, prio, sample_refs in pending_ways:
        pts = [ref_coords[r] for r in sample_refs if r in ref_coords]
        if not pts:
            continue
        clat = sum(p[0] for p in pts) / len(pts)
        clng = sum(p[1] for p in pts) / len(pts)
        if not inside_manipur(clat, clng):
            continue
        raw_places.append({
            "id": f"osm:w:{wid}",
            "primary_name": primary,
            "name_mni": name_mni,
            "alts": alts,
            "locality": locality,
            "category": cat,
            "osm_tag": osm_tag,
            "lat": round(clat, 6),
            "lng": round(clng, 6),
            "priority": prio,
        })
        way_places += 1
    print(f"  Added {way_places:,} named Manipur ways (raw total: {len(raw_places):,})")

    wd_paths = [Path(x) for x in args.wikidata if x]
    wd_places = load_wikidata_places(wd_paths, inside_manipur) if wd_paths else []
    if wd_places:
        raw_places.extend(wd_places)
        print(f"  Added {len(wd_places):,} Wikidata Manipur places (with Meitei Mayek & alias enrichment)")

    postal_map = load_postal_enrichment(Path(args.post_csv) if args.post_csv else None)
    if postal_map:
        print(f"  Loaded {len(postal_map):,} official Manipur PIN code mappings for enrichment")

    # Build grid index of settlements (CITY/TOWN/LOCALITY/VILLAGE) to fill missing locality subtitles
    settlements = [p for p in raw_places if p["category"] in ("CITY", "TOWN", "LOCALITY", "VILLAGE")]
    grid: dict[tuple[int, int], list[dict]] = defaultdict(list)
    for s in settlements:
        gx, gy = int(s["lat"] * 10), int(s["lng"] * 10)
        grid[(gx, gy)].append(s)

    def nearest_settlement_label(lat: float, lng: float, own_name_lower: str) -> str:
        gx, gy = int(lat * 10), int(lng * 10)
        best = None
        best_d = 1e9
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for s in grid.get((gx + dx, gy + dy), ()):
                    if s["primary_name"].lower() == own_name_lower:
                        continue
                    d = haversine_m(lat, lng, s["lat"], s["lng"])
                    # Bias slightly toward CITY/TOWN/LOCALITY over tiny hamlet
                    score_d = d * (0.6 if s["category"] in ("CITY", "TOWN") else 0.8 if s["category"] == "LOCALITY" else 1.0)
                    if score_d < best_d:
                        best_d = score_d
                        best = s
        if best is not None and best_d <= 15000:
            if best["locality"] and best["primary_name"].lower() not in best["locality"].lower():
                return f"{best['primary_name']}, {best['locality'].split(',')[0].strip()}"
            return f"{best['primary_name']}, Manipur"
        return "Manipur"

    # Sort by priority descending (prefer OSM slightly on tie) so deduplication keeps richest record
    raw_places.sort(key=lambda p: (-p["priority"], p.get("source_tag") == "wikidata", p["category"] != "CITY", len(p["primary_name"])))

    deduped: list[dict] = []
    buckets: dict[tuple[str, str], list[dict]] = defaultdict(list)
    by_norm_any_cat: dict[str, list[dict]] = defaultdict(list)
    for p in raw_places:
        norm = normalize_text(p["primary_name"])
        if len(norm) < 2:
            continue
        p["locality"] = _clean_locality_typos(p["locality"])
        is_road = p["category"] == "ROAD"
        radius_m = 2000.0 if is_road else 180.0
        key = (norm, "ROAD" if is_road else p["category"])
        duplicate = None
        for existing in buckets.get(key, ()):
            if haversine_m(p["lat"], p["lng"], existing["lat"], existing["lng"]) <= radius_m:
                duplicate = existing
                break
        # Cross-source dedup: if Wikidata item shares normalized name within 800m of an OSM place, merge tags!
        if duplicate is None and p.get("source_tag") == "wikidata":
            for existing in by_norm_any_cat.get(norm, ()):
                if haversine_m(p["lat"], p["lng"], existing["lat"], existing["lng"]) <= 800.0:
                    duplicate = existing
                    break
        if duplicate is not None:
            # Merge any new alternate names / Meitei name / locality
            if not duplicate["name_mni"] and p["name_mni"]:
                duplicate["name_mni"] = p["name_mni"]
            if not duplicate["locality"] and p["locality"]:
                duplicate["locality"] = p["locality"]
            existing_alts_lower = {a.lower() for a in duplicate["alts"]} | {duplicate["primary_name"].lower()}
            for a in p["alts"]:
                if a.lower() not in existing_alts_lower:
                    duplicate["alts"].append(a)
                    existing_alts_lower.add(a.lower())
            continue
        if not p["locality"]:
            p["locality"] = nearest_settlement_label(p["lat"], p["lng"], p["primary_name"].lower())
        elif "manipur" not in p["locality"].lower():
            p["locality"] = f"{p['locality']}, Manipur"
        # Enrich with official India Post PIN code + district (NO centroid coordinates used!)
        if postal_map and norm in postal_map:
            pin, dist_name = postal_map[norm]
            if pin not in p["locality"]:
                p["locality"] = f"{p['locality']} {pin}".strip()
            if pin not in p["alts"]:
                p["alts"].append(pin)
            if dist_name and dist_name.lower() not in p["locality"].lower():
                p["locality"] = f"{dist_name}, {p['locality']}"
        p["norm_name"] = norm
        p["phonetic_key"] = phonetic_text(f"{p['primary_name']} {' '.join(p['alts'])} {p['locality'].split(',')[0]}")
        buckets[key].append(p)
        by_norm_any_cat[norm].append(p)
        deduped.append(p)

    print(f"Deduplicated places: {len(deduped):,}")

    tmp_out = out_path.with_suffix(".db.tmp")
    if tmp_out.exists():
        tmp_out.unlink()

    conn = sqlite3.connect(str(tmp_out))
    try:
        conn.executescript("""
            PRAGMA journal_mode=OFF;
            PRAGMA synchronous=OFF;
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
            CREATE INDEX idx_places_lat_lng ON places(lat, lng);
            CREATE INDEX idx_places_norm ON places(norm_name);
            CREATE INDEX idx_places_cat ON places(category);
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
        """)
        conn.executemany(
            """INSERT INTO places
               (id, primary_name, name_mni, norm_name, phonetic_key, locality, alt_names, category, osm_tag, lat, lng, priority)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            [
                (
                    p["id"],
                    p["primary_name"],
                    p["name_mni"],
                    p["norm_name"],
                    p["phonetic_key"],
                    p["locality"],
                    ", ".join(p["alts"]),
                    p["category"],
                    p["osm_tag"],
                    p["lat"],
                    p["lng"],
                    p["priority"],
                )
                for p in deduped
            ],
        )
        conn.execute("INSERT INTO places_fts(places_fts) VALUES('rebuild')")
        conn.execute("INSERT INTO places_trigram(places_trigram) VALUES('rebuild')")
        conn.executemany(
            "INSERT INTO meta (key, value) VALUES (?, ?)",
            [
                ("source", f"{pbf_path.name} + wikidata({len(wd_places)}) + indiapost_pins({len(postal_map)})"),
                ("boundary", "OSM relation/2027869 (Manipur)" if boundary_path and boundary_path.exists() else "bbox"),
                ("extracted_at", datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")),
                ("count", str(len(deduped))),
            ],
        )
        conn.commit()
    finally:
        conn.close()

    if out_path.exists():
        out_path.unlink()
    tmp_out.replace(out_path)

    # Summary stats
    by_cat: dict[str, int] = defaultdict(int)
    for p in deduped:
        by_cat[p["category"]] += 1
    size_mb = out_path.stat().st_size / (1024 * 1024)
    print(f"Wrote {out_path} ({size_mb:.2f} MB) in {time.monotonic() - t0:.1f}s total.")
    for k, v in sorted(by_cat.items(), key=lambda kv: -kv[1]):
        print(f"  {k:12s}: {v:,}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
