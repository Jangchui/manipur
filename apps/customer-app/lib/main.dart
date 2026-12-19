import 'dart:async';
import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';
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
            child: const Center(child: CircularProgressIndicator()),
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
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1.5),
                            ),
                            child: const Icon(Icons.directions_car_rounded, size: 38, color: Colors.white),
                          ),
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
  String _helpline = '';
  List<LandmarkModel> _landmarks = [];
  LandmarkModel? _pickup;
  LandmarkModel? _drop;
  PinnedLocation? _pickupPin;
  PinnedLocation? _dropPin;
  String _mapPinMode = 'pickup'; // 'pickup' | 'drop'
  List<FareQuoteModel> _quotes = [];
  RideModel? _activeRide;
  String? _lastCompletedRideId;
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
        _pickup ??= lms.first;
        _drop ??= lms.length > 1 ? lms[1] : null;
      }
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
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

      await widget.api.cacheBootstrap(boot);
      if (includeLandmarks && lms.isNotEmpty) {
        await widget.api.cacheLandmarks(lms);
      }

      if (!mounted) return;
      String? rateRideId;
      setState(() {
        final prevRide = _activeRide;
        final prevStatus = prevRide?.status;
        _offline = false;
        _error = null;
        _zonePaused = zone['status'] == 'PAUSED';
        _pauseMsg = (zone['pause_message_en'] ?? '') as String;
        _foodEnabled = flags['food_enabled'] == true;
        _parcelEnabled = flags['parcel_enabled'] == true;
        _helpline = (boot['helplinePhone'] ?? '') as String;
        _landmarks = lms;
        if (lms.isEmpty) {
          _pickup = null;
          _drop = null;
        } else {
          _pickup = lms.firstWhere((l) => l.id == _pickup?.id, orElse: () => lms.first);
          _drop = lms.firstWhere(
            (l) => l.id == _drop?.id,
            orElse: () => lms.length > 1 ? lms[1] : lms.first,
          );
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

  Future<void> _handleHomeMapTap(double lat, double lng) async {
    if (_activeRide != null) return;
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
    if (!mounted) return;
    final pin = PinnedLocation(lat: lat, lng: lng, label: label, pickupTip: tip, landmarkId: lmId);
    setState(() {
      if (isPickup) {
        _pickupPin = pin;
        _mapPinMode = 'drop'; // Auto-advance to Drop so user sets both points in 2 taps!
        _infoMsg = 'Pickup set: $label — now tap map for Drop.';
      } else {
        _dropPin = pin;
        _infoMsg = 'Drop set: $label';
      }
      _quotes = [];
    });
  }

  void _handleHomeLandmarkTap(LandmarkModel lm) {
    if (_activeRide != null) return;
    final isPickup = _mapPinMode == 'pickup';
    final pin = PinnedLocation(
      lat: lm.lat,
      lng: lm.lng,
      label: lm.displayName(widget.strings.isMeitei),
      pickupTip: lm.pickupTip,
      landmarkId: lm.id,
    );
    setState(() {
      if (isPickup) {
        _pickup = lm;
        _pickupPin = pin;
        _mapPinMode = 'drop';
        _infoMsg = 'Pickup snapped to ${lm.primaryName} — now tap Drop.';
      } else {
        _drop = lm;
        _dropPin = pin;
        _infoMsg = 'Drop snapped to ${lm.primaryName}.';
      }
      _quotes = [];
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
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (picked.isPickup) {
        _pickupPin = picked;
        _mapPinMode = 'drop';
      } else {
        _dropPin = picked;
      }
      _quotes = [];
      _infoMsg = picked.isPickup ? 'Pickup pin set: ${picked.label}' : 'Drop pin set: ${picked.label}';
    });
  }

  Future<void> _fetchQuotes() async {
    if (_pickupPin == null && _pickup == null) return;
    if (_dropPin == null && _drop == null) return;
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
        title: Text(s.appTitle),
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
                          const SizedBox(height: 16),

                          // Live Dynamic Home Map (tap anywhere or tap a landmark to place Pickup/Drop pin)
                          LiveMapCard(
                            height: 245,
                            pickupLat: _activeRide?.pickupLat ?? _pickupPin?.lat ?? _pickup?.lat,
                            pickupLng: _activeRide?.pickupLng ?? _pickupPin?.lng ?? _pickup?.lng,
                            dropLat: _activeRide?.dropLat ?? _dropPin?.lat ?? _drop?.lat,
                            dropLng: _activeRide?.dropLng ?? _dropPin?.lng ?? _drop?.lng,
                            driverLat: (_activeRide?.driver?['lat'] as num?)?.toDouble(),
                            driverLng: (_activeRide?.driver?['lng'] as num?)?.toDouble(),
                            landmarks: _landmarks,
                            badgeText: _activeRide != null ? 'Live Ride Map' : null,
                            showModeSwitcher: _activeRide == null,
                            activePinMode: _activeRide == null ? _mapPinMode : null,
                            onPinModeChanged: _activeRide == null
                                ? (mode) => setState(() => _mapPinMode = mode)
                                : null,
                            onMapTap: _activeRide == null ? _handleHomeMapTap : null,
                            onLandmarkTap: _activeRide == null ? _handleHomeLandmarkTap : null,
                            actionLabel: _activeRide == null ? 'Full Map' : null,
                            onActionTap: _activeRide == null
                                ? () => _openPinPicker(isPickup: _mapPinMode == 'pickup')
                                : null,
                            userAgentPackageName: 'com.manipur.superapp.customer',
                          ),
                          const SizedBox(height: 14),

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
                          ] else ...[
                            // Modern "Where to?" Booking Card
                            Container(
                              padding: const EdgeInsets.all(20),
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
                                  const Text('Choose a landmark or drop a pin on the map', style: TextStyle(fontSize: 12.5, color: ManipurTheme.muted)),
                                  const SizedBox(height: 16),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: _pickupPin != null
                                            ? InputDecorator(
                                                decoration: InputDecoration(
                                                  labelText: '${s.pickup} (Pinned)',
                                                  prefixIcon: const Icon(Icons.person_pin_circle_rounded, color: Color(0xFF16A34A), size: 20),
                                                  suffixIcon: IconButton(
                                                    icon: const Icon(Icons.close_rounded, size: 18),
                                                    onPressed: () => setState(() => _pickupPin = null),
                                                  ),
                                                ),
                                                child: Text(_pickupPin!.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                                              )
                                            : DropdownButtonFormField<LandmarkModel>(
                                                value: _pickup,
                                                isExpanded: true,
                                                decoration: InputDecoration(
                                                  labelText: s.pickup,
                                                  prefixIcon: const Icon(Icons.circle, color: Color(0xFF16A34A), size: 12),
                                                ),
                                                items: _landmarks
                                                    .map((l) => DropdownMenuItem(value: l, child: Text(l.displayName(s.isMeitei), overflow: TextOverflow.ellipsis)))
                                                    .toList(),
                                                onChanged: (v) => setState(() => _pickup = v),
                                              ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton.filledTonal(
                                        tooltip: 'Drop pickup pin on map',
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
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: _dropPin != null
                                            ? InputDecorator(
                                                decoration: InputDecoration(
                                                  labelText: '${s.destination} (Pinned)',
                                                  prefixIcon: const Icon(Icons.flag_rounded, color: ManipurTheme.primaryBlue, size: 20),
                                                  suffixIcon: IconButton(
                                                    icon: const Icon(Icons.close_rounded, size: 18),
                                                    onPressed: () => setState(() => _dropPin = null),
                                                  ),
                                                ),
                                                child: Text(_dropPin!.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                                              )
                                            : DropdownButtonFormField<LandmarkModel>(
                                                value: _drop,
                                                isExpanded: true,
                                                decoration: InputDecoration(
                                                  labelText: s.destination,
                                                  prefixIcon: const Icon(Icons.location_on_rounded, color: ManipurTheme.primaryBlue, size: 20),
                                                ),
                                                items: _landmarks
                                                    .map((l) => DropdownMenuItem(value: l, child: Text(l.displayName(s.isMeitei), overflow: TextOverflow.ellipsis)))
                                                    .toList(),
                                                onChanged: (v) => setState(() => _drop = v),
                                              ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton.filledTonal(
                                        tooltip: 'Drop destination pin on map',
                                        style: IconButton.styleFrom(
                                          backgroundColor: ManipurTheme.surfaceSoft,
                                          foregroundColor: ManipurTheme.primaryBlue,
                                          minimumSize: const Size(48, 48),
                                        ),
                                        icon: const Icon(Icons.map_rounded),
                                        onPressed: () => _openPinPicker(isPickup: false),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 18),
                                  ManipurTheme.gradientButton(
                                    label: s.getQuotes,
                                    icon: Icons.search_rounded,
                                    onPressed: (_offline || _zonePaused) ? null : _fetchQuotes,
                                  ),
                                ],
                              ),
                            ),
                            if (_quotes.isNotEmpty) ...[
                              const SizedBox(height: 18),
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
                            ],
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
