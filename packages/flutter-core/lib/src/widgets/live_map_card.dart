import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models.dart';
import '../theme.dart';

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
  final String? badgeText;
  final String? actionLabel;
  final VoidCallback? onActionTap;
  final void Function(double lat, double lng)? onMapTap;
  final void Function(LandmarkModel landmark)? onLandmarkTap;
  final String? activePinMode; // 'pickup' | 'drop' | 'driver' | null
  final void Function(String mode)? onPinModeChanged;
  final bool showModeSwitcher;
  final String userAgentPackageName;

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
    this.badgeText,
    this.actionLabel,
    this.onActionTap,
    this.onMapTap,
    this.onLandmarkTap,
    this.activePinMode,
    this.onPinModeChanged,
    this.showModeSwitcher = false,
    this.userAgentPackageName = 'com.manipur.superapp',
  });

  @override
  State<LiveMapCard> createState() => _LiveMapCardState();
}

class _LiveMapCardState extends State<LiveMapCard> {
  final _mapCtrl = MapController();
  double _zoom = 13.5;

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
  void dispose() {
    _mapCtrl.dispose();
    super.dispose();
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

    final markers = <Marker>[
      ...widget.landmarks.map(
        (lm) => Marker(
          point: LatLng(lm.lat, lm.lng),
          width: 22,
          height: 22,
          child: GestureDetector(
            onTap: widget.onLandmarkTap != null ? () => widget.onLandmarkTap!(lm) : null,
            child: Tooltip(
              message: lm.primaryName,
              child: Center(
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: ManipurTheme.primaryBlue.withValues(alpha: 0.7),
                      width: 2,
                    ),
                    boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 3)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      if (pickupPt != null)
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
      if (dropPt != null)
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

    final polylines = <Polyline>[
      if (pickupPt != null && dropPt != null)
        Polyline(
          points: [pickupPt, dropPt],
          strokeWidth: 4.0,
          color: ManipurTheme.primaryBlue,
        ),
    ];

    final isInteractive = widget.onMapTap != null;
    final hintText = widget.activePinMode == 'pickup'
        ? 'Tap map to move Pickup'
        : widget.activePinMode == 'drop'
            ? 'Tap map to move Drop'
            : widget.activePinMode == 'driver'
                ? 'Tap map to move GPS'
                : widget.badgeText;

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
              onPositionChanged: (cam, _) => _zoom = cam.zoom,
              onTap: isInteractive
                  ? (_, latLng) => widget.onMapTap!(latLng.latitude, latLng.longitude)
                  : null,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: widget.userAgentPackageName,
              ),
              if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
              MarkerLayer(markers: markers),
            ],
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
