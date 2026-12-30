import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models.dart';

/// Cartographic styling helpers for rendering local GeoPackage vector layers
/// served from `GET /api/v1/map/features` directly inside `flutter_map`.
class LocalGeoMapLayers {
  LocalGeoMapLayers._();

  static const Color backgroundColor = Color(0xFFF2EFE9);

  static Color _polygonFill(String layer, String kind) {
    switch (layer) {
      case 'water':
        return kind == 'wetland'
            ? const Color(0xFFCAE3DD)
            : const Color(0xFFAAD3DF);
      case 'wood':
        if (kind == 'scrub') return const Color(0xFFDCE6C6);
        if (kind == 'heath') return const Color(0xFFE2E6C5);
        return const Color(0xFFC8DFB9);
      case 'park':
        if (kind == 'nature_reserve') return const Color(0xFFCCE5BF);
        if (kind == 'pitch' || kind == 'stadium') return const Color(0xFFBDE3B4);
        return const Color(0xFFC6E7BA);
      case 'landuse':
        if (kind == 'residential') return const Color(0xFFE6E3DC);
        if (kind == 'industrial') return const Color(0xFFE2D8DC);
        if (kind == 'commercial' || kind == 'retail') return const Color(0xFFF0DDD6);
        if (kind == 'military') return const Color(0xFFEAD4D0);
        if (kind == 'institutional' || kind == 'education') return const Color(0xFFECE9D2);
        if (kind == 'cemetery') return const Color(0xFFD0DEC7);
        return const Color(0xFFEBEAD0);
      case 'aeroway':
        if (kind == 'apron') return const Color(0xFFE4E0E8);
        if (kind == 'terminal' || kind == 'hangar') return const Color(0xFFCBBFD4);
        return const Color(0xFFEBE8EE);
      case 'amenity':
        if (kind == 'hospital') return const Color(0xFFF5E1DF);
        if (kind == 'university' || kind == 'college' || kind == 'school') {
          return const Color(0xFFF1EED2);
        }
        if (kind == 'parking') return const Color(0xFFECEAE6);
        return const Color(0xFFEDE4D8);
      case 'building':
        return const Color(0xFFD9D0C9);
      default:
        return const Color(0xFFE6E3DC);
    }
  }

  static Color _polygonBorder(String layer, String kind) {
    switch (layer) {
      case 'water':
        return const Color(0xFF8ABDD0);
      case 'building':
        return const Color(0xFFC4B6AC);
      case 'aeroway':
        return const Color(0xFFB6AFC0);
      case 'park':
        return kind == 'nature_reserve'
            ? const Color(0xFF9EC78E)
            : const Color(0xFFA0CD92);
      default:
        return Colors.transparent;
    }
  }

  static List<Polygon> buildPolygons(MapVectorFeaturesModel data) {
    final out = <Polygon>[];
    for (final f in data.polygons) {
      final border = _polygonBorder(f.layer, f.kind);
      final hasBorder = border != Colors.transparent;
      out.add(
        Polygon(
          points: f.points,
          color: _polygonFill(f.layer, f.kind),
          borderColor: hasBorder ? border : Colors.transparent,
          borderStrokeWidth: hasBorder
              ? (f.layer == 'building' ? 0.6 : 0.9)
              : 0.0,
        ),
      );
    }
    return out;
  }

  static List<Polyline> buildLines(MapVectorFeaturesModel data, double zoom) {
    final scale = (zoom >= 15.5)
        ? 1.35
        : (zoom >= 14.0)
            ? 1.12
            : (zoom >= 12.5)
                ? 0.95
                : 0.80;

    final waterways = <Polyline>[];
    final minorRoads = <Polyline>[];
    final majorCasings = <Polyline>[];
    final majorFills = <Polyline>[];

    for (final f in data.lines) {
      if (f.layer == 'waterway') {
        final w = (f.kind == 'river'
                ? 3.2
                : (f.kind == 'canal' ? 2.0 : 1.1)) *
            scale;
        waterways.add(
          Polyline(
            points: f.points,
            strokeWidth: w.clamp(0.8, 7.0),
            color: const Color(0xFF9BCBE0),
          ),
        );
        continue;
      }

      switch (f.kind) {
        case 'motorway':
        case 'motorway_link':
          final w = (f.kind == 'motorway' ? 5.4 : 3.2) * scale;
          majorCasings.add(Polyline(points: f.points, strokeWidth: w + 1.8, color: const Color(0xFFB35D6E)));
          majorFills.add(Polyline(points: f.points, strokeWidth: w, color: const Color(0xFFE892A2)));
          break;
        case 'trunk':
        case 'trunk_link':
          final w = (f.kind == 'trunk' ? 4.8 : 2.9) * scale;
          majorCasings.add(Polyline(points: f.points, strokeWidth: w + 1.6, color: const Color(0xFFCC7C44)));
          majorFills.add(Polyline(points: f.points, strokeWidth: w, color: const Color(0xFFF6B076)));
          break;
        case 'primary':
        case 'primary_link':
          final w = (f.kind == 'primary' ? 4.2 : 2.6) * scale;
          majorCasings.add(Polyline(points: f.points, strokeWidth: w + 1.4, color: const Color(0xFFC99B60)));
          majorFills.add(Polyline(points: f.points, strokeWidth: w, color: const Color(0xFFFCD6A4)));
          break;
        case 'secondary':
        case 'secondary_link':
          final w = (f.kind == 'secondary' ? 3.5 : 2.2) * scale;
          majorCasings.add(Polyline(points: f.points, strokeWidth: w + 1.2, color: const Color(0xFFB2B47A)));
          majorFills.add(Polyline(points: f.points, strokeWidth: w, color: const Color(0xFFF8F9C3)));
          break;
        case 'tertiary':
        case 'tertiary_link':
          final w = (f.kind == 'tertiary' ? 2.8 : 1.9) * scale;
          majorCasings.add(Polyline(points: f.points, strokeWidth: w + 1.1, color: const Color(0xFFC1C7D0)));
          majorFills.add(Polyline(points: f.points, strokeWidth: w, color: Colors.white));
          break;
        case 'unclassified':
        case 'residential':
        case 'road':
          final w = (f.kind == 'unclassified' ? 2.1 : 1.7) * scale;
          minorRoads.add(Polyline(points: f.points, strokeWidth: w + 0.9, color: const Color(0xFFD5D9DF)));
          minorRoads.add(Polyline(points: f.points, strokeWidth: w, color: Colors.white));
          break;
        case 'living_street':
        case 'service':
          final w = 1.25 * scale;
          minorRoads.add(Polyline(points: f.points, strokeWidth: w, color: const Color(0xFFFFFFFF)));
          break;
        case 'track':
          minorRoads.add(Polyline(points: f.points, strokeWidth: 1.0, color: const Color(0xFFCBBBA4)));
          break;
        case 'pedestrian':
        case 'footway':
        case 'path':
        case 'steps':
          minorRoads.add(Polyline(points: f.points, strokeWidth: 0.9, color: const Color(0xFFCCB8A8)));
          break;
        default:
          break;
      }
    }

    return [...waterways, ...minorRoads, ...majorCasings, ...majorFills];
  }

  static List<Marker> buildLabels(MapVectorFeaturesModel data, double zoom) {
    final out = <Marker>[];
    final maxLabels = zoom >= 14.0 ? 26 : (zoom >= 12.0 ? 18 : 12);
    final placed = <LatLng>[];
    final minGap = zoom >= 14.5
        ? 0.0045
        : zoom >= 13.0
            ? 0.009
            : zoom >= 11.5
                ? 0.022
                : 0.06;

    for (final l in data.labels) {
      if (out.length >= maxLabels) break;
      final pt = LatLng(l.lat, l.lng);
      bool collides = false;
      for (final p in placed) {
        if ((p.latitude - pt.latitude).abs() < minGap * 0.55 &&
            (p.longitude - pt.longitude).abs() < minGap * 1.45) {
          collides = true;
          break;
        }
      }
      if (collides) continue;
      placed.add(pt);

      final isMajor = l.kind == 'city' || l.kind == 'town' || l.kind == 'airport';
      final color = l.kind == 'hospital'
          ? const Color(0xFF991B1B)
          : l.kind == 'airport'
              ? const Color(0xFF4338CA)
              : l.kind == 'market'
                  ? const Color(0xFF92400E)
                  : isMajor
                      ? const Color(0xFF1F2937)
                      : const Color(0xFF475569);

      out.add(
        Marker(
          point: pt,
          width: 118,
          height: 22,
          child: IgnorePointer(
            child: Center(
              child: Text(
                l.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: l.kind == 'city' ? 11.5 : (isMajor ? 10.2 : 9.2),
                  fontWeight: isMajor ? FontWeight.w800 : FontWeight.w600,
                  color: color,
                  letterSpacing: l.kind == 'city' ? 0.3 : 0.0,
                  shadows: const [
                    Shadow(color: Colors.white, blurRadius: 3),
                    Shadow(color: Colors.white, blurRadius: 5),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return out;
  }

  static List<Widget> buildLayers({
    required MapVectorFeaturesModel? data,
    required double zoom,
  }) {
    if (data == null || !data.available) return const [];
    final polys = buildPolygons(data);
    final lines = buildLines(data, zoom);
    final labels = buildLabels(data, zoom);
    return [
      if (polys.isNotEmpty) PolygonLayer(polygons: polys),
      if (lines.isNotEmpty) PolylineLayer(polylines: lines),
      if (labels.isNotEmpty) MarkerLayer(markers: labels),
    ];
  }
}
