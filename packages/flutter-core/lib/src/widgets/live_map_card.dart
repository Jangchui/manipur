import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../api_client.dart';
import '../models.dart';
import '../theme.dart';
import 'local_geo_map_layers.dart';

/// Shared styling for available nearby vehicle markers across map widgets.
IconData nearbyVehicleIcon(String category) {
  switch (category) {
    case 'AUTO':
      return Icons.electric_rickshaw_rounded;
    case 'E_RICKSHAW':
      return Icons.eco_rounded;
    case 'BIKE':
      return Icons.two_wheeler_rounded;
    default:
      return Icons.directions_car_rounded;
  }
}

Color nearbyVehicleColor(String category) {
  switch (category) {
    case 'AUTO':
      return const Color(0xFFD97706); // Warm amber-gold
    case 'E_RICKSHAW':
      return const Color(0xFF0D9488); // Crisp teal
    case 'BIKE':
      return const Color(0xFF7C3AED); // Indigo-violet
    default:
      return const Color(0xFF1E3A8A); // Deep navy
  }
}

/// Reusable crisp circular marker badge for an available nearby vehicle.
class NearbyVehicleMarkerBadge extends StatelessWidget {
  final NearbyVehicleModel vehicle;
  final VoidCallback? onTap;

  const NearbyVehicleMarkerBadge({
    super.key,
    required this.vehicle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = nearbyVehicleColor(vehicle.vehicleCategory);
    final km = (vehicle.distanceM / 1000).toStringAsFixed(1);
    return GestureDetector(
      onTap: onTap,
      child: Tooltip(
        message: '${vehicle.shortLabel} • $km km • ~${vehicle.etaMin} min',
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2.2),
            boxShadow: [
              BoxShadow(color: color.withValues(alpha: 0.30), blurRadius: 8, offset: const Offset(0, 2)),
              const BoxShadow(color: Color(0x1F0F172A), blurRadius: 3),
            ],
          ),
          child: Icon(
            nearbyVehicleIcon(vehicle.vehicleCategory),
            color: color,
            size: 18,
          ),
        ),
      ),
    );
  }
}

/// Dynamic interactive OpenStreetMap card embedded on Customer & Provider home screens.
/// Supports tapping anywhere on the map or tapping landmark dots to place/move
/// Pickup, Drop, or Driver pins dynamically with a live connecting route polyline.
class LiveMapCard extends StatefulWidget {
  final double height;
  final double? pickupLat;
  final double? pickupLng;
  final double? dropLat;
  final double? dropLng;
  final double? driverLat;
  final double? driverLng;
  final List<LandmarkModel> landmarks;
  final List<NearbyVehicleModel> nearbyVehicles;
  final void Function(NearbyVehicleModel vehicle)? onVehicleTap;
  final String? badgeText;
  final String? actionLabel;
  final VoidCallback? onActionTap;
  final void Function(double lat, double lng)? onMapTap;
  final void Function(LandmarkModel landmark)? onLandmarkTap;
  final String? activePinMode; // 'pickup' | 'drop' | 'driver' | null
  final void Function(String mode)? onPinModeChanged;
  final bool showModeSwitcher;
  final String userAgentPackageName;
  final bool? centerPinMode;
  final void Function(double lat, double lng)? onCenterLocationChanged;
  final int? focusVersion;
  final double? focusLat;
  final double? focusLng;
  final ManipurApiClient? apiClient;
  final Future<RoutePathModel?> Function(
    double pickupLat,
    double pickupLng,
    double dropLat,
    double dropLng,
  )? routeFetcher;
  final bool? useLocalGpkgMap;

  const LiveMapCard({
    super.key,
    this.height = 240,
    this.pickupLat,
    this.pickupLng,
    this.dropLat,
    this.dropLng,
    this.driverLat,
    this.driverLng,
    this.landmarks = const [],
    this.nearbyVehicles = const [],
    this.onVehicleTap,
    this.badgeText,
    this.actionLabel,
    this.onActionTap,
    this.onMapTap,
    this.onLandmarkTap,
    this.activePinMode,
    this.onPinModeChanged,
    this.showModeSwitcher = false,
    this.userAgentPackageName = 'com.manipur.superapp',
    this.centerPinMode,
    this.onCenterLocationChanged,
    this.focusVersion,
    this.focusLat,
    this.focusLng,
    this.apiClient,
    this.routeFetcher,
    this.useLocalGpkgMap,
  });

  @override
  State<LiveMapCard> createState() => _LiveMapCardState();
}

class _LiveMapCardState extends State<LiveMapCard> {
  final _mapCtrl = MapController();
  double _zoom = 13.5;
  bool _isDraggingMap = false;
  Timer? _centerDebounce;
  LatLng? _lastCenter;
  List<Marker>? _cachedLandmarkMarkers;
  List<LandmarkModel>? _cachedLandmarksRef;
  bool? _cachedUseCenterPin;
  Timer? _routeDebounce;
  RoutePathModel? _activeRoute;
  String? _activeRouteKey;
  bool? _routeLoading;
  int? _routeRequestSeq;
  Map<String, RoutePathModel>? _routeCache;
  Timer? _vectorDebounce;
  MapVectorFeaturesModel? _vectorData;
  LatLngBounds? _loadedVectorBounds;
  int? _loadedVectorZoomBucket;
  int? _vectorRequestSeq;
  bool? _localModeOverride;
  bool? _gpkgUnavailable;

  bool get _usingLocalGpkg {
    if (widget.apiClient == null || _gpkgUnavailable == true) return false;
    return _localModeOverride ?? (widget.useLocalGpkgMap ?? true);
  }

  void _scheduleVectorFetch({bool force = false}) {
    if (!_usingLocalGpkg) return;
    _vectorDebounce?.cancel();
    _vectorDebounce = Timer(const Duration(milliseconds: 140), () {
      _fetchVectorForCurrentCamera(force: force);
    });
  }

  Future<void> _fetchVectorForCurrentCamera({bool force = false}) async {
    final api = widget.apiClient;
    if (!mounted || api == null || !_usingLocalGpkg) return;
    LatLngBounds visible;
    double zoom;
    try {
      visible = _mapCtrl.camera.visibleBounds;
      zoom = _mapCtrl.camera.zoom;
    } catch (_) {
      final center = _lastCenter ?? _computeCenter();
      zoom = _zoom;
      final dLat = 0.025 * (14.0 / zoom.clamp(9.0, 18.0));
      final dLng = 0.032 * (14.0 / zoom.clamp(9.0, 18.0));
      visible = LatLngBounds(
        LatLng(center.latitude - dLat, center.longitude - dLng),
        LatLng(center.latitude + dLat, center.longitude + dLng),
      );
    }

    final zBucket = (zoom * 2.0).round();
    final loaded = _loadedVectorBounds;
    if (!force &&
        loaded != null &&
        _loadedVectorZoomBucket == zBucket &&
        loaded.contains(visible.southWest) &&
        loaded.contains(visible.northEast)) {
      return;
    }

    final latSpan = (visible.north - visible.south).abs().clamp(0.004, 1.5);
    final lngSpan = (visible.east - visible.west).abs().clamp(0.004, 1.8);
    final padLat = latSpan * 0.35;
    final padLng = lngSpan * 0.35;
    final minLat = (visible.south - padLat).clamp(-90.0, 90.0);
    final maxLat = (visible.north + padLat).clamp(-90.0, 90.0);
    final minLng = (visible.west - padLng).clamp(-180.0, 180.0);
    final maxLng = (visible.east + padLng).clamp(-180.0, 180.0);

    final seq = (_vectorRequestSeq ?? 0) + 1;
    _vectorRequestSeq = seq;
    try {
      final res = await api.getMapFeatures(
        minLat: minLat,
        minLng: minLng,
        maxLat: maxLat,
        maxLng: maxLng,
        zoom: zoom,
      );
      if (!mounted || seq != _vectorRequestSeq) return;
      if (!res.available) {
        setState(() {
          _gpkgUnavailable = true;
          _vectorData = null;
        });
        return;
      }
      setState(() {
        _vectorData = res;
        _loadedVectorBounds = LatLngBounds(
          LatLng(minLat, minLng),
          LatLng(maxLat, maxLng),
        );
        _loadedVectorZoomBucket = zBucket;
      });
    } catch (_) {
      // Keep previous cached vector features visible on transient errors
    }
  }

  bool get _hasRouteClient =>
      widget.routeFetcher != null || widget.apiClient != null;

  String _makeRouteKey(double pLat, double pLng, double dLat, double dLng) =>
      '${pLat.toStringAsFixed(5)},${pLng.toStringAsFixed(5)}->${dLat.toStringAsFixed(5)},${dLng.toStringAsFixed(5)}';

  void _syncRoute({bool fromInit = false}) {
    if (!_hasRouteClient) {
      _routeDebounce?.cancel();
      if (_activeRoute != null || _activeRouteKey != null || _routeLoading == true) {
        if (fromInit) {
          _activeRoute = null;
          _activeRouteKey = null;
          _routeLoading = false;
        } else {
          setState(() {
            _activeRoute = null;
            _activeRouteKey = null;
            _routeLoading = false;
          });
        }
      }
      return;
    }

    final pLat = widget.pickupLat;
    final pLng = widget.pickupLng;
    final dLat = widget.dropLat;
    final dLng = widget.dropLng;
    if (pLat == null || pLng == null || dLat == null || dLng == null) {
      _routeDebounce?.cancel();
      _routeRequestSeq = (_routeRequestSeq ?? 0) + 1;
      if (_activeRoute != null || _activeRouteKey != null || _routeLoading == true) {
        if (fromInit) {
          _activeRoute = null;
          _activeRouteKey = null;
          _routeLoading = false;
        } else {
          setState(() {
            _activeRoute = null;
            _activeRouteKey = null;
            _routeLoading = false;
          });
        }
      }
      return;
    }

    final key = _makeRouteKey(pLat, pLng, dLat, dLng);
    if (key == _activeRouteKey && (_activeRoute != null || _routeLoading == true)) {
      return;
    }

    final cache = (_routeCache ??= <String, RoutePathModel>{});
    final cached = cache[key];
    if (cached != null) {
      _routeDebounce?.cancel();
      _routeRequestSeq = (_routeRequestSeq ?? 0) + 1;
      if (fromInit) {
        _activeRoute = cached;
        _activeRouteKey = key;
        _routeLoading = false;
      } else {
        setState(() {
          _activeRoute = cached;
          _activeRouteKey = key;
          _routeLoading = false;
        });
      }
      return;
    }

    _routeDebounce?.cancel();
    final seq = (_routeRequestSeq ?? 0) + 1;
    _routeRequestSeq = seq;
    if (fromInit) {
      _activeRoute = null;
      _activeRouteKey = key;
      _routeLoading = true;
    } else {
      setState(() {
        _activeRoute = null;
        _activeRouteKey = key;
        _routeLoading = true;
      });
    }

    _routeDebounce = Timer(const Duration(milliseconds: 180), () async {
      if (!mounted || seq != _routeRequestSeq) return;
      try {
        final fetcher = widget.routeFetcher;
        final route = fetcher != null
            ? await fetcher(pLat, pLng, dLat, dLng)
            : await widget.apiClient!.getRoadRoute(
                pickupLat: pLat,
                pickupLng: pLng,
                dropLat: dLat,
                dropLng: dLng,
              );
        if (!mounted || seq != _routeRequestSeq) return;
        if (route != null && route.points.length >= 2) {
          if (route.isRoadRoute) {
            final rc = (_routeCache ??= <String, RoutePathModel>{});
            if (rc.length > 80) rc.clear();
            rc[key] = route;
          }
          setState(() {
            _activeRoute = route;
            _routeLoading = false;
          });
        } else {
          setState(() {
            _activeRoute = null;
            _routeLoading = false;
          });
        }
      } catch (_) {
        if (!mounted || seq != _routeRequestSeq) return;
        setState(() {
          _activeRoute = null;
          _routeLoading = false;
        });
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _syncRoute(fromInit: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fetchVectorForCurrentCamera(force: true);
    });
  }

  LatLng _computeCenter() {
    final pts = _allPoints();
    if (pts.isNotEmpty) {
      final lat = pts.map((p) => p.latitude).reduce((a, b) => a + b) / pts.length;
      final lng = pts.map((p) => p.longitude).reduce((a, b) => a + b) / pts.length;
      return LatLng(lat, lng);
    }
    return const LatLng(24.8074, 93.9410);
  }

  List<LatLng> _allPoints() {
    final pts = <LatLng>[];
    if (widget.pickupLat != null && widget.pickupLng != null) {
      pts.add(LatLng(widget.pickupLat!, widget.pickupLng!));
    }
    if (widget.dropLat != null && widget.dropLng != null) {
      pts.add(LatLng(widget.dropLat!, widget.dropLng!));
    }
    if (widget.driverLat != null && widget.driverLng != null) {
      pts.add(LatLng(widget.driverLat!, widget.driverLng!));
    }
    return pts;
  }

  void _fitOrCenter() {
    final pts = _allPoints();
    final route = _activeRoute;
    if (route != null && route.isRoadRoute && route.points.length >= 2) {
      pts.addAll(route.points);
    }
    if (pts.length >= 2) {
      _mapCtrl.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(pts),
          padding: const EdgeInsets.all(46),
        ),
      );
    } else if (pts.length == 1) {
      _mapCtrl.move(pts.first, 15.0);
    } else {
      _mapCtrl.move(_computeCenter(), 13.5);
    }
  }

  @override
  void didUpdateWidget(covariant LiveMapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.centerPinMode == true && widget.centerPinMode != true) {
      _centerDebounce?.cancel();
      _isDraggingMap = false;
    }
    if (widget.pickupLat != oldWidget.pickupLat ||
        widget.pickupLng != oldWidget.pickupLng ||
        widget.dropLat != oldWidget.dropLat ||
        widget.dropLng != oldWidget.dropLng ||
        widget.apiClient != oldWidget.apiClient ||
        widget.routeFetcher != oldWidget.routeFetcher) {
      _syncRoute();
    }
    if (widget.apiClient != oldWidget.apiClient && widget.apiClient != null) {
      _gpkgUnavailable = false;
      _scheduleVectorFetch(force: true);
    }
    final nextVersion = widget.focusVersion;
    if (nextVersion != null &&
        nextVersion > 0 &&
        nextVersion != oldWidget.focusVersion &&
        widget.focusLat != null &&
        widget.focusLng != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _zoom = 15.5;
          _mapCtrl.move(LatLng(widget.focusLat!, widget.focusLng!), _zoom);
        } catch (_) {}
      });
    }
  }

  @override
  void dispose() {
    _routeDebounce?.cancel();
    _vectorDebounce?.cancel();
    _centerDebounce?.cancel();
    _mapCtrl.dispose();
    super.dispose();
  }

  void _onMapPositionChanged(MapCamera cam, bool hasGesture) {
    _zoom = cam.zoom;
    _lastCenter = cam.center;
    if (_usingLocalGpkg) {
      _scheduleVectorFetch();
    }
    final useCenterPin = widget.centerPinMode == true;
    final callback = widget.onCenterLocationChanged;
    if (!useCenterPin || callback == null || !hasGesture) return;

    if (!_isDraggingMap) {
      setState(() => _isDraggingMap = true);
    }
    _centerDebounce?.cancel();
    _centerDebounce = Timer(const Duration(milliseconds: 420), () {
      if (!mounted) return;
      final settled = _lastCenter;
      setState(() => _isDraggingMap = false);
      if (settled != null) {
        callback(settled.latitude, settled.longitude);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pickupPt = (widget.pickupLat != null && widget.pickupLng != null)
        ? LatLng(widget.pickupLat!, widget.pickupLng!)
        : null;
    final dropPt = (widget.dropLat != null && widget.dropLng != null)
        ? LatLng(widget.dropLat!, widget.dropLng!)
        : null;
    final driverPt = (widget.driverLat != null && widget.driverLng != null)
        ? LatLng(widget.driverLat!, widget.driverLng!)
        : null;

    // Separate overlapping nearby vehicle badges (e.g. when a driver is parked at the
    // exact same landmark coordinate as Pickup) so icons stay individually visible.
    bool isNear(LatLng a, LatLng b) =>
        (a.latitude - b.latitude).abs() < 0.00025 &&
        (a.longitude - b.longitude).abs() < 0.00025;

    final occupiedPts = <LatLng>[
      if (pickupPt != null) pickupPt,
      if (dropPt != null) dropPt,
      if (driverPt != null) driverPt,
    ];
    final nearbyMarkers = <Marker>[];
    for (final v in widget.nearbyVehicles) {
      final pt = LatLng(v.lat, v.lng);
      final overlapCount = occupiedPts.where((o) => isNear(o, pt)).length;
      occupiedPts.add(pt);
      Offset offset = Offset.zero;
      if (overlapCount > 0) {
        final angle = ((overlapCount - 1) * (math.pi / 3)) - (math.pi / 6);
        offset = Offset(math.cos(angle) * 34, math.sin(angle) * 34);
      }
      final boxSize = overlapCount > 0 ? 108.0 : 38.0;
      nearbyMarkers.add(
        Marker(
          key: ValueKey('nearby_${v.id}_${v.lat}_${v.lng}'),
          point: pt,
          width: boxSize,
          height: boxSize,
          child: Transform.translate(
            offset: offset,
            child: Center(
              child: NearbyVehicleMarkerBadge(
                vehicle: v,
                onTap: widget.onVehicleTap != null ? () => widget.onVehicleTap!(v) : null,
              ),
            ),
          ),
        ),
      );
    }

    final useCenterPin = widget.centerPinMode == true;
    if (_cachedLandmarkMarkers == null ||
        !identical(_cachedLandmarksRef, widget.landmarks) ||
        _cachedUseCenterPin != useCenterPin) {
      _cachedLandmarksRef = widget.landmarks;
      _cachedUseCenterPin = useCenterPin;
      final dot = Center(
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.9),
            shape: BoxShape.circle,
            border: Border.all(
              color: ManipurTheme.primaryBlue.withValues(alpha: 0.65),
              width: 1.6,
            ),
          ),
        ),
      );
      _cachedLandmarkMarkers = widget.landmarks
          .map(
            (lm) => Marker(
              point: LatLng(lm.lat, lm.lng),
              width: 16,
              height: 16,
              child: (!useCenterPin && widget.onLandmarkTap != null)
                  ? GestureDetector(
                      onTap: () => widget.onLandmarkTap!(lm),
                      child: dot,
                    )
                  : dot,
            ),
          )
          .toList(growable: false);
    }

    final showStaticPickup =
        pickupPt != null && !(useCenterPin && widget.activePinMode == 'pickup');
    final showStaticDrop =
        dropPt != null && !(useCenterPin && widget.activePinMode == 'drop');

    final markers = <Marker>[
      ..._cachedLandmarkMarkers!,
      ...nearbyMarkers,
      if (showStaticPickup)
        Marker(
          key: ValueKey('pickup_${pickupPt.latitude}_${pickupPt.longitude}'),
          point: pickupPt,
          width: 48,
          height: 48,
          child: _DynamicPinMarker(
            color: const Color(0xFF16A34A),
            icon: Icons.person_pin_circle_rounded,
            active: widget.activePinMode == 'pickup',
          ),
        ),
      if (showStaticDrop)
        Marker(
          key: ValueKey('drop_${dropPt.latitude}_${dropPt.longitude}'),
          point: dropPt,
          width: 48,
          height: 48,
          child: _DynamicPinMarker(
            color: ManipurTheme.primaryBlue,
            icon: Icons.flag_rounded,
            active: widget.activePinMode == 'drop',
          ),
        ),
      if (driverPt != null)
        Marker(
          key: ValueKey('driver_${driverPt.latitude}_${driverPt.longitude}'),
          point: driverPt,
          width: 44,
          height: 44,
          child: Container(
            decoration: BoxDecoration(
              gradient: ManipurTheme.buttonGradient,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [BoxShadow(color: Color(0x551D4ED8), blurRadius: 10)],
            ),
            child: const Icon(Icons.local_taxi_rounded, color: Colors.white, size: 21),
          ),
        ),
    ];

    final polylines = <Polyline>[];
    if (pickupPt != null && dropPt != null) {
      if (_hasRouteClient) {
        final route = _activeRoute;
        if (route != null && route.points.length >= 2) {
          if (route.isRoadRoute) {
            polylines.add(
              Polyline(
                points: route.points,
                strokeWidth: 4.8,
                color: ManipurTheme.primaryBlue,
                borderStrokeWidth: 2.0,
                borderColor: Colors.white.withValues(alpha: 0.92),
                strokeCap: StrokeCap.round,
                strokeJoin: StrokeJoin.round,
              ),
            );
          } else {
            polylines.add(
              Polyline(
                points: route.points,
                strokeWidth: 3.0,
                color: ManipurTheme.muted.withValues(alpha: 0.8),
                pattern: StrokePattern.dashed(segments: const [8, 6]),
              ),
            );
          }
        }
      } else {
        polylines.add(
          Polyline(
            points: [pickupPt, dropPt],
            strokeWidth: 4.0,
            color: ManipurTheme.primaryBlue,
          ),
        );
      }
    }

    String? routeChipText;
    Color routeChipAccent = ManipurTheme.primaryBlue;
    if (_hasRouteClient && pickupPt != null && dropPt != null) {
      final route = _activeRoute;
      if (_routeLoading == true) {
        routeChipText = 'Finding shortest road route…';
        routeChipAccent = ManipurTheme.muted;
      } else if (route != null && route.isRoadRoute) {
        final km = (route.distanceM / 1000).toStringAsFixed(1);
        routeChipText = route.provider == 'direct'
            ? 'Same point'
            : '$km km road • ~${route.etaMin} min';
        routeChipAccent = ManipurTheme.primaryBlue;
      } else if (route != null && !route.isRoadRoute) {
        final km = (route.distanceM / 1000).toStringAsFixed(1);
        routeChipText = '~$km km est. (offline)';
        routeChipAccent = ManipurTheme.muted;
      } else {
        routeChipText = 'Road route unavailable';
        routeChipAccent = ManipurTheme.muted;
      }
    }

    final isInteractive = useCenterPin
        ? widget.onCenterLocationChanged != null
        : widget.onMapTap != null;
    final hintText = useCenterPin
        ? (_isDraggingMap
            ? (widget.activePinMode == 'drop'
                ? 'Release to set Drop'
                : 'Release to set Pickup')
            : (widget.activePinMode == 'drop'
                ? 'Move map to set Drop'
                : 'Move map to set Pickup'))
        : widget.activePinMode == 'pickup'
            ? 'Tap map to move Pickup'
            : widget.activePinMode == 'drop'
                ? 'Tap map to move Drop'
                : widget.activePinMode == 'driver'
                    ? 'Tap map to move GPS'
                    : widget.badgeText;

    final centerPinColor = widget.activePinMode == 'drop'
        ? ManipurTheme.primaryBlue
        : const Color(0xFF16A34A);
    final centerPinIcon = widget.activePinMode == 'drop'
        ? Icons.flag_rounded
        : Icons.person_pin_circle_rounded;

    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ManipurTheme.border),
        boxShadow: ManipurTheme.softShadow(),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          FlutterMap(
            mapController: _mapCtrl,
            options: MapOptions(
              initialCenter: _computeCenter(),
              initialZoom: _zoom,
              minZoom: 10,
              maxZoom: 19,
              backgroundColor: LocalGeoMapLayers.backgroundColor,
              onMapReady: () => _fetchVectorForCurrentCamera(force: true),
              onPositionChanged: _onMapPositionChanged,
              onTap: (!useCenterPin && widget.onMapTap != null)
                  ? (_, latLng) => widget.onMapTap!(latLng.latitude, latLng.longitude)
                  : null,
            ),
            children: [
              if (_usingLocalGpkg)
                ...LocalGeoMapLayers.buildLayers(
                  data: _vectorData,
                  zoom: _zoom,
                )
              else
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  maxNativeZoom: 19,
                  userAgentPackageName: widget.userAgentPackageName,
                ),
              if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
              MarkerLayer(markers: markers),
            ],
          ),

          // Compact basemap attribution + GPKG/OSM switcher pill
          Positioned(
            left: 10,
            bottom: (widget.actionLabel != null && widget.onActionTap != null) ? 46 : 8,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.apiClient != null && _gpkgUnavailable != true) ...[
                  GestureDetector(
                    onTap: () {
                      final next = !_usingLocalGpkg;
                      setState(() => _localModeOverride = next);
                      if (next) _fetchVectorForCurrentCamera(force: true);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _usingLocalGpkg
                            ? ManipurTheme.primaryBlue.withValues(alpha: 0.90)
                            : Colors.white.withValues(alpha: 0.90),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: _usingLocalGpkg
                              ? ManipurTheme.primaryBlue
                              : ManipurTheme.border,
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        _usingLocalGpkg ? 'LOCAL GPKG' : 'OSM LIVE',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          color: _usingLocalGpkg ? Colors.white : ManipurTheme.ink,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.80),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      '© OpenStreetMap',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: ManipurTheme.muted),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Fixed Uber / Rapido style center pin (lifts while dragging, lands on stop)
          if (useCenterPin && widget.onCenterLocationChanged != null)
            IgnorePointer(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      transform: Matrix4.translationValues(0, _isDraggingMap ? -12 : 0, 0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: centerPinColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2.5),
                              boxShadow: [
                                BoxShadow(
                                  color: centerPinColor.withValues(alpha: 0.45),
                                  blurRadius: _isDraggingMap ? 14 : 8,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Icon(centerPinIcon, color: Colors.white, size: 20),
                          ),
                          Container(width: 3, height: 12, color: centerPinColor),
                        ],
                      ),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      width: _isDraggingMap ? 14 : 8,
                      height: _isDraggingMap ? 6 : 4,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: _isDraggingMap ? 0.18 : 0.35),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(height: 48),
                  ],
                ),
              ),
            ),

          // Top-left Mode Switcher (Pickup | Drop) OR status pill
          if (widget.showModeSwitcher && widget.onPinModeChanged != null)
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [BoxShadow(color: Color(0x260F172A), blurRadius: 8)],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ModeChip(
                      label: 'Pickup',
                      color: const Color(0xFF16A34A),
                      selected: widget.activePinMode == 'pickup',
                      onTap: () => widget.onPinModeChanged!('pickup'),
                    ),
                    _ModeChip(
                      label: 'Drop',
                      color: ManipurTheme.primaryBlue,
                      selected: widget.activePinMode == 'drop',
                      onTap: () => widget.onPinModeChanged!('drop'),
                    ),
                  ],
                ),
              ),
            )
          else if (hintText != null)
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [BoxShadow(color: Color(0x220F172A), blurRadius: 6)],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: widget.activePinMode == 'drop'
                            ? ManipurTheme.primaryBlue
                            : const Color(0xFF16A34A),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      hintText,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: ManipurTheme.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Right controls (Zoom +/- & Fit route)
          Positioned(
            right: 10,
            top: 10,
            child: Column(
              children: [
                _MiniMapBtn(
                  icon: Icons.add_rounded,
                  onTap: () => _mapCtrl.move(_mapCtrl.camera.center, (_zoom + 1).clamp(10, 19)),
                ),
                const SizedBox(height: 6),
                _MiniMapBtn(
                  icon: Icons.remove_rounded,
                  onTap: () => _mapCtrl.move(_mapCtrl.camera.center, (_zoom - 1).clamp(10, 19)),
                ),
                const SizedBox(height: 6),
                _MiniMapBtn(icon: Icons.fit_screen_rounded, onTap: _fitOrCenter, accent: true),
              ],
            ),
          ),

          // Route distance/ETA pill (shortest road route)
          if (routeChipText != null)
            Positioned(
              right: 10,
              bottom: (isInteractive && widget.showModeSwitcher && hintText != null)
                  ? 42
                  : 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: routeChipAccent.withValues(alpha: 0.25),
                  ),
                  boxShadow: const [BoxShadow(color: Color(0x220F172A), blurRadius: 6)],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _routeLoading == true
                          ? Icons.sync_rounded
                          : (_activeRoute?.isRoadRoute == true
                              ? Icons.alt_route_rounded
                              : Icons.cloud_off_rounded),
                      size: 13,
                      color: routeChipAccent,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      routeChipText,
                      style: TextStyle(
                        color: routeChipAccent == ManipurTheme.muted
                            ? ManipurTheme.muted
                            : ManipurTheme.ink,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Subtle tap-hint pill at bottom right when interactive
          if (isInteractive && widget.showModeSwitcher && hintText != null)
            Positioned(
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  hintText,
                  style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),

          // Bottom-left Expand / Action pill button
          if (widget.actionLabel != null && widget.onActionTap != null)
            Positioned(
              left: 10,
              bottom: 10,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: widget.onActionTap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      gradient: ManipurTheme.buttonGradient,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: const [BoxShadow(color: Color(0x331D4ED8), blurRadius: 8)],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.open_in_full_rounded, color: Colors.white, size: 14),
                        const SizedBox(width: 6),
                        Text(
                          widget.actionLabel!,
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DynamicPinMarker extends StatelessWidget {
  final Color color;
  final IconData icon;
  final bool active;

  const _DynamicPinMarker({required this.color, required this.icon, required this.active});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.4, end: 1.0),
      duration: const Duration(milliseconds: 280),
      curve: Curves.elasticOut,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (active)
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.22),
                shape: BoxShape.circle,
              ),
            ),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 8)],
            ),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _ModeChip({required this.label, required this.color, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: selected ? Colors.white : color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : ManipurTheme.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniMapBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool accent;

  const _MiniMapBtn({required this.icon, required this.onTap, this.accent = false});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      elevation: 2,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(icon, size: 18, color: accent ? ManipurTheme.primaryBlue : ManipurTheme.ink),
        ),
      ),
    );
  }
}
