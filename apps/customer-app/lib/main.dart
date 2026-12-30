import 'dart:async';
import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';
import 'device_location_service.dart';
import 'drop_pin_screen.dart';
import 'screens/bookings_activity_tabs.dart';
import 'screens/destination_search_sheet.dart';
import 'screens/food_delivery_screen.dart';
import 'screens/home_tab.dart';
import 'screens/parcel_delivery_screen.dart';
import 'screens/profile_tab.dart';
import 'screens/ride_booking_screen.dart';
import 'screens/services_tab.dart';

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
          backgroundColor: ManipurTheme.surface,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ManipurTheme.brandLogo(size: 84, padding: 5),
                const SizedBox(height: 16),
                Text(
                  s.appTitle,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: ManipurTheme.ink,
                  ),
                ),
                const SizedBox(height: 14),
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ],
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
      backgroundColor: ManipurTheme.surface,
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Clean refined brand hero
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                gradient: ManipurTheme.headerGradient,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
              ),
              child: SafeArea(
                bottom: false,
                child: ManipurTheme.pageFrame(
                  maxWidth: 460,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 14, 24, 48),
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
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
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
                        ManipurTheme.brandLogo(size: 76, padding: 4),
                        const SizedBox(height: 14),
                        Text(
                          s.appTitle,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Rides, transit & daily services across Manipur',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Sign-in card
            Transform.translate(
              offset: const Offset(0, -26),
              child: ManipurTheme.pageFrame(
                maxWidth: 440,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: ManipurTheme.border),
                      boxShadow: ManipurTheme.softShadow(),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Welcome back',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Sign in to continue to your account',
                          style: TextStyle(fontSize: 13, color: ManipurTheme.muted),
                        ),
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
                              icon: Icon(
                                _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                color: ManipurTheme.muted,
                              ),
                              onPressed: () => setState(() => _obscure = !_obscure),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                            value: _adultAccepted,
                            onChanged: (v) => setState(() => _adultAccepted = v ?? false),
                            activeColor: ManipurTheme.primaryBlue,
                            title: Text(
                              s.adultConfirm,
                              style: const TextStyle(fontSize: 12.5, color: ManipurTheme.muted),
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          AppErrorState(message: _error!),
                        ],
                        const SizedBox(height: 16),
                        ManipurTheme.gradientButton(
                          label: 'Sign In',
                          icon: Icons.arrow_forward_rounded,
                          loading: _loading,
                          onPressed: _submit,
                        ),
                        const SizedBox(height: 14),
                        Center(
                          child: TextButton.icon(
                            onPressed: () async {
                              final changed = await showServerUrlDialog(context, widget.api);
                              if (changed && mounted) setState(() {});
                            },
                            icon: const Icon(Icons.dns_outlined, size: 15, color: ManipurTheme.primaryBlue),
                            label: Text(
                              'Server: ${widget.api.baseUrl} (tap to change)',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 11.5, color: ManipurTheme.primaryBlue, fontWeight: FontWeight.w600),
                            ),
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
  // Navigation state
  int _tabIndex = 0;

  // Live state notifier pushed to RideBookingScreen so updates stay instant without duplicate timers
  final _rideStateNotifier = ValueNotifier<int>(0);

  // Backend & feature flags
  bool _offline = false;
  bool _zonePaused = false;
  String _pauseMsg = '';
  bool _foodEnabled = false;
  bool _parcelEnabled = false;
  bool _googlePlacesEnabled = false;
  bool _osmSearchEnabled = false;
  int? _placesDbCount;
  String _helpline = '';

  // Profile, history & activity
  UserProfileModel? _profile;
  List<LandmarkModel> _landmarks = [];
  List<LandmarkModel> _recentDestinations = [];
  List<RideModel> _rideHistory = [];
  List<FoodOutletModel> _foodOutlets = [];
  List<SupportTicketModel> _tickets = [];
  List<DataRequestModel> _dataRequests = [];
  bool _loadingSecondary = false;
  String? _secondaryError;

  // Ride booking state
  LandmarkModel? _pickup;
  LandmarkModel? _drop;
  PinnedLocation? _pickupPin;
  PinnedLocation? _dropPin;
  bool _pickupIsCurrentLocation = false;
  bool _locatingPickup = false;
  int _mapFocusVersion = 0;
  double? _mapFocusLat;
  double? _mapFocusLng;
  String _mapPinMode = 'pickup';
  bool? _pinEditUnlocked;
  List<FareQuoteModel> _quotes = [];
  bool _quotesEmpty = false;
  bool _quotesLoading = false;
  bool _bookingLoading = false;
  List<NearbyVehicleModel> _nearbyVehicles = [];
  RideModel? _activeRide;
  String? _lastCompletedRideId;
  String? _lastBootstrapSig;
  String? _error;
  String? _infoMsg;
  Timer? _syncTimer;
  bool _syncing = false;
  bool _userCancelled = false;

  bool get _hasDrop => _dropPin != null || _drop != null;
  bool get _isCenterPinActive =>
      _activeRide == null && (!_hasDrop || _pinEditUnlocked == true);

  @override
  void initState() {
    super.initState();
    _loadCachedFirst();
    _loadAll(includeLandmarks: true);
    _loadSecondaryData();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_useCurrentLocation(silent: true));
      }
    });
    _syncTimer = Timer.periodic(const Duration(seconds: 2), (_) => _loadAll());
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _rideStateNotifier.dispose();
    super.dispose();
  }

  void _setRideState(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
    _rideStateNotifier.value++;
  }

  Future<void> _loadCachedFirst() async {
    final boot = await widget.api.loadCachedBootstrap();
    final lms = await widget.api.loadCachedLandmarks();
    final recent = await widget.api.loadRecentDestinations();
    if (!mounted) return;
    _setRideState(() {
      if (boot != null) {
        _helpline = (boot['helplinePhone'] ?? _helpline) as String;
      }
      if (_landmarks.isEmpty && lms.isNotEmpty) {
        _landmarks = lms;
      }
      if (recent.isNotEmpty) {
        _recentDestinations = recent;
      }
    });
  }

  Future<void> _loadSecondaryData() async {
    if (_loadingSecondary) return;
    setState(() {
      _loadingSecondary = true;
      _secondaryError = null;
    });
    try {
      final results = await Future.wait([
        widget.api.getMe(),
        widget.api.getRideHistory(),
        widget.api.getSupportTickets(),
        widget.api.getDataRequests(),
      ]);
      List<FoodOutletModel> foodOuts = _foodOutlets;
      if (_foodEnabled) {
        try {
          foodOuts = await widget.api.getFoodOutletModels();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _profile = results[0] as UserProfileModel?;
        _rideHistory = results[1] as List<RideModel>;
        _tickets = results[2] as List<SupportTicketModel>;
        _dataRequests = results[3] as List<DataRequestModel>;
        _foodOutlets = foodOuts;
        _loadingSecondary = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _secondaryError = '$e';
        _loadingSecondary = false;
      });
    }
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

  bool _rideChanged(RideModel? a, RideModel? b) {
    if (a == null && b == null) return false;
    if (a == null || b == null) return true;
    final ad = a.driver;
    final bd = b.driver;
    return a.id != b.id ||
        a.status != b.status ||
        a.finalFarePaise != b.finalFarePaise ||
        ad?['id'] != bd?['id'] ||
        ad?['lat'] != bd?['lat'] ||
        ad?['lng'] != bd?['lng'];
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
      bool refreshHistory = false;
      _setRideState(() {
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
          if (_pickup != null) {
            final matches = lms.where((l) => l.id == _pickup!.id);
            _pickup = matches.isNotEmpty ? matches.first : null;
          }
          if (_drop != null) {
            final matches = lms.where((l) => l.id == _drop!.id);
            _drop = matches.isNotEmpty ? matches.first : null;
          }
        }
        _activeRide = active;

        if (prevRide != null && active == null && !_userCancelled) {
          _lastCompletedRideId = prevRide.id;
          refreshHistory = true;
          if (prevStatus == 'TRIP_STARTED' || prevStatus == 'ARRIVED' || prevStatus == 'ASSIGNED') {
            _infoMsg = 'Trip completed! Thank you for riding.';
            rateRideId = prevRide.id;
          } else if (prevStatus == 'OFFERING') {
            _infoMsg = 'No matching driver accepted this request. Please try again.';
          }
        }
        _userCancelled = false;
      });
      if (refreshHistory) unawaited(_loadSecondaryData());
      if (rateRideId != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showRatingDialog(rateRideId!);
        });
      }
    } catch (e) {
      if (!mounted) return;
      _setRideState(() {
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
                icon: Icon(
                  i < stars ? Icons.star_rounded : Icons.star_border_rounded,
                  color: Colors.amber,
                  size: 34,
                ),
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
                  if (mounted) {
                    _setRideState(() => _infoMsg = 'Thanks for rating $stars★!');
                  }
                } catch (e) {
                  if (mounted) _setRideState(() => _error = '$e');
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
      _setRideState(() => _infoMsg = 'Share link: ${widget.api.baseUrl}${res['sharePath']}');
    } catch (e) {
      _setRideState(() => _error = '$e');
    }
  }

  Future<void> _openSupportDialog({String? bookingId}) async {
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
            if (_helpline.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ManipurTheme.surfaceSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Helpline: $_helpline • Emergency: ${AppConfig.emergencyNumber}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ManipurTheme.primaryBlue),
                ),
              ),
              const SizedBox(height: 10),
            ],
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
                  bookingId: bookingId ?? _activeRide?.id ?? _lastCompletedRideId,
                  subject: subj,
                  message: msg,
                );
                if (mounted) {
                  _setRideState(() => _infoMsg = 'Support ticket opened (${res['ticketId']}).');
                  unawaited(_loadSecondaryData());
                }
              } catch (e) {
                if (mounted) _setRideState(() => _error = '$e');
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
      final vehicles = await widget.api.getNearbyVehicles(lat: targetLat, lng: targetLng);
      if (mounted && _activeRide == null) {
        _setRideState(() => _nearbyVehicles = vehicles);
      }
    } catch (_) {}
  }

  Future<void> _useCurrentLocation({bool silent = false}) async {
    if (_locatingPickup || _activeRide != null) return;
    _setRideState(() {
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
      _setRideState(() {
        _pickupPin = pin;
        _pickupIsCurrentLocation = true;
        _mapPinMode = 'drop';
        if (_hasDrop) {
          _pinEditUnlocked = false;
        }
        _quotes = [];
        _quotesEmpty = false;
        _mapFocusLat = fix.lat;
        _mapFocusLng = fix.lng;
        _mapFocusVersion++;
        if (!silent) _infoMsg = 'Pickup set to current location: $label';
      });
      unawaited(_refreshNearbyVehicles(lat: fix.lat, lng: fix.lng));
    } on DeviceLocationException catch (e) {
      if (!mounted) return;
      if (!silent) _setRideState(() => _error = e.message);
    } finally {
      if (mounted) _setRideState(() => _locatingPickup = false);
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
    _setRideState(() {
      if (isPickup) {
        _pickupPin = pin;
        _pickupIsCurrentLocation = false;
        _infoMsg = 'Pickup set: $label';
      } else {
        _dropPin = pin;
        _infoMsg = 'Drop set: $label';
      }
      _quotes = [];
      _quotesEmpty = false;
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
    _setRideState(() {
      _mapPinMode = mode;
      _pinEditUnlocked = true;
      if (targetLat != null && targetLng != null) {
        _mapFocusLat = targetLat;
        _mapFocusLng = targetLng;
        _mapFocusVersion++;
      }
    });
  }

  void _applySelectedDestination(LandmarkModel selected) {
    final isExternalPlace = selected.source == 'google' ||
        selected.source == 'osm' ||
        selected.id.startsWith('gplace:') ||
        selected.id.startsWith('osm:');
    _setRideState(() {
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
      _quotesEmpty = false;
      _error = null;
      _mapFocusLat = selected.lat;
      _mapFocusLng = selected.lng;
      _mapFocusVersion++;
      _infoMsg =
          'Drop set: ${isExternalPlace ? selected.primaryName : selected.displayName(widget.strings.isMeitei)}';
      _recentDestinations = [
        selected,
        ..._recentDestinations.where((e) => e.id != selected.id),
      ].take(6).toList();
    });
    unawaited(widget.api.saveRecentDestination(selected));
  }

  Future<void> _openDropSearchSheet({
    String? initialQuery,
    bool openRideAfterSelect = false,
  }) async {
    final selected = await showModalBottomSheet<LandmarkModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => DestinationSearchSheet(
        api: widget.api,
        landmarks: _landmarks,
        recentDestinations: _recentDestinations,
        isMeitei: widget.strings.isMeitei,
        googlePlacesEnabled: _googlePlacesEnabled,
        osmSearchEnabled: _osmSearchEnabled,
        placesDbCount: _placesDbCount,
        initialQuery: initialQuery,
        onPickOnMap: () {
          Navigator.of(context).pop();
          _openPinPicker(isPickup: false, openRideAfterPick: openRideAfterSelect);
        },
      ),
    );
    if (selected == null || !mounted) return;
    _applySelectedDestination(selected);
    if (openRideAfterSelect) {
      _openRideBooking();
    }
  }

  Future<void> _openPinPicker({
    required bool isPickup,
    bool openRideAfterPick = false,
  }) async {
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
    _setRideState(() {
      if (picked.isPickup) {
        _pickupPin = picked;
        _pickupIsCurrentLocation = false;
        _mapPinMode = 'drop';
        if (_hasDrop) _pinEditUnlocked = false;
      } else {
        _dropPin = picked;
        _mapPinMode = 'drop';
        _pinEditUnlocked = false;
      }
      _quotes = [];
      _quotesEmpty = false;
      _error = null;
      _mapFocusLat = picked.lat;
      _mapFocusLng = picked.lng;
      _mapFocusVersion++;
      _infoMsg = picked.isPickup ? 'Pickup pin set: ${picked.label}' : 'Drop pin set: ${picked.label}';
    });
    if (picked.isPickup) {
      unawaited(_refreshNearbyVehicles(lat: picked.lat, lng: picked.lng));
    }
    if (openRideAfterPick) {
      _openRideBooking();
    }
  }

  Future<void> _fetchQuotes() async {
    if (_pickupPin == null && _pickup == null) {
      _setRideState(() => _error = 'Please set your pickup location first (GPS or map pin).');
      return;
    }
    if (_dropPin == null && _drop == null) {
      _setRideState(() => _error = 'Please choose your destination first.');
      return;
    }
    _setRideState(() {
      _error = null;
      _quotesLoading = true;
    });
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
      _setRideState(() {
        _quotes = q;
        _quotesEmpty = q.isEmpty;
        _quotesLoading = false;
      });
    } catch (e) {
      _setRideState(() {
        _error = '$e';
        _quotesLoading = false;
      });
    }
  }

  Future<void> _book(FareQuoteModel q) async {
    _setRideState(() {
      _error = null;
      _infoMsg = null;
      _bookingLoading = true;
    });
    try {
      final ride = await widget.api.bookRide(quoteId: q.quoteId);
      _setRideState(() {
        _activeRide = ride;
        _quotes = [];
        _quotesEmpty = false;
        _bookingLoading = false;
        _infoMsg = ride.status == 'NO_PROVIDER_AVAILABLE'
            ? 'No matching driver is online right now.'
            : 'Ride requested — waiting for driver to accept.';
      });
      unawaited(_loadSecondaryData());
    } catch (e) {
      _setRideState(() {
        _error = '$e';
        _bookingLoading = false;
      });
    }
  }

  Future<void> _cancel() async {
    if (_activeRide == null) return;
    try {
      _userCancelled = true;
      await widget.api.cancelRide(_activeRide!.id);
      _setRideState(() {
        _activeRide = null;
        _infoMsg = 'Ride cancelled.';
      });
      unawaited(_loadSecondaryData());
    } catch (e) {
      _userCancelled = false;
      _setRideState(() => _error = '$e');
    }
  }

  void _openRideBooking() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RideBookingScreen(
          stateListenable: _rideStateNotifier,
          readState: () => RideBookingViewData(
            offline: _offline,
            zonePaused: _zonePaused,
            pauseMsg: _pauseMsg,
            locatingPickup: _locatingPickup,
            pickupIsCurrentLocation: _pickupIsCurrentLocation,
            landmarks: _landmarks,
            pickup: _pickup,
            drop: _drop,
            pickupPin: _pickupPin,
            dropPin: _dropPin,
            mapPinMode: _mapPinMode,
            isCenterPinActive: _isCenterPinActive,
            mapFocusVersion: _mapFocusVersion,
            mapFocusLat: _mapFocusLat,
            mapFocusLng: _mapFocusLng,
            quotes: _quotes,
            quotesEmpty: _quotesEmpty,
            quotesLoading: _quotesLoading,
            bookingLoading: _bookingLoading,
            nearbyVehicles: _nearbyVehicles,
            activeRide: _activeRide,
            error: _error,
            infoMsg: _infoMsg,
          ),
          api: widget.api,
          strings: widget.strings,
          onUseCurrentLocation: () => unawaited(_useCurrentLocation()),
          onOpenDropSearch: () => unawaited(_openDropSearchSheet()),
          onOpenPinPicker: (isPickup) => unawaited(_openPinPicker(isPickup: isPickup)),
          onPinModeChanged: _switchHomePinMode,
          onCenterLocationChanged: (lat, lng) => unawaited(_handleHomeCenterChanged(lat, lng)),
          onClearPickupPin: () {
            _setRideState(() {
              _pickupPin = null;
              _pickupIsCurrentLocation = false;
              _mapPinMode = 'pickup';
              _pinEditUnlocked = true;
              _quotes = [];
              _quotesEmpty = false;
            });
            unawaited(_refreshNearbyVehicles(lat: _pickup?.lat, lng: _pickup?.lng));
          },
          onClearDrop: () {
            _setRideState(() {
              _dropPin = null;
              _drop = null;
              _pinEditUnlocked = false;
              _mapPinMode = 'drop';
              _quotes = [];
              _quotesEmpty = false;
            });
          },
          onFetchQuotes: () => unawaited(_fetchQuotes()),
          onBook: (q) => unawaited(_book(q)),
          onCancelRide: () => unawaited(_cancel()),
          onShareTrip: () => unawaited(_shareActiveTrip()),
          onOpenSupport: () => unawaited(_openSupportDialog()),
          onVehicleInfo: (msg) => _setRideState(() => _infoMsg = msg),
        ),
      ),
    );
  }

  void _openFood() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FoodDeliveryScreen(
          api: widget.api,
          strings: widget.strings,
          foodEnabled: _foodEnabled,
          deliveryLat: _pickupPin?.lat ?? _pickup?.lat ?? 24.8074,
          deliveryLng: _pickupPin?.lng ?? _pickup?.lng ?? 93.9410,
          deliveryLabel: _currentLocationLabel(),
        ),
      ),
    );
  }

  void _openParcel() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ParcelDeliveryScreen(
          api: widget.api,
          strings: widget.strings,
          parcelEnabled: _parcelEnabled,
          landmarks: _landmarks,
          recentDestinations: _recentDestinations,
          googlePlacesEnabled: _googlePlacesEnabled,
          osmSearchEnabled: _osmSearchEnabled,
          placesDbCount: _placesDbCount,
          initialPickupLat: _pickupPin?.lat ?? _pickup?.lat ?? 24.8074,
          initialPickupLng: _pickupPin?.lng ?? _pickup?.lng ?? 93.9410,
          initialPickupLabel: _currentLocationLabel(),
          initialSenderName: _profile?.fullName ?? '',
          initialSenderPhone: _profile?.phoneE164 ?? '',
        ),
      ),
    );
  }

  void _rebookRide(RideModel r) {
    _setRideState(() {
      if (r.pickupLat != null && r.pickupLng != null) {
        _pickupPin = PinnedLocation(
          lat: r.pickupLat!,
          lng: r.pickupLng!,
          label: r.pickupLabel,
          isPickup: true,
        );
        _pickup = null;
        _pickupIsCurrentLocation = false;
      }
      if (r.dropLat != null && r.dropLng != null) {
        _dropPin = PinnedLocation(
          lat: r.dropLat!,
          lng: r.dropLng!,
          label: r.dropLabel,
          isPickup: false,
        );
        _drop = null;
        _pinEditUnlocked = false;
        _mapPinMode = 'drop';
        _mapFocusLat = r.dropLat;
        _mapFocusLng = r.dropLng;
        _mapFocusVersion++;
      }
      _quotes = [];
      _quotesEmpty = false;
      _error = null;
    });
    _openRideBooking();
  }

  String _currentLocationLabel() {
    if (_pickupPin != null) return _pickupPin!.label;
    if (_pickup != null) return _pickup!.displayName(widget.strings.isMeitei);
    return 'Imphal, Manipur';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final isWide = MediaQuery.of(context).size.width >= 760;

    final tabs = [
      HomeTab(
        strings: s,
        profile: _profile,
        currentLocationLabel: _currentLocationLabel(),
        locatingPickup: _locatingPickup,
        offline: _offline,
        foodEnabled: _foodEnabled,
        parcelEnabled: _parcelEnabled,
        helpline: _helpline,
        activeRide: _activeRide,
        nearbyVehicles: _nearbyVehicles,
        foodOutlets: _foodOutlets,
        landmarks: _landmarks,
        recentDestinations: _recentDestinations,
        rideHistory: _rideHistory,
        onToggleLocale: widget.onToggleLocale,
        onOpenProfile: () => setState(() => _tabIndex = 4),
        onSelectLocation: () => unawaited(_openPinPicker(isPickup: true)),
        onOpenSearch: () => unawaited(_openDropSearchSheet(openRideAfterSelect: true)),
        onOpenRideBooking: _openRideBooking,
        onOpenFood: _openFood,
        onOpenParcel: _openParcel,
        onOpenAllServices: () => setState(() => _tabIndex = 1),
        onOpenBookings: () {
          setState(() => _tabIndex = 2);
          unawaited(_loadSecondaryData());
        },
        onOpenSupport: () => unawaited(_openSupportDialog()),
        onQuickDestination: (lm) {
          _applySelectedDestination(lm);
          _openRideBooking();
        },
        onRebookRide: _rebookRide,
      ),
      ServicesTab(
        strings: s,
        foodEnabled: _foodEnabled,
        parcelEnabled: _parcelEnabled,
        nearbyVehicleCount: _nearbyVehicles.length,
        onOpenRideBooking: _openRideBooking,
        onOpenFood: _openFood,
        onOpenParcel: _openParcel,
        onOpenSupport: () => unawaited(_openSupportDialog()),
      ),
      BookingsTab(
        strings: s,
        activeRide: _activeRide,
        rides: _rideHistory,
        loading: _loadingSecondary,
        error: _secondaryError,
        onRefresh: _loadSecondaryData,
        onOpenActiveRide: _openRideBooking,
        onBookNewRide: _openRideBooking,
        onRebook: _rebookRide,
        onRate: (id) => unawaited(_showRatingDialog(id)),
        onHelp: (bookingId) => unawaited(_openSupportDialog(bookingId: bookingId)),
      ),
      ActivityTab(
        rides: _rideHistory,
        tickets: _tickets,
        dataRequests: _dataRequests,
        loading: _loadingSecondary,
        error: _secondaryError,
        onRefresh: _loadSecondaryData,
        onOpenSupport: () => unawaited(_openSupportDialog()),
      ),
      ProfileTab(
        api: widget.api,
        strings: s,
        profile: _profile,
        helpline: _helpline,
        offline: _offline,
        onToggleLocale: widget.onToggleLocale,
        onOpenSupport: () => unawaited(_openSupportDialog()),
        onProfileUpdated: () => unawaited(_loadSecondaryData()),
        onLogout: widget.onLogout,
      ),
    ];

    final navItems = [
      NavigationDestination(
        icon: const Icon(Icons.home_outlined),
        selectedIcon: const Icon(Icons.home_rounded),
        label: s.navHome,
      ),
      NavigationDestination(
        icon: const Icon(Icons.grid_view_outlined),
        selectedIcon: const Icon(Icons.grid_view_rounded),
        label: s.navServices,
      ),
      NavigationDestination(
        icon: const Icon(Icons.receipt_long_outlined),
        selectedIcon: const Icon(Icons.receipt_long_rounded),
        label: s.navBookings,
      ),
      NavigationDestination(
        icon: const Icon(Icons.notifications_none_rounded),
        selectedIcon: const Icon(Icons.notifications_rounded),
        label: s.navActivity,
      ),
      NavigationDestination(
        icon: const Icon(Icons.person_outline_rounded),
        selectedIcon: const Icon(Icons.person_rounded),
        label: s.navProfile,
      ),
    ];

    void onSelectTab(int idx) {
      setState(() => _tabIndex = idx);
      if (idx == 2 || idx == 3 || idx == 4) {
        unawaited(_loadSecondaryData());
      }
    }

    final bodyContent = Column(
      children: [
        ConnectionBanner(
          isOffline: _offline,
          isZonePaused: _zonePaused,
          message: _zonePaused ? '${s.zonePausedTitle}: $_pauseMsg' : s.offlineBanner,
        ),
        Expanded(
          child: IndexedStack(
            index: _tabIndex,
            children: tabs,
          ),
        ),
      ],
    );

    if (isWide) {
      return Scaffold(
        backgroundColor: ManipurTheme.surface,
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: _tabIndex,
                onDestinationSelected: onSelectTab,
                backgroundColor: Colors.white,
                indicatorColor: ManipurTheme.rideBg,
                labelType: NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 16),
                  child: ManipurTheme.brandLogo(size: 40, padding: 3, shadow: false),
                ),
                destinations: [
                  NavigationRailDestination(
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: const Icon(Icons.home_rounded, color: ManipurTheme.primaryBlue),
                    label: Text(s.navHome),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.grid_view_outlined),
                    selectedIcon: const Icon(Icons.grid_view_rounded, color: ManipurTheme.primaryBlue),
                    label: Text(s.navServices),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.receipt_long_outlined),
                    selectedIcon: const Icon(Icons.receipt_long_rounded, color: ManipurTheme.primaryBlue),
                    label: Text(s.navBookings),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.notifications_none_rounded),
                    selectedIcon: const Icon(Icons.notifications_rounded, color: ManipurTheme.primaryBlue),
                    label: Text(s.navActivity),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.person_outline_rounded),
                    selectedIcon: const Icon(Icons.person_rounded, color: ManipurTheme.primaryBlue),
                    label: Text(s.navProfile),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: bodyContent),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: ManipurTheme.surface,
      body: SafeArea(
        bottom: false,
        child: bodyContent,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: ManipurTheme.border)),
        ),
        child: NavigationBar(
          selectedIndex: _tabIndex,
          onDestinationSelected: onSelectTab,
          destinations: navItems,
        ),
      ),
    );
  }
}
