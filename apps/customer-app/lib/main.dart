import 'dart:async';
import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';
import 'device_location_service.dart';
import 'drop_pin_screen.dart';

void main() {
  runApp(const ManipurCustomerApp());
}

class ManipurCustomerApp extends StatefulWidget {
  const ManipurCustomerApp({super.key});

  @override
  State<ManipurCustomerApp> createState() => _ManipurCustomerAppState();
}

class _ManipurCustomerAppState extends State<ManipurCustomerApp> {
  final _api = ManipurApiClient();
  String _locale = AppConfig.defaultLocale;
  bool _loggedIn = false;
  bool _checkingSession = true;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    await _api.loadSavedToken();
    if (_api.token != null && _api.token!.isNotEmpty) {
      try {
        await _api.getActiveRide();
        if (mounted) {
          setState(() {
            _loggedIn = true;
            _checkingSession = false;
          });
          return;
        }
      } catch (_) {
        await _api.clearToken();
      }
    }
    if (mounted) setState(() => _checkingSession = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = ManipurStrings(_locale);
    if (_checkingSession) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ManipurTheme.light(isMeitei: s.isMeitei),
        home: Scaffold(
          body: ManipurTheme.gradientScaffoldBody(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ManipurTheme.brandLogo(size: 88, padding: 5),
                  const SizedBox(height: 18),
                  const CircularProgressIndicator(),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return MaterialApp(
      title: s.appTitle,
      debugShowCheckedModeBanner: false,
      theme: ManipurTheme.light(isMeitei: s.isMeitei),
      home: _loggedIn
          ? CustomerHomeScreen(
              api: _api,
              strings: s,
              onToggleLocale: () => setState(() => _locale = s.isMeitei ? 'en' : 'mni-Mtei'),
              onLogout: () async {
                await _api.logout();
                setState(() => _loggedIn = false);
              },
            )
          : LoginScreen(
              api: _api,
              strings: s,
              onToggleLocale: () => setState(() => _locale = s.isMeitei ? 'en' : 'mni-Mtei'),
              onLoggedIn: () => setState(() => _loggedIn = true),
            ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  final ManipurApiClient api;
  final ManipurStrings strings;
  final VoidCallback onToggleLocale;
  final VoidCallback onLoggedIn;

  const LoginScreen({
    super.key,
    required this.api,
    required this.strings,
    required this.onToggleLocale,
    required this.onLoggedIn,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _adultAccepted = false;
  bool _obscure = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_userCtrl.text.trim().isEmpty || _passCtrl.text.isEmpty) {
      setState(() => _error = 'Enter username and password.');
      return;
    }
    if (!_adultAccepted) {
      setState(() => _error = 'Please confirm 18+ and DPDP notice.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.api.loginWithPassword(
        username: _userCtrl.text.trim(),
        password: _passCtrl.text,
      );
      await widget.api.recordConsent(
        purposeCode: 'CORE_SERVICE',
        locale: widget.strings.locale,
      );
      widget.onLoggedIn();
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return Scaffold(
      body: ManipurTheme.gradientScaffoldBody(
        child: SingleChildScrollView(
          child: Column(
            children: [
              // Rich Gradient Blue Hero Banner
              Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  gradient: ManipurTheme.headerGradient,
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
                  boxShadow: [
                    BoxShadow(color: Color(0x281D4ED8), blurRadius: 24, offset: Offset(0, 10)),
                  ],
                ),
                child: SafeArea(
                  bottom: false,
                  child: ManipurTheme.pageFrame(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 54),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: widget.onToggleLocale,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                                  ),
                                  child: Text(
                                    s.isMeitei ? 'EN' : 'ꯃꯩꯇꯩ',
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ManipurTheme.brandLogo(size: 84, padding: 5),
                          const SizedBox(height: 14),
                          Text(
                            s.appTitle,
                            style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Fast, safe rides across Imphal',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Overlapping Clean White Sign-In Card
              Transform.translate(
                offset: const Offset(0, -30),
                child: ManipurTheme.pageFrame(
                  maxWidth: 440,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: ManipurTheme.border),
                        boxShadow: ManipurTheme.softShadow(),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Welcome back', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                          const SizedBox(height: 4),
                          const Text('Sign in to book your next ride', style: TextStyle(fontSize: 13, color: ManipurTheme.muted)),
                          const SizedBox(height: 20),
                          TextField(
                            controller: _userCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Username',
                              prefixIcon: Icon(Icons.person_outline_rounded, color: ManipurTheme.primaryBlue),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _passCtrl,
                            obscureText: _obscure,
                            onSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline_rounded, color: ManipurTheme.primaryBlue),
                              suffixIcon: IconButton(
                                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: ManipurTheme.muted),
                                onPressed: () => setState(() => _obscure = !_obscure),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          CheckboxListTile(
                            value: _adultAccepted,
                            onChanged: (v) => setState(() => _adultAccepted = v ?? false),
                            activeColor: ManipurTheme.primaryBlue,
                            title: Text(s.adultConfirm, style: const TextStyle(fontSize: 12.5, color: ManipurTheme.muted)),
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: ManipurTheme.dangerBg,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(_error!, style: const TextStyle(color: ManipurTheme.danger, fontSize: 12.5, fontWeight: FontWeight.w600)),
                            ),
                          ],
                          const SizedBox(height: 18),
                          ManipurTheme.gradientButton(
                            label: 'Sign In',
                            icon: Icons.arrow_forward_rounded,
                            loading: _loading,
                            onPressed: _submit,
                          ),
                          const SizedBox(height: 14),
                          Center(
                            child: Text(
                              'Server: ${widget.api.baseUrl}',
                              style: const TextStyle(fontSize: 11, color: ManipurTheme.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CustomerHomeScreen extends StatefulWidget {
  final ManipurApiClient api;
  final ManipurStrings strings;
  final VoidCallback onToggleLocale;
  final VoidCallback onLogout;

  const CustomerHomeScreen({
    super.key,
    required this.api,
    required this.strings,
    required this.onToggleLocale,
    required this.onLogout,
  });

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  bool _offline = false;
  bool _zonePaused = false;
  String _pauseMsg = '';
  bool _foodEnabled = false;
  bool _parcelEnabled = false;
  bool _googlePlacesEnabled = false;
  bool _osmSearchEnabled = false;
  int? _placesDbCount;
  String _helpline = '';
  List<LandmarkModel> _landmarks = [];
  LandmarkModel? _pickup;
  LandmarkModel? _drop;
  PinnedLocation? _pickupPin;
  PinnedLocation? _dropPin;
  bool _pickupIsCurrentLocation = false;
  bool _locatingPickup = false;
  int _mapFocusVersion = 0;
  double? _mapFocusLat;
  double? _mapFocusLng;
  String _mapPinMode = 'pickup'; // 'pickup' | 'drop'
  bool? _pinEditUnlocked; // When drop is set, map panning stays locked until user taps Pickup/Drop manually
  List<FareQuoteModel> _quotes = [];

  bool get _hasDrop => _dropPin != null || _drop != null;
  bool get _isCenterPinActive =>
      _activeRide == null && (!_hasDrop || _pinEditUnlocked == true);
  List<NearbyVehicleModel> _nearbyVehicles = [];
  RideModel? _activeRide;
  String? _lastCompletedRideId;
  String? _lastBootstrapSig;
  String? _error;
  String? _infoMsg;
  Timer? _syncTimer;
  bool _syncing = false;
  bool _userCancelled = false;

  @override
  void initState() {
    super.initState();
    _loadCachedFirst();
    _loadAll(includeLandmarks: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_useCurrentLocation(silent: true));
      }
    });
    _syncTimer = Timer.periodic(const Duration(seconds: 2), (_) => _loadAll());
  }

  Future<void> _loadCachedFirst() async {
    final boot = await widget.api.loadCachedBootstrap();
    final lms = await widget.api.loadCachedLandmarks();
    if (!mounted) return;
    setState(() {
      if (boot != null) {
        _helpline = (boot['helplinePhone'] ?? _helpline) as String;
      }
      if (_landmarks.isEmpty && lms.isNotEmpty) {
        _landmarks = lms;
        // Leave both pickup (GPS default) and drop unset until resolved or chosen.
      }
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

  bool _nearbyListChanged(List<NearbyVehicleModel> next) {
    if (_nearbyVehicles.length != next.length) return true;
    for (var i = 0; i < next.length; i++) {
      final a = _nearbyVehicles[i];
      final b = next[i];
      if (a.id != b.id ||
          a.vehicleCategory != b.vehicleCategory ||
          a.lat != b.lat ||
          a.lng != b.lng ||
          a.etaMin != b.etaMin) {
        return true;
      }
    }
    return false;
  }

  bool _rideChanged(RideModel? prev, RideModel? next) {
    if (prev == null && next == null) return false;
    if (prev == null || next == null) return true;
    return prev.id != next.id ||
        prev.status != next.status ||
        prev.finalFarePaise != next.finalFarePaise ||
        prev.driver?['lat'] != next.driver?['lat'] ||
        prev.driver?['lng'] != next.driver?['lng'];
  }

  Future<void> _loadAll({bool includeLandmarks = false}) async {
    if (_syncing) return;
    _syncing = true;
    try {
      final boot = await widget.api.bootstrap();
      final flags = boot['featureFlags'] as Map<String, dynamic>;
      final zone = boot['zone'] as Map<String, dynamic>;
      final lms = (includeLandmarks || _landmarks.isEmpty)
          ? await widget.api.searchLandmarks('')
          : _landmarks;
      final active = await widget.api.getActiveRide();

      List<NearbyVehicleModel> nearby = _nearbyVehicles;
      if (active == null) {
        final centerLat = _pickupPin?.lat ??
            _pickup?.lat ??
            (lms.isNotEmpty ? lms.first.lat : 24.8074);
        final centerLng = _pickupPin?.lng ??
            _pickup?.lng ??
            (lms.isNotEmpty ? lms.first.lng : 93.9410);
        try {
          nearby = await widget.api.getNearbyVehicles(
            lat: centerLat,
            lng: centerLng,
          );
        } catch (_) {}
      }

      final nextZonePaused = zone['status'] == 'PAUSED';
      final nextPauseMsg = (zone['pause_message_en'] ?? '') as String;
      final nextFood = flags['food_enabled'] == true;
      final nextParcel = flags['parcel_enabled'] == true;
      final geo = boot['geo'] as Map<String, dynamic>?;
      final nextGoogle = geo?['googlePlacesEnabled'] == true;
      final nextOsm = geo?['osmSearchEnabled'] == true;
      final nextPlacesCount = (geo?['placesDbCount'] as num?)?.toInt() ?? 0;
      final nextHelpline = (boot['helplinePhone'] ?? '') as String;
      final bootSig =
          '$nextZonePaused|$nextPauseMsg|$nextFood|$nextParcel|$nextGoogle|$nextOsm|$nextPlacesCount|$nextHelpline';
      if (bootSig != _lastBootstrapSig) {
        _lastBootstrapSig = bootSig;
        await widget.api.cacheBootstrap(boot);
      }
      if (includeLandmarks && lms.isNotEmpty) {
        await widget.api.cacheLandmarks(lms);
      }

      if (!mounted) return;
      final nextNearby = active == null ? nearby : const <NearbyVehicleModel>[];
      final didChange = _offline ||
          _error != null ||
          _zonePaused != nextZonePaused ||
          _pauseMsg != nextPauseMsg ||
          _foodEnabled != nextFood ||
          _parcelEnabled != nextParcel ||
          _googlePlacesEnabled != nextGoogle ||
          _osmSearchEnabled != nextOsm ||
          (_placesDbCount ?? 0) != nextPlacesCount ||
          _helpline != nextHelpline ||
          !identical(_landmarks, lms) ||
          _rideChanged(_activeRide, active) ||
          _nearbyListChanged(nextNearby);
      if (!didChange) return;

      String? rateRideId;
      setState(() {
        final prevRide = _activeRide;
        final prevStatus = prevRide?.status;
        _offline = false;
        _error = null;
        _zonePaused = nextZonePaused;
        _pauseMsg = nextPauseMsg;
        _foodEnabled = nextFood;
        _parcelEnabled = nextParcel;
        _googlePlacesEnabled = nextGoogle;
        _osmSearchEnabled = nextOsm;
        _placesDbCount = nextPlacesCount;
        _helpline = nextHelpline;
        _landmarks = lms;
        _nearbyVehicles = nextNearby;
        if (lms.isEmpty) {
          _pickup = null;
          _drop = null;
        } else {
          // Only refresh explicitly chosen landmarks; do not pre-select default pickup or drop.
          if (_pickup != null) {
            final matches = lms.where((l) => l.id == _pickup!.id);
            _pickup = matches.isNotEmpty ? matches.first : null;
          }
          if (_drop != null) {
            final matches = lms.where((l) => l.id == _drop!.id);
            _drop = matches.isNotEmpty ? matches.first : null;
          }
        }
        if (prevStatus != null && active == null && !_userCancelled) {
          _infoMsg = prevStatus == 'TRIP_STARTED'
              ? 'Trip completed! Thank you for riding.'
              : 'Ride ended.';
          if (prevStatus == 'TRIP_STARTED' && prevRide != null) {
            rateRideId = prevRide.id;
            _lastCompletedRideId = prevRide.id;
          }
        }
        _userCancelled = false;
        _activeRide = active;
      });
      if (rateRideId != null && mounted) {
        _showRatingDialog(rateRideId!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _offline = true;
        _error = '$e';
      });
    } finally {
      _syncing = false;
    }
  }

  Future<void> _showRatingDialog(String rideId) async {
    int stars = 5;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Rate your ride'),
          content: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              5,
              (i) => IconButton(
                icon: Icon(i < stars ? Icons.star_rounded : Icons.star_border_rounded, color: Colors.amber, size: 34),
                onPressed: () => setD(() => stars = i + 1),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Skip')),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  await widget.api.rateRide(rideId, stars);
                  if (mounted) setState(() => _infoMsg = 'Thanks for rating $stars★!');
                } catch (e) {
                  if (mounted) setState(() => _error = '$e');
                }
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _shareActiveTrip() async {
    if (_activeRide == null) return;
    try {
      final res = await widget.api.shareTrip(_activeRide!.id);
      if (!mounted) return;
      setState(() => _infoMsg = 'Share link: ${widget.api.baseUrl}${res['sharePath']}');
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  Future<void> _openSupportDialog() async {
    final subjCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Contact Support'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: subjCtrl, decoration: const InputDecoration(labelText: 'Subject')),
            const SizedBox(height: 10),
            TextField(controller: msgCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Message')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final subj = subjCtrl.text.trim();
              final msg = msgCtrl.text.trim();
              if (subj.isEmpty || msg.isEmpty) return;
              Navigator.pop(ctx);
              try {
                final res = await widget.api.createSupportTicket(
                  bookingId: _activeRide?.id ?? _lastCompletedRideId,
                  subject: subj,
                  message: msg,
                );
                if (mounted) setState(() => _infoMsg = 'Support ticket opened (${res['ticketId']}).');
              } catch (e) {
                if (mounted) setState(() => _error = '$e');
              }
            },
            child: const Text('Send'),
          ),
        ],
      ),
    );
    subjCtrl.dispose();
    msgCtrl.dispose();
  }

  Future<void> _refreshNearbyVehicles({double? lat, double? lng}) async {
    if (_activeRide != null) return;
    final targetLat = lat ?? _pickupPin?.lat ?? _pickup?.lat ?? 24.8074;
    final targetLng = lng ?? _pickupPin?.lng ?? _pickup?.lng ?? 93.9410;
    try {
      final vehicles = await widget.api.getNearbyVehicles(
        lat: targetLat,
        lng: targetLng,
      );
      if (mounted && _activeRide == null) setState(() => _nearbyVehicles = vehicles);
    } catch (_) {}
  }

  Future<void> _useCurrentLocation({bool silent = false}) async {
    if (_locatingPickup || _activeRide != null) return;
    setState(() {
      _locatingPickup = true;
      if (!silent) _error = null;
    });
    try {
      final fix = await DeviceLocationService.getCurrentLocation();
      String label =
          'Current location (${fix.lat.toStringAsFixed(5)}, ${fix.lng.toStringAsFixed(5)})';
      String tip = '';
      String? lmId;
      try {
        final res = await widget.api.reverseGeocode(fix.lat, fix.lng);
        label = (widget.strings.isMeitei
            ? (res['labelMni'] ?? res['label'])
            : res['label']) as String;
        tip = (res['pickupTip'] ?? '') as String;
        lmId = res['nearestLandmarkId'] as String?;
      } catch (_) {}
      if (!mounted || _activeRide != null) return;
      final pin = PinnedLocation(
        lat: fix.lat,
        lng: fix.lng,
        label: label,
        pickupTip: tip,
        landmarkId: lmId,
        isPickup: true,
      );
      setState(() {
        _pickupPin = pin;
        _pickupIsCurrentLocation = true;
        _mapPinMode = 'drop';
        if (_hasDrop) {
          _pinEditUnlocked = false;
        }
        _quotes = [];
        _mapFocusLat = fix.lat;
        _mapFocusLng = fix.lng;
        _mapFocusVersion++;
        _infoMsg = 'Pickup set to current location: $label';
      });
      unawaited(_refreshNearbyVehicles(lat: fix.lat, lng: fix.lng));
    } on DeviceLocationException catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _locatingPickup = false);
    }
  }

  Future<void> _handleHomeCenterChanged(double lat, double lng) async {
    if (_activeRide != null || !_isCenterPinActive) return;
    final isPickup = _mapPinMode == 'pickup';
    String label = 'Pinned (${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)})';
    String tip = '';
    String? lmId;
    try {
      final res = await widget.api.reverseGeocode(lat, lng);
      label = (widget.strings.isMeitei ? (res['labelMni'] ?? res['label']) : res['label']) as String;
      tip = (res['pickupTip'] ?? '') as String;
      lmId = res['nearestLandmarkId'] as String?;
    } catch (_) {}
    if (!mounted || _activeRide != null || !_isCenterPinActive) return;
    if ((_mapPinMode == 'pickup') != isPickup) return;
    final pin = PinnedLocation(
      lat: lat,
      lng: lng,
      label: label,
      pickupTip: tip,
      landmarkId: lmId,
      isPickup: isPickup,
    );
    setState(() {
      if (isPickup) {
        _pickupPin = pin;
        _pickupIsCurrentLocation = false;
        _infoMsg = 'Pickup set: $label';
      } else {
        _dropPin = pin;
        _infoMsg = 'Drop set: $label';
      }
      _quotes = [];
    });
    if (isPickup) {
      unawaited(_refreshNearbyVehicles(lat: lat, lng: lng));
    }
  }

  void _switchHomePinMode(String mode) {
    final targetLat = mode == 'pickup'
        ? (_pickupPin?.lat ?? _pickup?.lat)
        : (_dropPin?.lat ?? _drop?.lat);
    final targetLng = mode == 'pickup'
        ? (_pickupPin?.lng ?? _pickup?.lng)
        : (_dropPin?.lng ?? _drop?.lng);
    setState(() {
      _mapPinMode = mode;
      _pinEditUnlocked = true;
      if (targetLat != null && targetLng != null) {
        _mapFocusLat = targetLat;
        _mapFocusLng = targetLng;
        _mapFocusVersion++;
      }
    });
  }

  Future<void> _openDropSearchSheet() async {
    final selected = await showModalBottomSheet<LandmarkModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _DestinationSearchSheet(
        api: widget.api,
        landmarks: _landmarks,
        isMeitei: widget.strings.isMeitei,
        googlePlacesEnabled: _googlePlacesEnabled,
        osmSearchEnabled: _osmSearchEnabled,
        placesDbCount: _placesDbCount,
        onPickOnMap: () {
          Navigator.of(context).pop();
          _openPinPicker(isPickup: false);
        },
      ),
    );
    if (selected == null || !mounted) return;
    final isExternalPlace = selected.source == 'google' ||
        selected.source == 'osm' ||
        selected.id.startsWith('gplace:') ||
        selected.id.startsWith('osm:');
    setState(() {
      if (isExternalPlace) {
        _dropPin = PinnedLocation(
          lat: selected.lat,
          lng: selected.lng,
          label: selected.primaryName,
          pickupTip: selected.pickupTip,
          isPickup: false,
        );
      } else {
        _drop = selected;
        _dropPin = null;
      }
      _pinEditUnlocked = false;
      _mapPinMode = 'drop';
      _quotes = [];
      _mapFocusLat = selected.lat;
      _mapFocusLng = selected.lng;
      _mapFocusVersion++;
      _infoMsg = 'Drop set: ${isExternalPlace ? selected.primaryName : selected.displayName(widget.strings.isMeitei)}';
    });
  }

  Future<void> _openPinPicker({required bool isPickup}) async {
    final seed = isPickup ? (_pickupPin != null ? null : _pickup) : (_dropPin != null ? null : _drop);
    final initLat = isPickup
        ? (_pickupPin?.lat ?? seed?.lat ?? 24.8074)
        : (_dropPin?.lat ?? seed?.lat ?? 24.7600);
    final initLng = isPickup
        ? (_pickupPin?.lng ?? seed?.lng ?? 93.9410)
        : (_dropPin?.lng ?? seed?.lng ?? 93.8967);

    final picked = await Navigator.of(context).push<PinnedLocation>(
      MaterialPageRoute(
        builder: (_) => DropPinScreen(
          api: widget.api,
          isPickup: isPickup,
          isMeitei: widget.strings.isMeitei,
          initialLat: initLat,
          initialLng: initLng,
          landmarks: _landmarks,
          initialNearbyVehicles: _nearbyVehicles,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (picked.isPickup) {
        _pickupPin = picked;
        _pickupIsCurrentLocation = false;
        _mapPinMode = 'drop';
        if (_hasDrop) {
          _pinEditUnlocked = false;
        }
      } else {
        _dropPin = picked;
        _mapPinMode = 'drop';
        _pinEditUnlocked = false;
      }
      _quotes = [];
      _infoMsg = picked.isPickup ? 'Pickup pin set: ${picked.label}' : 'Drop pin set: ${picked.label}';
    });
    if (picked.isPickup) {
      unawaited(_refreshNearbyVehicles(lat: picked.lat, lng: picked.lng));
    }
  }

  Future<void> _fetchQuotes() async {
    if (_pickupPin == null && _pickup == null) {
      setState(() => _error = 'Please set your pickup location (use GPS, tap the map, or choose a landmark).');
      return;
    }
    if (_dropPin == null && _drop == null) {
      setState(() => _error = 'Please set your destination location.');
      return;
    }
    setState(() => _error = null);
    try {
      final q = await widget.api.getRideQuotes(
        pickupLandmarkId: _pickupPin == null ? _pickup!.id : null,
        pickupLat: _pickupPin?.lat,
        pickupLng: _pickupPin?.lng,
        pickupLabel: _pickupPin?.label,
        dropLandmarkId: _dropPin == null ? _drop!.id : null,
        dropLat: _dropPin?.lat,
        dropLng: _dropPin?.lng,
        dropLabel: _dropPin?.label,
      );
      setState(() => _quotes = q);
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  Future<void> _book(FareQuoteModel q) async {
    setState(() {
      _error = null;
      _infoMsg = null;
    });
    try {
      final ride = await widget.api.bookRide(quoteId: q.quoteId);
      setState(() {
        _activeRide = ride;
        _quotes = [];
        _infoMsg = ride.status == 'NO_PROVIDER_AVAILABLE'
            ? 'No matching driver is online right now.'
            : 'Ride requested — waiting for driver to accept.';
      });
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  Future<void> _cancel() async {
    if (_activeRide == null) return;
    try {
      _userCancelled = true;
      await widget.api.cancelRide(_activeRide!.id);
      setState(() {
        _activeRide = null;
        _infoMsg = 'Ride cancelled.';
      });
    } catch (e) {
      _userCancelled = false;
      setState(() => _error = '$e');
    }
  }

  IconData _vehicleIcon(String vcat) {
    switch (vcat) {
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

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ManipurTheme.brandLogo(size: 32, padding: 2, shadow: false),
            const SizedBox(width: 10),
            Flexible(
              child: Text(s.appTitle, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        flexibleSpace: ManipurTheme.gradientAppBarBackground(),
        actions: [
          IconButton(icon: const Icon(Icons.support_agent_rounded), onPressed: _openSupportDialog, tooltip: 'Support'),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: () => _loadAll(includeLandmarks: true)),
          TextButton(
            onPressed: widget.onToggleLocale,
            child: Text(s.isMeitei ? 'EN' : 'ꯃꯩꯇꯩ', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
          IconButton(icon: const Icon(Icons.logout_rounded), onPressed: widget.onLogout),
        ],
      ),
      body: ManipurTheme.gradientScaffoldBody(
        child: Column(
          children: [
            ConnectionBanner(
              isOffline: _offline,
              isZonePaused: _zonePaused,
              message: _zonePaused ? '${s.zonePausedTitle}: $_pauseMsg' : s.offlineBanner,
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _loadAll(includeLandmarks: true),
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                  children: [
                    ManipurTheme.pageFrame(
                      maxWidth: 520,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Service Selector Row
                          Row(
                            children: [
                              _ServicePill(icon: Icons.directions_car_rounded, label: s.ride, active: true),
                              if (_foodEnabled) ...[
                                const SizedBox(width: 10),
                                _ServicePill(icon: Icons.restaurant_rounded, label: s.food, active: true),
                              ],
                              if (_parcelEnabled) ...[
                                const SizedBox(width: 10),
                                _ServicePill(icon: Icons.local_shipping_rounded, label: s.delivery, active: true),
                              ],
                            ],
                          ),
                          const SizedBox(height: 14),

                          if (_activeRide == null) ...[
                            // Modern "Where to?" Booking Card (top, directly below Ride bar)
                            Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: ManipurTheme.border),
                                boxShadow: ManipurTheme.softShadow(),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Where are you going?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                                  const SizedBox(height: 4),
                                  const Text('Search your destination or move the map under the pin', style: TextStyle(fontSize: 12.5, color: ManipurTheme.muted)),
                                  const SizedBox(height: 14),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: _pickupPin != null
                                            ? InputDecorator(
                                                decoration: InputDecoration(
                                                  labelText: _pickupIsCurrentLocation
                                                      ? '${s.pickup} (Current Location)'
                                                      : '${s.pickup} (Pinned)',
                                                  prefixIcon: Icon(
                                                    _pickupIsCurrentLocation
                                                        ? Icons.my_location_rounded
                                                        : Icons.person_pin_circle_rounded,
                                                    color: const Color(0xFF16A34A),
                                                    size: 20,
                                                  ),
                                                  suffixIcon: IconButton(
                                                    icon: const Icon(Icons.close_rounded, size: 18),
                                                    onPressed: () {
                                                      setState(() {
                                                        _pickupPin = null;
                                                        _pickupIsCurrentLocation = false;
                                                        _mapPinMode = 'pickup';
                                                        _pinEditUnlocked = true;
                                                      });
                                                      unawaited(_refreshNearbyVehicles(lat: _pickup?.lat, lng: _pickup?.lng));
                                                    },
                                                  ),
                                                ),
                                                child: Text(_pickupPin!.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                                              )
                                            : (_locatingPickup && _pickup == null)
                                                ? InputDecorator(
                                                    decoration: InputDecoration(
                                                      labelText: '${s.pickup} (Current Location)',
                                                      prefixIcon: const Icon(
                                                        Icons.my_location_rounded,
                                                        color: Color(0xFF16A34A),
                                                        size: 20,
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      'Detecting current location…',
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(fontSize: 13.5, color: ManipurTheme.muted),
                                                    ),
                                                  )
                                                : DropdownButtonFormField<LandmarkModel>(
                                                    value: _pickup,
                                                    isExpanded: true,
                                                    hint: const Text(
                                                      'Choose pickup or move the map',
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(fontSize: 13),
                                                    ),
                                                    decoration: InputDecoration(
                                                      labelText: s.pickup,
                                                      prefixIcon: const Icon(Icons.circle, color: Color(0xFF16A34A), size: 12),
                                                    ),
                                                    items: _landmarks
                                                        .map((l) => DropdownMenuItem(value: l, child: Text(l.displayName(s.isMeitei), overflow: TextOverflow.ellipsis)))
                                                        .toList(),
                                                    onChanged: (v) {
                                                      setState(() {
                                                        _pickup = v;
                                                        _pickupIsCurrentLocation = false;
                                                        if (v != null) {
                                                          _mapPinMode = 'drop';
                                                          if (_hasDrop) {
                                                            _pinEditUnlocked = false;
                                                          }
                                                          _mapFocusLat = v.lat;
                                                          _mapFocusLng = v.lng;
                                                          _mapFocusVersion++;
                                                        }
                                                      });
                                                      if (v != null) {
                                                        unawaited(_refreshNearbyVehicles(lat: v.lat, lng: v.lng));
                                                      }
                                                    },
                                                  ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton.filledTonal(
                                        tooltip: 'Use current location for pickup',
                                        style: IconButton.styleFrom(
                                          backgroundColor: const Color(0xFFDCFCE7),
                                          foregroundColor: const Color(0xFF15803D),
                                          minimumSize: const Size(48, 48),
                                        ),
                                        icon: _locatingPickup
                                            ? const SizedBox(
                                                width: 18,
                                                height: 18,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Color(0xFF15803D),
                                                ),
                                              )
                                            : const Icon(Icons.my_location_rounded),
                                        onPressed: _locatingPickup
                                            ? null
                                            : () => _useCurrentLocation(),
                                      ),
                                      const SizedBox(width: 6),
                                      IconButton.filledTonal(
                                        tooltip: 'Adjust pickup on full map',
                                        style: IconButton.styleFrom(
                                          backgroundColor: const Color(0xFFDCFCE7),
                                          foregroundColor: const Color(0xFF15803D),
                                          minimumSize: const Size(48, 48),
                                        ),
                                        icon: const Icon(Icons.map_rounded),
                                        onPressed: () => _openPinPicker(isPickup: true),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  // Prominent Uber/Rapido-style Drop Location Search Bar
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: Material(
                                          color: Colors.transparent,
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(14),
                                            onTap: _openDropSearchSheet,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                              decoration: BoxDecoration(
                                                color: ManipurTheme.surfaceSoft,
                                                borderRadius: BorderRadius.circular(14),
                                                border: Border.all(
                                                  color: ManipurTheme.primaryBlue,
                                                  width: 1.8,
                                                ),
                                                boxShadow: const [
                                                  BoxShadow(
                                                    color: Color(0x181D4ED8),
                                                    blurRadius: 10,
                                                    offset: Offset(0, 3),
                                                  ),
                                                ],
                                              ),
                                              child: Row(
                                                children: [
                                                  Container(
                                                    width: 30,
                                                    height: 30,
                                                    decoration: const BoxDecoration(
                                                      color: ManipurTheme.primaryBlue,
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: const Icon(
                                                      Icons.search_rounded,
                                                      color: Colors.white,
                                                      size: 18,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 10),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Text(
                                                          _dropPin != null
                                                              ? '${s.destination} (Pinned)'
                                                              : s.destination,
                                                          style: const TextStyle(
                                                            fontSize: 11,
                                                            fontWeight: FontWeight.w700,
                                                            color: ManipurTheme.primaryBlue,
                                                          ),
                                                        ),
                                                        const SizedBox(height: 1),
                                                        Text(
                                                          _dropPin?.label ??
                                                              _drop?.displayName(s.isMeitei) ??
                                                              'Search drop location…',
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 15,
                                                            fontWeight: (_dropPin != null || _drop != null)
                                                                ? FontWeight.w800
                                                                : FontWeight.w600,
                                                            color: (_dropPin != null || _drop != null)
                                                                ? ManipurTheme.ink
                                                                : ManipurTheme.muted,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  if (_dropPin != null || _drop != null)
                                                    IconButton(
                                                      visualDensity: VisualDensity.compact,
                                                      tooltip: 'Clear drop location',
                                                      icon: const Icon(Icons.close_rounded, size: 18, color: ManipurTheme.primaryBlueDark),
                                                      onPressed: () => setState(() {
                                                        _dropPin = null;
                                                        _drop = null;
                                                        _pinEditUnlocked = false;
                                                        _mapPinMode = 'drop';
                                                        _quotes = [];
                                                      }),
                                                    )
                                                  else
                                                    const Icon(
                                                      Icons.arrow_forward_ios_rounded,
                                                      size: 14,
                                                      color: ManipurTheme.primaryBlue,
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton.filledTonal(
                                        tooltip: 'Adjust destination on full map',
                                        style: IconButton.styleFrom(
                                          backgroundColor: ManipurTheme.primaryBlue,
                                          foregroundColor: Colors.white,
                                          minimumSize: const Size(52, 52),
                                        ),
                                        icon: const Icon(Icons.map_rounded),
                                        onPressed: () => _openPinPicker(isPickup: false),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  ManipurTheme.gradientButton(
                                    label: s.getQuotes,
                                    icon: Icons.search_rounded,
                                    onPressed: (_offline || _zonePaused) ? null : _fetchQuotes,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],

                          if (_infoMsg != null) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: ManipurTheme.okBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFBBF7D0)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.check_circle_rounded, color: ManipurTheme.okGreen, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(_infoMsg!, style: const TextStyle(color: ManipurTheme.okGreen, fontWeight: FontWeight.w600, fontSize: 13))),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],

                          if (_error != null) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: ManipurTheme.dangerBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFFECACA)),
                              ),
                              child: Text(_error!, style: const TextStyle(color: ManipurTheme.danger, fontSize: 13)),
                            ),
                            const SizedBox(height: 12),
                          ],

                          if (_activeRide == null && _quotes.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.only(left: 4, bottom: 8),
                              child: Text('Available rides', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                            ),
                            ..._quotes.map((q) => Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: ManipurTheme.border),
                                    boxShadow: ManipurTheme.softShadow(color: const Color(0x0D1D4ED8)),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 48,
                                        height: 48,
                                        decoration: BoxDecoration(
                                          color: ManipurTheme.surfaceSoft,
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Icon(_vehicleIcon(q.vehicleCategory), color: ManipurTheme.primaryBlue, size: 26),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(s.isMeitei ? q.labelMni : q.label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: ManipurTheme.ink)),
                                            const SizedBox(height: 2),
                                            Text('${(q.distanceM / 1000).toStringAsFixed(1)} km • ~${q.etaMin} min • incl. GST',
                                                style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Text(formatInr(q.totalPaise), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: ManipurTheme.ink)),
                                          const SizedBox(height: 6),
                                          InkWell(
                                            borderRadius: BorderRadius.circular(10),
                                            onTap: () => _book(q),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                              decoration: BoxDecoration(
                                                gradient: ManipurTheme.buttonGradient,
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: Text(s.bookCash, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                )),
                            const SizedBox(height: 6),
                          ],

                          // Live Dynamic Home Map (Uber/Rapido fixed center-pin drag)
                          LiveMapCard(
                            height: 245,
                            pickupLat: _activeRide?.pickupLat ?? _pickupPin?.lat ?? _pickup?.lat,
                            pickupLng: _activeRide?.pickupLng ?? _pickupPin?.lng ?? _pickup?.lng,
                            dropLat: _activeRide?.dropLat ?? _dropPin?.lat ?? _drop?.lat,
                            dropLng: _activeRide?.dropLng ?? _dropPin?.lng ?? _drop?.lng,
                            driverLat: (_activeRide?.driver?['lat'] as num?)?.toDouble(),
                            driverLng: (_activeRide?.driver?['lng'] as num?)?.toDouble(),
                            landmarks: _landmarks,
                            nearbyVehicles: _activeRide == null ? _nearbyVehicles : const [],
                            onVehicleTap: _activeRide == null
                                ? (v) => setState(() {
                                      final km = (v.distanceM / 1000).toStringAsFixed(1);
                                      _infoMsg = '${v.shortLabel} available • $km km (~${v.etaMin} min away)';
                                    })
                                : null,
                            badgeText: _activeRide != null ? 'Live Ride Map' : null,
                            showModeSwitcher: _activeRide == null,
                            activePinMode: _isCenterPinActive ? _mapPinMode : null,
                            onPinModeChanged: _activeRide == null ? _switchHomePinMode : null,
                            centerPinMode: _isCenterPinActive,
                            onCenterLocationChanged:
                                _isCenterPinActive ? _handleHomeCenterChanged : null,
                            actionLabel: _activeRide == null ? 'Full Map' : null,
                            onActionTap: _activeRide == null
                                ? () => _openPinPicker(isPickup: _mapPinMode == 'pickup')
                                : null,
                            focusVersion: _mapFocusVersion,
                            focusLat: _mapFocusLat,
                            focusLng: _mapFocusLng,
                            apiClient: widget.api,
                            userAgentPackageName: 'com.manipur.superapp.customer',
                          ),
                          if (_activeRide == null && (!_offline || _nearbyVehicles.isNotEmpty)) ...[
                            const SizedBox(height: 10),
                            _NearbyVehiclesBar(vehicles: _nearbyVehicles),
                          ],
                          const SizedBox(height: 14),

                          if (_activeRide != null) ...[
                            // Polished Active Ride Tracker Card
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: ManipurTheme.border),
                                boxShadow: ManipurTheme.softShadow(),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                                    decoration: const BoxDecoration(
                                      gradient: ManipurTheme.headerGradient,
                                      borderRadius: BorderRadius.vertical(top: Radius.circular(19)),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(_activeRide!.bookingCode, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(alpha: 0.22),
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(_activeRide!.status, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11)),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(18),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        ManipurTheme.routeTimeline(
                                          pickup: _activeRide!.pickupLabel,
                                          drop: _activeRide!.dropLabel,
                                        ),
                                        const SizedBox(height: 16),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(14),
                                          decoration: BoxDecoration(
                                            color: ManipurTheme.surfaceSoft,
                                            borderRadius: BorderRadius.circular(14),
                                            border: Border.all(color: const Color(0xFFBFDBFE)),
                                          ),
                                          child: Column(
                                            children: [
                                              Text(s.rideOtp, style: const TextStyle(fontSize: 12, color: ManipurTheme.muted, fontWeight: FontWeight.w600)),
                                              const SizedBox(height: 2),
                                              Text(
                                                _activeRide!.rideOtp,
                                                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 6, color: ManipurTheme.primaryBlue),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text('Fare (${_activeRide!.paymentMode})', style: const TextStyle(color: ManipurTheme.muted, fontSize: 13)),
                                            Text(formatInr(_activeRide!.finalFarePaise), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                                          ],
                                        ),
                                        if (_activeRide!.driver != null) ...[
                                          const Divider(height: 24),
                                          Row(
                                            children: [
                                              const CircleAvatar(
                                                backgroundColor: ManipurTheme.surfaceSoft,
                                                child: Icon(Icons.person_rounded, color: ManipurTheme.primaryBlue),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text('${_activeRide!.driver!['full_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                                    Text('${_activeRide!.driver!['plate_number']}', style: const TextStyle(color: ManipurTheme.muted, fontSize: 12)),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                        const SizedBox(height: 16),
                                        Row(
                                          children: [
                                            Expanded(child: OutlinedButton.icon(onPressed: _shareActiveTrip, icon: const Icon(Icons.share_rounded, size: 18), label: const Text('Share'))),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: OutlinedButton.icon(
                                                style: OutlinedButton.styleFrom(foregroundColor: ManipurTheme.danger, side: const BorderSide(color: Color(0xFFFECACA))),
                                                onPressed: _cancel,
                                                icon: const Icon(Icons.close_rounded, size: 18),
                                                label: Text(s.cancelRide),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          Text(
                            '${_helpline.isNotEmpty ? "${s.callSupport}: $_helpline  •  " : ""}Emergency: ${AppConfig.emergencyNumber}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12, color: ManipurTheme.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServicePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;

  const _ServicePill({required this.icon, required this.label, required this.active});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
        decoration: BoxDecoration(
          gradient: active ? ManipurTheme.buttonGradient : null,
          color: active ? null : Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: active
              ? [const BoxShadow(color: Color(0x281D4ED8), blurRadius: 12, offset: Offset(0, 4))]
              : [],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: active ? Colors.white : ManipurTheme.primaryBlue, size: 22),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: active ? Colors.white : ManipurTheme.ink)),
          ],
        ),
      ),
    );
  }
}

class _NearbyVehiclesBar extends StatelessWidget {
  final List<NearbyVehicleModel> vehicles;

  const _NearbyVehiclesBar({required this.vehicles});

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    final minEta = <String, int>{};
    for (final v in vehicles) {
      counts[v.vehicleCategory] = (counts[v.vehicleCategory] ?? 0) + 1;
      final prev = minEta[v.vehicleCategory];
      if (prev == null || v.etaMin < prev) {
        minEta[v.vehicleCategory] = v.etaMin;
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ManipurTheme.border),
        boxShadow: ManipurTheme.softShadow(color: const Color(0x0A1D4ED8)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: vehicles.isNotEmpty ? const Color(0xFF16A34A) : ManipurTheme.muted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          if (vehicles.isEmpty)
            const Expanded(
              child: Text(
                'No available vehicles in your area right now',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ManipurTheme.muted),
              ),
            )
          else ...[
            Text(
              '${vehicles.length} available nearby',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ManipurTheme.ink),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: counts.entries.map((entry) {
                    final cat = entry.key;
                    final count = entry.value;
                    final eta = minEta[cat] ?? 1;
                    final color = nearbyVehicleColor(cat);
                    final label = NearbyVehicleModel(
                      id: '',
                      vehicleCategory: cat,
                      lat: 0,
                      lng: 0,
                      distanceM: 0,
                      etaMin: eta,
                    ).shortLabel;
                    return Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: color.withValues(alpha: 0.28)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(nearbyVehicleIcon(cat), size: 14, color: color),
                          const SizedBox(width: 4),
                          Text(
                            '$count $label • ~${eta}m',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DestinationSearchSheet extends StatefulWidget {
  final ManipurApiClient api;
  final List<LandmarkModel> landmarks;
  final bool isMeitei;
  final bool googlePlacesEnabled;
  final bool osmSearchEnabled;
  final int? placesDbCount;
  final VoidCallback onPickOnMap;

  const _DestinationSearchSheet({
    required this.api,
    required this.landmarks,
    required this.isMeitei,
    this.googlePlacesEnabled = false,
    this.osmSearchEnabled = false,
    this.placesDbCount,
    required this.onPickOnMap,
  });

  @override
  State<_DestinationSearchSheet> createState() => _DestinationSearchSheetState();
}

class _DestinationSearchSheetState extends State<_DestinationSearchSheet> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  late List<LandmarkModel> _results;
  bool _searching = false;
  String? _searchError;

  static const _qualifiers = {
    'village', 'bazar', 'bazaar', 'market', 'leikai', 'colony', 'town',
    'road', 'rd', 'street', 'st', 'lane', 'manipur', 'india', 'near', 'main',
  };

  @override
  void initState() {
    super.initState();
    _results = widget.landmarks;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<LandmarkModel> _filterLocal(String query) {
    final norm = query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ').trim();
    if (norm.isEmpty) return widget.landmarks;
    final rawToks = norm.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final coreToks = rawToks.where((t) => !_qualifiers.contains(t)).toList();
    final toks = coreToks.isNotEmpty ? coreToks : rawToks;

    final scored = <(int, LandmarkModel)>[];
    for (final l in widget.landmarks) {
      final pLow = l.primaryName.toLowerCase();
      final locLow = l.locality.toLowerCase();
      final mniLow = l.nameMni.toLowerCase();
      final altsLow = (l.altSpellings ?? const []).join(' ').toLowerCase();
      final hay = '$pLow $altsLow $locLow $mniLow';

      var score = 0;
      if (pLow == norm) {
        score = 100;
      } else if (pLow.startsWith(norm)) {
        score = 80;
      } else if (pLow.contains(norm) || altsLow.contains(norm) || mniLow.contains(norm)) {
        score = 60;
      } else if (toks.every((t) => hay.contains(t))) {
        score = 45;
      }
      if (score > 0) {
        scored.add((score, l));
      }
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return scored.map((e) => e.$2).toList();
  }

  Future<void> _runRemoteSearch(String q) async {
    try {
      final remote = await widget.api.searchLandmarks(q);
      if (!mounted || _searchCtrl.text.trim() != q) return;
      setState(() {
        _results = remote;
        _searching = false;
        _searchError = null;
      });
    } catch (e) {
      if (!mounted || _searchCtrl.text.trim() != q) return;
      setState(() {
        _searching = false;
        _searchError = 'Search failed: $e';
      });
    }
  }

  void _onQueryChanged(String raw) {
    final q = raw.trim();
    if (q.isEmpty) {
      _debounce?.cancel();
      setState(() {
        _results = widget.landmarks;
        _searching = false;
        _searchError = null;
      });
      return;
    }
    setState(() {
      _results = _filterLocal(q);
      _searching = true;
      _searchError = null;
    });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () => _runRemoteSearch(q));
  }

  void _onSubmit(String raw) {
    final q = raw.trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    setState(() {
      _searching = true;
      _searchError = null;
    });
    unawaited(_runRemoteSearch(q));
  }

  IconData _categoryIcon(String? category) {
    switch (category) {
      case 'HOSPITAL':
        return Icons.local_hospital_rounded;
      case 'MARKET':
        return Icons.storefront_rounded;
      case 'AIRPORT':
        return Icons.flight_rounded;
      case 'SCHOOL':
        return Icons.school_rounded;
      case 'GOVT':
        return Icons.account_balance_rounded;
      case 'HOTEL':
        return Icons.hotel_rounded;
      case 'TRANSIT':
        return Icons.directions_bus_rounded;
      case 'JUNCTION':
        return Icons.alt_route_rounded;
      case 'ROAD':
        return Icons.add_road_rounded;
      case 'CITY':
      case 'TOWN':
        return Icons.location_city_rounded;
      case 'LOCALITY':
        return Icons.home_work_rounded;
      case 'VILLAGE':
        return Icons.holiday_village_rounded;
      case 'TEMPLE':
        return Icons.temple_hindu_rounded;
      case 'BANK':
        return Icons.account_balance_wallet_rounded;
      case 'FUEL':
        return Icons.local_gas_station_rounded;
      case 'FOOD':
        return Icons.restaurant_rounded;
      case 'SHOP':
        return Icons.shopping_bag_rounded;
      case 'GOOGLE_PLACE':
        return Icons.place_rounded;
      case 'OSM_PLACE':
        return Icons.map_rounded;
      default:
        return Icons.location_on_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 16),
      child: SizedBox(
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: ManipurTheme.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Search drop location',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (widget.googlePlacesEnabled || widget.osmSearchEnabled || (widget.placesDbCount ?? 0) > 0)
                        ? ManipurTheme.okBg
                        : ManipurTheme.surfaceSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    widget.googlePlacesEnabled
                        ? 'Google + ${(widget.placesDbCount ?? 0) > 0 ? '${widget.placesDbCount} places' : '${widget.landmarks.length} places'}'
                        : (widget.placesDbCount ?? 0) > 0
                            ? '${widget.placesDbCount! + widget.landmarks.length} places'
                            : widget.osmSearchEnabled
                                ? 'Free live + ${widget.landmarks.length}'
                                : '${widget.landmarks.length} places',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: (widget.googlePlacesEnabled || widget.osmSearchEnabled || (widget.placesDbCount ?? 0) > 0)
                          ? ManipurTheme.okGreen
                          : ManipurTheme.primaryBlue,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtrl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: _onQueryChanged,
              onSubmitted: _onSubmit,
              decoration: InputDecoration(
                hintText: 'Search landmark, village, or locality…',
                prefixIcon: const Icon(Icons.search_rounded, color: ManipurTheme.primaryBlue),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          _onQueryChanged('');
                        },
                      )
                    : null,
                fillColor: ManipurTheme.surfaceSoft,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: ManipurTheme.primaryBlue, width: 1.4),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: ManipurTheme.primaryBlue, width: 1.8),
                ),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: widget.onPickOnMap,
              icon: const Icon(Icons.map_rounded, size: 18),
              label: const Text('Set destination on full map'),
            ),
            const SizedBox(height: 8),
            if (_searching)
              const LinearProgressIndicator(minHeight: 2),
            if (_searchError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _searchError!,
                  style: const TextStyle(color: ManipurTheme.danger, fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            Expanded(
              child: _results.isEmpty
                  ? Center(
                      child: _searching
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                                SizedBox(width: 10),
                                Text(
                                  'Searching locations…',
                                  style: TextStyle(color: ManipurTheme.muted, fontSize: 13.5),
                                ),
                              ],
                            )
                          : const Text(
                              'No matching locations found.\nTry a shorter name or adjust on the full map.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: ManipurTheme.muted, fontSize: 13.5),
                            ),
                    )
                  : ListView.separated(
                      itemCount: _results.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final lm = _results[idx];
                        final isGoogle = lm.source == 'google' || lm.id.startsWith('gplace:');
                        final isOsm = lm.source == 'osm' || lm.id.startsWith('osm:');
                        final isExternal = isGoogle || isOsm;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: isGoogle
                                  ? const Color(0xFFFEF3C7)
                                  : isOsm
                                      ? ManipurTheme.okBg
                                      : ManipurTheme.surfaceSoft,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _categoryIcon(lm.category),
                              color: isGoogle
                                  ? const Color(0xFFB45309)
                                  : isOsm
                                      ? ManipurTheme.okGreen
                                      : ManipurTheme.primaryBlue,
                              size: 20,
                            ),
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  isExternal ? lm.primaryName : lm.displayName(widget.isMeitei),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: ManipurTheme.ink),
                                ),
                              ),
                              if (isGoogle)
                                Container(
                                  margin: const EdgeInsets.only(left: 6),
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'Google',
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
                                  ),
                                )
                              else if (isOsm)
                                Container(
                                  margin: const EdgeInsets.only(left: 6),
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: ManipurTheme.okBg,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'OSM',
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: ManipurTheme.okGreen),
                                  ),
                                ),
                            ],
                          ),
                          subtitle: lm.locality.isNotEmpty
                              ? Text(lm.locality, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: ManipurTheme.muted))
                              : null,
                          onTap: () => Navigator.of(context).pop(lm),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
