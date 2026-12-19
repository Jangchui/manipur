import 'dart:async';
import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

void main() {
  runApp(const ManipurProviderApp());
}

class ManipurProviderApp extends StatefulWidget {
  const ManipurProviderApp({super.key});

  @override
  State<ManipurProviderApp> createState() => _ManipurProviderAppState();
}

class _ManipurProviderAppState extends State<ManipurProviderApp> {
  final _api = ManipurApiClient();
  String _locale = AppConfig.defaultLocale;
  bool _isOnline = true;
  bool _offline = false;
  bool _zonePaused = false;
  String _pauseMsg = '';
  bool _authenticated = false;
  bool _needsRegistration = false;
  bool _obscure = true;
  String? _providerId;
  String _providerLabel = '';
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  String _vehicleCat = 'AUTO';
  List<DispatchOfferModel> _offers = [];
  List<LandmarkModel> _landmarks = [];
  double? _driverLat;
  double? _driverLng;
  RideModel? _activeTrip;
  final _otpCtrl = TextEditingController();
  String? _statusMsg;
  Map<String, dynamic>? _earnings;
  RideModel? _pendingCashTrip;
  Timer? _syncTimer;
  bool _syncing = false;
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
        await _api.getProviderStatus();
        if (mounted) {
          setState(() {
            _authenticated = true;
            _checkingSession = false;
          });
          await _syncFromServer();
          _startSync();
          return;
        }
      } catch (_) {
        await _api.clearToken();
      }
    }
    if (mounted) setState(() => _checkingSession = false);
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _otpCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    _plateCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  void _startSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_authenticated && !_needsRegistration) _syncFromServer();
    });
  }

  Future<void> _loginWithPassword() async {
    if (_userCtrl.text.trim().isEmpty || _passCtrl.text.isEmpty) {
      setState(() => _statusMsg = 'Enter username and password.');
      return;
    }
    try {
      await _api.loginWithPassword(
        username: _userCtrl.text.trim(),
        password: _passCtrl.text,
      );
      try {
        await _api.getProviderStatus();
        setState(() {
          _authenticated = true;
          _needsRegistration = false;
          _statusMsg = null;
        });
        await _syncFromServer();
        _startSync();
      } on ApiException catch (e) {
        if (e.statusCode == 404) {
          setState(() {
            _authenticated = true;
            _needsRegistration = true;
            _statusMsg = null;
          });
        } else {
          rethrow;
        }
      }
    } catch (e) {
      setState(() => _statusMsg = '$e');
    }
  }

  Future<void> _registerProvider() async {
    try {
      await _api.registerProvider(
        fullName: _nameCtrl.text.trim(),
        vehicleCategory: _vehicleCat,
        plateNumber: _plateCtrl.text.trim(),
        vehicleModel: _modelCtrl.text.trim(),
      );
      setState(() {
        _needsRegistration = false;
        _statusMsg = 'Registered! Awaiting admin approval to go online.';
      });
      await _syncFromServer();
      _startSync();
    } catch (e) {
      setState(() => _statusMsg = '$e');
    }
  }

  Future<void> _syncFromServer() async {
    if (_syncing) return;
    _syncing = true;
    try {
      final status = await _api.getProviderStatus();
      final prov = status['provider'] as Map<String, dynamic>;
      final zone = status['zone'] as Map<String, dynamic>? ?? {};
      final activeJson = status['activeRide'] as Map<String, dynamic>?;
      final serverActive = activeJson == null ? null : RideModel.fromJson(activeJson);
      final pid = prov['id'] as String;
      final offers = serverActive == null ? await _api.getOffers(providerId: pid) : <DispatchOfferModel>[];
      if (_landmarks.isEmpty) {
        try {
          _landmarks = await _api.searchLandmarks('');
        } catch (_) {}
      }
      Map<String, dynamic>? earn;
      try {
        earn = await _api.getEarningsSummary();
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        final hadTrip = _activeTrip != null;
        final wasCompleted = _statusMsg == 'Trip completed — confirm cash below!';
        _offline = false;
        _providerId = pid;
        _providerLabel = '${prov['full_name']} (${prov['plate_number']})';
        _driverLat = (prov['lat'] as num?)?.toDouble();
        _driverLng = (prov['lng'] as num?)?.toDouble();
        _isOnline = (prov['is_online'] as num? ?? 0).toInt() == 1;
        _zonePaused = zone['status'] == 'PAUSED';
        _pauseMsg = (zone['pause_message_en'] ?? '') as String;
        _activeTrip = serverActive;
        _offers = offers;
        if (earn != null) _earnings = earn;
        if (hadTrip && serverActive == null && !wasCompleted) {
          _statusMsg = 'Ride ended or cancelled by customer.';
          _otpCtrl.clear();
        } else if (_statusMsg != null && _statusMsg!.startsWith('Sync error')) {
          _statusMsg = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _offline = true;
        _statusMsg = 'Sync error (${_api.baseUrl}): $e';
      });
    } finally {
      _syncing = false;
    }
  }

  Future<void> _toggleDuty() async {
    final next = !_isOnline;
    try {
      final res = await _api.setProviderDuty(next);
      final prov = res['provider'] as Map<String, dynamic>;
      setState(() {
        _isOnline = (prov['is_online'] as num? ?? 0).toInt() == 1;
        _statusMsg = _isOnline ? 'You are now ONLINE on server.' : 'You are now OFFLINE on server.';
      });
      await _syncFromServer();
    } catch (e) {
      setState(() => _statusMsg = 'Could not update duty: $e');
    }
  }

  Future<void> _accept(DispatchOfferModel o) async {
    try {
      final ride = await _api.acceptOffer(o.id);
      setState(() {
        _activeTrip = ride;
        _offers = [];
        _statusMsg = 'Assigned! Head to pickup.';
      });
    } catch (e) {
      setState(() => _statusMsg = 'Could not accept: $e');
      await _syncFromServer();
    }
  }

  Future<void> _decline(DispatchOfferModel o) async {
    try {
      await _api.declineOffer(o.id);
      setState(() {
        _offers = _offers.where((x) => x.id != o.id).toList();
        _statusMsg = 'Offer declined.';
      });
    } catch (e) {
      setState(() => _statusMsg = 'Could not decline: $e');
    }
  }

  Future<void> _markArrived() async {
    if (_activeTrip == null) return;
    final ride = await _api.markArrived(_activeTrip!.id);
    setState(() => _activeTrip = ride);
  }

  Future<void> _startTrip() async {
    if (_activeTrip == null) return;
    try {
      final ride = await _api.startTrip(_activeTrip!.id, _otpCtrl.text.trim());
      setState(() {
        _activeTrip = ride;
        _statusMsg = 'Trip started!';
      });
    } catch (e) {
      setState(() => _statusMsg = 'OTP error: $e');
    }
  }

  Future<void> _completeTrip() async {
    if (_activeTrip == null) return;
    final doneTrip = _activeTrip!;
    try {
      await _api.completeTrip(doneTrip.id);
      setState(() {
        _statusMsg = doneTrip.paymentMode == 'CASH'
            ? 'Trip completed — confirm cash below!'
            : 'Trip completed — ledger updated!';
        _pendingCashTrip = doneTrip.paymentMode == 'CASH' ? doneTrip : null;
        _activeTrip = null;
        _otpCtrl.clear();
      });
      await _syncFromServer();
    } catch (e) {
      setState(() => _statusMsg = '$e');
    }
  }

  Future<void> _confirmCash() async {
    if (_pendingCashTrip == null) return;
    final t = _pendingCashTrip!;
    try {
      await _api.confirmCash(t.id, t.finalFarePaise);
      setState(() {
        _pendingCashTrip = null;
        _statusMsg = 'Cash collection confirmed (${formatInr(t.finalFarePaise)}).';
      });
      await _syncFromServer();
    } catch (e) {
      setState(() => _statusMsg = 'Cash confirm error: $e');
    }
  }

  Future<void> _updateDriverPin(double lat, double lng) async {
    setState(() {
      _driverLat = lat;
      _driverLng = lng;
    });
    try {
      await _api.sendLocation(lat: lat, lng: lng);
      if (mounted) {
        setState(() => _statusMsg = 'GPS moved to ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}');
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Location error: $e');
    }
  }

  Future<void> _sendLocationPing() async {
    final latCtrl = TextEditingController();
    final lngCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Update Location'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: latCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Latitude')),
            const SizedBox(height: 10),
            TextField(controller: lngCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Longitude')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final lat = double.tryParse(latCtrl.text.trim());
              final lng = double.tryParse(lngCtrl.text.trim());
              if (lat == null || lng == null) return;
              Navigator.pop(ctx);
              try {
                await _api.sendLocation(lat: lat, lng: lng);
                if (mounted) setState(() => _statusMsg = 'Location updated.');
              } catch (e) {
                if (mounted) setState(() => _statusMsg = 'Location error: $e');
              }
            },
            child: const Text('Send'),
          ),
        ],
      ),
    );
    latCtrl.dispose();
    lngCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ManipurStrings(_locale);
    return MaterialApp(
      title: s.driverAppTitle,
      debugShowCheckedModeBanner: false,
      theme: ManipurTheme.light(isMeitei: s.isMeitei),
      home: Scaffold(
        appBar: _authenticated && !_needsRegistration
            ? AppBar(
                title: Text(s.driverAppTitle),
                flexibleSpace: ManipurTheme.gradientAppBarBackground(),
                actions: [
                  IconButton(icon: const Icon(Icons.my_location_rounded), onPressed: _sendLocationPing, tooltip: 'Update GPS'),
                  IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _syncFromServer),
                  TextButton(
                    onPressed: () => setState(() => _locale = s.isMeitei ? 'en' : 'mni-Mtei'),
                    child: Text(s.isMeitei ? 'EN' : 'ꯃꯩꯇꯩ', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.logout_rounded),
                    onPressed: () async {
                      _syncTimer?.cancel();
                      await _api.logout();
                      setState(() {
                        _authenticated = false;
                        _activeTrip = null;
                        _offers = [];
                        _earnings = null;
                      });
                    },
                  ),
                ],
              )
            : null,
        body: ManipurTheme.gradientScaffoldBody(
          child: _checkingSession
              ? const Center(child: CircularProgressIndicator())
              : !_authenticated
                  ? SingleChildScrollView(
                      child: Column(
                        children: [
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
                                            onTap: () => setState(() => _locale = s.isMeitei ? 'en' : 'mni-Mtei'),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                              decoration: BoxDecoration(
                                                color: Colors.white.withValues(alpha: 0.18),
                                                borderRadius: BorderRadius.circular(999),
                                                border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                                              ),
                                              child: Text(s.isMeitei ? 'EN' : 'ꯃꯩꯇꯩ',
                                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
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
                                        child: const Icon(Icons.local_taxi_rounded, size: 38, color: Colors.white),
                                      ),
                                      const SizedBox(height: 14),
                                      Text(s.driverAppTitle,
                                          style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                                      const SizedBox(height: 4),
                                      Text('Driver & Delivery Partner Portal',
                                          style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 14)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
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
                                      const Text('Partner Sign In', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                                      const SizedBox(height: 4),
                                      const Text('Go online and accept rides live', style: TextStyle(fontSize: 13, color: ManipurTheme.muted)),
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
                                        onSubmitted: (_) => _loginWithPassword(),
                                        decoration: InputDecoration(
                                          labelText: 'Password',
                                          prefixIcon: const Icon(Icons.lock_outline_rounded, color: ManipurTheme.primaryBlue),
                                          suffixIcon: IconButton(
                                            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: ManipurTheme.muted),
                                            onPressed: () => setState(() => _obscure = !_obscure),
                                          ),
                                        ),
                                      ),
                                      if (_statusMsg != null) ...[
                                        const SizedBox(height: 12),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(color: ManipurTheme.dangerBg, borderRadius: BorderRadius.circular(10)),
                                          child: Text(_statusMsg!, style: const TextStyle(color: ManipurTheme.danger, fontSize: 12.5, fontWeight: FontWeight.w600)),
                                        ),
                                      ],
                                      const SizedBox(height: 20),
                                      ManipurTheme.gradientButton(
                                        label: 'Sign In',
                                        icon: Icons.arrow_forward_rounded,
                                        onPressed: _loginWithPassword,
                                      ),
                                      const SizedBox(height: 14),
                                      Center(child: Text('Server: ${_api.baseUrl}', style: const TextStyle(fontSize: 11, color: ManipurTheme.muted))),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : _needsRegistration
                      ? ManipurTheme.pageFrame(
                          maxWidth: 460,
                          child: ListView(
                            padding: const EdgeInsets.all(24),
                            children: [
                              Container(
                                padding: const EdgeInsets.all(22),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(color: ManipurTheme.border),
                                  boxShadow: ManipurTheme.softShadow(),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Complete Driver Registration', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                                    const SizedBox(height: 16),
                                    TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Full Name')),
                                    const SizedBox(height: 12),
                                    DropdownButtonFormField<String>(
                                      value: _vehicleCat,
                                      decoration: const InputDecoration(labelText: 'Vehicle Category'),
                                      items: const ['AUTO', 'E_RICKSHAW', 'HATCHBACK', 'SEDAN', 'BIKE']
                                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                                          .toList(),
                                      onChanged: (v) => setState(() => _vehicleCat = v ?? 'AUTO'),
                                    ),
                                    const SizedBox(height: 12),
                                    TextField(controller: _plateCtrl, decoration: const InputDecoration(labelText: 'Plate Number')),
                                    const SizedBox(height: 12),
                                    TextField(controller: _modelCtrl, decoration: const InputDecoration(labelText: 'Vehicle Model')),
                                    if (_statusMsg != null) ...[
                                      const SizedBox(height: 10),
                                      Text(_statusMsg!, style: const TextStyle(color: ManipurTheme.danger)),
                                    ],
                                    const SizedBox(height: 18),
                                    ManipurTheme.gradientButton(label: 'Submit Registration', onPressed: _registerProvider),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      : Column(
                          children: [
                            ConnectionBanner(
                              isOffline: _offline,
                              isZonePaused: _zonePaused,
                              message: _zonePaused ? '${s.zonePausedTitle}: $_pauseMsg' : s.offlineBanner,
                            ),
                            Expanded(
                              child: ListView(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                                children: [
                                  ManipurTheme.pageFrame(
                                    maxWidth: 520,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        // Polished Duty Status Card
                                        Container(
                                          padding: const EdgeInsets.all(16),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(20),
                                            border: Border.all(color: ManipurTheme.border),
                                            boxShadow: ManipurTheme.softShadow(),
                                          ),
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 48,
                                                height: 48,
                                                decoration: BoxDecoration(
                                                  color: _isOnline ? ManipurTheme.okBg : const Color(0xFFF1F5F9),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Icon(
                                                  _isOnline ? Icons.wifi_tethering_rounded : Icons.pause_circle_outline_rounded,
                                                  color: _isOnline ? ManipurTheme.okGreen : ManipurTheme.muted,
                                                  size: 26,
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(_providerLabel.isNotEmpty ? _providerLabel : 'Driver',
                                                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: ManipurTheme.ink)),
                                                    Text(_isOnline ? 'Online • Auto-syncing' : 'Offline • Paused',
                                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _isOnline ? ManipurTheme.okGreen : ManipurTheme.muted)),
                                                  ],
                                                ),
                                              ),
                                              Switch(
                                                value: _isOnline,
                                                activeThumbColor: Colors.white,
                                                activeTrackColor: const Color(0xFF16A34A),
                                                onChanged: (_) => _toggleDuty(),
                                              ),
                                            ],
                                          ),
                                        ),

                                        const SizedBox(height: 14),
                                        // Live Home Map (tap anywhere to move driver GPS pin + shows offer/trip route)
                                        LiveMapCard(
                                          height: 235,
                                          pickupLat: _activeTrip?.pickupLat ?? (_offers.isNotEmpty ? _offers.first.pickupLat : null),
                                          pickupLng: _activeTrip?.pickupLng ?? (_offers.isNotEmpty ? _offers.first.pickupLng : null),
                                          dropLat: _activeTrip?.dropLat ?? (_offers.isNotEmpty ? _offers.first.dropLat : null),
                                          dropLng: _activeTrip?.dropLng ?? (_offers.isNotEmpty ? _offers.first.dropLng : null),
                                          driverLat: _driverLat,
                                          driverLng: _driverLng,
                                          landmarks: _landmarks,
                                          activePinMode: 'driver',
                                          onMapTap: _updateDriverPin,
                                          onLandmarkTap: (lm) => _updateDriverPin(lm.lat, lm.lng),
                                          badgeText: _activeTrip != null
                                              ? 'Active Trip • Tap map to move GPS'
                                              : (_offers.isNotEmpty ? 'Offer Route • Tap map to move GPS' : 'Tap map to move GPS'),
                                          actionLabel: 'Set Coords',
                                          onActionTap: _sendLocationPing,
                                          userAgentPackageName: 'com.manipur.superapp.provider',
                                        ),

                                        if (_earnings != null) ...[
                                          const SizedBox(height: 14),
                                          Builder(builder: (_) {
                                            final owed = (_earnings!['cashOwedPaise'] as num).toInt();
                                            final limit = (_earnings!['cashLimitPaise'] as num).toInt();
                                            final ratio = limit > 0 ? (owed / limit).clamp(0.0, 1.0) : 0.0;
                                            return Container(
                                              padding: const EdgeInsets.all(16),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius: BorderRadius.circular(20),
                                                border: Border.all(color: ManipurTheme.border),
                                                boxShadow: ManipurTheme.softShadow(color: const Color(0x0D1D4ED8)),
                                              ),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: _StatTile(
                                                          label: 'Today',
                                                          value: formatInr((_earnings!['netEarningsTodayPaise'] as num).toInt()),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(
                                                        child: _StatTile(
                                                          label: 'Total Earned',
                                                          value: formatInr((_earnings!['netEarningsTotalPaise'] as num).toInt()),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(
                                                        child: _StatTile(
                                                          label: 'Trips / Rating',
                                                          value: '${_earnings!['completedTripsTotal']} • ★${_earnings!['ratingAvg']}',
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 12),
                                                  Row(
                                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                    children: [
                                                      const Text('Cash Owed Limit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ManipurTheme.muted)),
                                                      Text('${formatInr(owed)} / ${formatInr(limit)}',
                                                          style: TextStyle(
                                                            fontSize: 12,
                                                            fontWeight: FontWeight.w700,
                                                            color: _earnings!['cashLimitPaused'] == true ? ManipurTheme.danger : ManipurTheme.ink,
                                                          )),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 6),
                                                  ClipRRect(
                                                    borderRadius: BorderRadius.circular(999),
                                                    child: LinearProgressIndicator(
                                                      value: ratio,
                                                      minHeight: 7,
                                                      backgroundColor: const Color(0xFFE2E8F0),
                                                      color: ratio >= 0.9 ? ManipurTheme.danger : ManipurTheme.primaryBlue,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          }),
                                        ],

                                        if (_statusMsg != null) ...[
                                          const SizedBox(height: 12),
                                          Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: ManipurTheme.surfaceSoft,
                                              borderRadius: BorderRadius.circular(14),
                                              border: Border.all(color: const Color(0xFFBFDBFE)),
                                            ),
                                            child: Text(_statusMsg!, style: const TextStyle(color: ManipurTheme.primaryBlueDark, fontWeight: FontWeight.w600, fontSize: 13)),
                                          ),
                                        ],

                                        if (_pendingCashTrip != null) ...[
                                          const SizedBox(height: 14),
                                          Container(
                                            padding: const EdgeInsets.all(16),
                                            decoration: BoxDecoration(
                                              color: ManipurTheme.okBg,
                                              borderRadius: BorderRadius.circular(18),
                                              border: Border.all(color: const Color(0xFF86EFAC)),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.stretch,
                                              children: [
                                                Text('Confirm cash collected (${_pendingCashTrip!.bookingCode})',
                                                    style: const TextStyle(fontWeight: FontWeight.w700, color: ManipurTheme.okGreen)),
                                                const SizedBox(height: 4),
                                                Text(formatInr(_pendingCashTrip!.finalFarePaise),
                                                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: ManipurTheme.okGreen)),
                                                const SizedBox(height: 10),
                                                ElevatedButton(
                                                  style: ElevatedButton.styleFrom(backgroundColor: ManipurTheme.okGreen),
                                                  onPressed: _confirmCash,
                                                  child: const Text('Confirm Cash Received'),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],

                                        const SizedBox(height: 16),

                                        if (_activeTrip != null)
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
                                                      Text(_activeTrip!.bookingCode, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                                                      Text(_activeTrip!.status, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11)),
                                                    ],
                                                  ),
                                                ),
                                                Padding(
                                                  padding: const EdgeInsets.all(18),
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                                    children: [
                                                      ManipurTheme.routeTimeline(
                                                        pickup: _activeTrip!.pickupLabel,
                                                        drop: _activeTrip!.dropLabel,
                                                      ),
                                                      const SizedBox(height: 14),
                                                      Text('Collect: ${formatInr(_activeTrip!.finalFarePaise)} (${_activeTrip!.paymentMode})',
                                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: ManipurTheme.ink)),
                                                      const SizedBox(height: 14),
                                                      if (_activeTrip!.status == 'ASSIGNED')
                                                        ManipurTheme.gradientButton(label: s.arrived, icon: Icons.where_to_vote_rounded, onPressed: _markArrived),
                                                      if (_activeTrip!.status == 'DRIVER_ARRIVED') ...[
                                                        TextField(
                                                          controller: _otpCtrl,
                                                          keyboardType: TextInputType.number,
                                                          decoration: const InputDecoration(labelText: 'Customer 4-digit OTP', prefixIcon: Icon(Icons.pin_rounded)),
                                                        ),
                                                        const SizedBox(height: 12),
                                                        ManipurTheme.gradientButton(label: s.startTrip, icon: Icons.play_arrow_rounded, onPressed: _startTrip),
                                                      ],
                                                      if (_activeTrip!.status == 'TRIP_STARTED')
                                                        ManipurTheme.gradientButton(
                                                          label: s.completeTrip,
                                                          icon: Icons.check_circle_rounded,
                                                          gradient: const LinearGradient(colors: [Color(0xFF15803D), Color(0xFF16A34A)]),
                                                          onPressed: _completeTrip,
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          )
                                        else if (_offers.isEmpty)
                                          Container(
                                            padding: const EdgeInsets.all(28),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius: BorderRadius.circular(20),
                                              border: Border.all(color: ManipurTheme.border),
                                              boxShadow: ManipurTheme.softShadow(color: const Color(0x0D1D4ED8)),
                                            ),
                                            child: Column(
                                              children: [
                                                Container(
                                                  width: 56,
                                                  height: 56,
                                                  decoration: const BoxDecoration(color: ManipurTheme.surfaceSoft, shape: BoxShape.circle),
                                                  child: const Icon(Icons.radar_rounded, color: ManipurTheme.primaryBlue, size: 30),
                                                ),
                                                const SizedBox(height: 12),
                                                const Text('Waiting for ride requests', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ManipurTheme.ink)),
                                                const SizedBox(height: 4),
                                                const Text('New bookings from Customer app appear automatically.',
                                                    textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: ManipurTheme.muted)),
                                              ],
                                            ),
                                          )
                                        else
                                          ..._offers.map((o) => Container(
                                                margin: const EdgeInsets.only(bottom: 12),
                                                decoration: BoxDecoration(
                                                  color: Colors.white,
                                                  borderRadius: BorderRadius.circular(20),
                                                  border: Border.all(color: const Color(0xFF93C5FD)),
                                                  boxShadow: ManipurTheme.softShadow(),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                                      decoration: const BoxDecoration(
                                                        gradient: ManipurTheme.headerGradient,
                                                        borderRadius: BorderRadius.vertical(top: Radius.circular(19)),
                                                      ),
                                                      child: Row(
                                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                        children: [
                                                          Text('${o.bookingCode} • ${o.vehicleCategory}',
                                                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                                          Text(formatInr(o.offeredEarningsPaise),
                                                              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                                                        ],
                                                      ),
                                                    ),
                                                    Padding(
                                                      padding: const EdgeInsets.all(16),
                                                      child: Column(
                                                        children: [
                                                          ManipurTheme.routeTimeline(pickup: o.pickupLabel, drop: o.dropLabel),
                                                          const SizedBox(height: 14),
                                                          Row(
                                                            children: [
                                                              Expanded(child: ManipurTheme.gradientButton(label: s.accept, height: 46, onPressed: () => _accept(o))),
                                                              const SizedBox(width: 10),
                                                              Expanded(
                                                                child: OutlinedButton(
                                                                  onPressed: () => _decline(o),
                                                                  child: Text(s.decline),
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              )),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  const _StatTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: ManipurTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: ManipurTheme.muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
        ],
      ),
    );
  }
}
