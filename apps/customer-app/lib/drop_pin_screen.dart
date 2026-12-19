import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:manipur_core/manipur_core.dart';

class PinnedLocation {
  final double lat;
  final double lng;
  final String label;
  final String pickupTip;
  final String? landmarkId;
  final bool isPickup;

  const PinnedLocation({
    required this.lat,
    required this.lng,
    required this.label,
    this.pickupTip = '',
    this.landmarkId,
    this.isPickup = true,
  });
}

/// Rapido-style fixed center-pin map picker powered by OpenStreetMap + local landmark snapping.
class DropPinScreen extends StatefulWidget {
  final ManipurApiClient api;
  final bool isPickup;
  final bool isMeitei;
  final double initialLat;
  final double initialLng;
  final List<LandmarkModel> landmarks;

  const DropPinScreen({
    super.key,
    required this.api,
    required this.isPickup,
    required this.isMeitei,
    required this.initialLat,
    required this.initialLng,
    required this.landmarks,
  });

  @override
  State<DropPinScreen> createState() => _DropPinScreenState();
}

class _DropPinScreenState extends State<DropPinScreen> {
  final _mapCtrl = MapController();
  late LatLng _center;
  late bool _isPickup;
  double _zoom = 15.0;
  bool _isMoving = false;
  bool _resolving = false;
  Timer? _debounce;

  String _label = 'Move map or tap to place pin';
  String _pickupTip = '';
  String? _landmarkId;

  @override
  void initState() {
    super.initState();
    _center = LatLng(widget.initialLat, widget.initialLng);
    _isPickup = widget.isPickup;
    _resolve(_center);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _mapCtrl.dispose();
    super.dispose();
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    _center = camera.center;
    _zoom = camera.zoom;
    if (!_isMoving) {
      setState(() => _isMoving = true);
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 420), () {
      if (mounted) {
        setState(() => _isMoving = false);
        _resolve(_center);
      }
    });
  }

  Future<void> _resolve(LatLng point) async {
    setState(() => _resolving = true);
    try {
      final res = await widget.api.reverseGeocode(point.latitude, point.longitude);
      if (!mounted) return;
      setState(() {
        _label = (widget.isMeitei ? (res['labelMni'] ?? res['label']) : res['label']) as String;
        _pickupTip = (res['pickupTip'] ?? '') as String;
        _landmarkId = res['nearestLandmarkId'] as String?;
        _resolving = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _label = 'Pinned (${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)})';
        _pickupTip = '';
        _landmarkId = null;
        _resolving = false;
      });
    }
  }

  void _zoomBy(double delta) {
    final next = (_zoom + delta).clamp(10.0, 19.0);
    _mapCtrl.move(_center, next);
  }

  void _recenter() {
    final start = LatLng(widget.initialLat, widget.initialLng);
    _mapCtrl.move(start, 15.0);
    setState(() => _center = start);
    _resolve(start);
  }

  void _confirm() {
    Navigator.of(context).pop(
      PinnedLocation(
        lat: _center.latitude,
        lng: _center.longitude,
        label: _label,
        pickupTip: _pickupTip,
        landmarkId: _landmarkId,
        isPickup: _isPickup,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = _isPickup ? const Color(0xFF16A34A) : ManipurTheme.primaryBlue;
    final title = _isPickup ? 'Drop Pickup Pin' : 'Drop Destination Pin';
    final btnLabel = _isPickup ? 'Confirm Pickup' : 'Confirm Drop';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        flexibleSpace: ManipurTheme.gradientAppBarBackground(),
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapCtrl,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: _zoom,
              minZoom: 10,
              maxZoom: 19,
              onPositionChanged: _onPositionChanged,
              onTap: (_, pt) {
                _mapCtrl.move(pt, _zoom);
                setState(() {
                  _center = pt;
                  _isMoving = false;
                });
                _resolve(pt);
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.manipur.superapp.customer',
              ),
              MarkerLayer(
                markers: widget.landmarks
                    .map(
                      (lm) => Marker(
                        point: LatLng(lm.lat, lm.lng),
                        width: 28,
                        height: 28,
                        child: GestureDetector(
                          onTap: () {
                            final pt = LatLng(lm.lat, lm.lng);
                            _mapCtrl.move(pt, 16.0);
                            setState(() => _center = pt);
                            _resolve(pt);
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(color: ManipurTheme.primaryBlue, width: 2),
                              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4)],
                            ),
                            child: const Icon(Icons.place, size: 16, color: ManipurTheme.primaryBlue),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              RichAttributionWidget(
                attributions: [
                  TextSourceAttribution('OpenStreetMap contributors'),
                ],
              ),
            ],
          ),

          // Top Pickup / Drop switcher pill
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: Center(
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: ManipurTheme.softShadow(color: const Color(0x260F172A)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: () => setState(() => _isPickup = true),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: _isPickup ? const Color(0xFF16A34A) : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text('Pickup', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _isPickup ? Colors.white : ManipurTheme.ink)),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _isPickup = false),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: !_isPickup ? ManipurTheme.primaryBlue : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text('Drop', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: !_isPickup ? Colors.white : ManipurTheme.ink)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Fixed Center Drop-Pin (lifts while dragging, lands when idle — just like Rapido!)
          IgnorePointer(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    transform: Matrix4.translationValues(0, _isMoving ? -14 : 0, 0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(alpha: 0.45),
                                blurRadius: _isMoving ? 14 : 8,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Icon(
                            _isPickup ? Icons.person_pin_circle_rounded : Icons.flag_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        Container(width: 3, height: 14, color: accent),
                      ],
                    ),
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: _isMoving ? 14 : 8,
                    height: _isMoving ? 6 : 4,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: _isMoving ? 0.18 : 0.35),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 54), // Visually centers pin tip on exact camera.center
                ],
              ),
            ),
          ),

          // Map Controls (Zoom +/- & Recenter)
          Positioned(
            right: 14,
            bottom: 215,
            child: Column(
              children: [
                _MapBtn(icon: Icons.add_rounded, onTap: () => _zoomBy(1)),
                const SizedBox(height: 8),
                _MapBtn(icon: Icons.remove_rounded, onTap: () => _zoomBy(-1)),
                const SizedBox(height: 8),
                _MapBtn(icon: Icons.my_location_rounded, onTap: _recenter, highlight: true),
              ],
            ),
          ),

          // Bottom Confirm Card
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(color: Color(0x220F172A), blurRadius: 20, offset: Offset(0, -6)),
                ],
              ),
              child: SafeArea(
                top: false,
                child: ManipurTheme.pageFrame(
                  maxWidth: 480,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _resolving ? 'Finding nearest landmark…' : _label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                            ),
                          ),
                        ],
                      ),
                      if (_pickupTip.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('Tip: $_pickupTip', style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        '${_center.latitude.toStringAsFixed(5)}, ${_center.longitude.toStringAsFixed(5)}',
                        style: const TextStyle(fontSize: 11, color: ManipurTheme.muted, fontFamily: 'monospace'),
                      ),
                      const SizedBox(height: 14),
                      ManipurTheme.gradientButton(
                        label: btnLabel,
                        icon: Icons.check_circle_rounded,
                        loading: _resolving,
                        gradient: _isPickup
                            ? const LinearGradient(colors: [Color(0xFF15803D), Color(0xFF16A34A)])
                            : ManipurTheme.buttonGradient,
                        onPressed: _confirm,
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

class _MapBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool highlight;

  const _MapBtn({required this.icon, required this.onTap, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: highlight ? ManipurTheme.primaryBlue : ManipurTheme.ink, size: 22),
        ),
      ),
    );
  }
}
