import 'dart:async';
import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';
import 'screens/dashboard_tab.dart';
import 'screens/documents_tab.dart';
import 'screens/earnings_tab.dart';
import 'screens/merchant_portal.dart';
import 'screens/provider_profile_tab.dart';
import 'screens/requests_tab.dart';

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
  int _tabIndex = 0;

  bool _isOnline = true;
  bool _busyDuty = false;
  bool _offline = false;
  bool _zonePaused = false;
  String _pauseMsg = '';
  bool _authenticated = false;
  bool _needsRegistration = false;
  bool _showMerchantSignup = false;
  String _userRole = 'PROVIDER';
  bool _obscure = true;
  bool _loginLoading = false;
  bool _registerLoading = false;
  bool _checkingSession = true;

  Map<String, dynamic>? _provider;
  List<Map<String, dynamic>> _documents = [];
  bool _loadingDocs = false;
  String? _docsError;

  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  String _vehicleCat = 'AUTO';
  String _regProviderType = 'DRIVER';
  String _providerType = 'DRIVER';

  bool get _isCourier => _providerType == 'COURIER';

  List<DispatchOfferModel> _offers = [];
  List<FoodDeliveryOfferModel> _foodOffers = [];
  List<ParcelDeliveryOfferModel> _parcelOffers = [];
  int _upcomingFoodPrepCount = 0;
  FoodOrderModel? _activeFoodJob;
  ParcelOrderModel? _activeParcelJob;
  final _foodOtpCtrl = TextEditingController();
  final _parcelOtpCtrl = TextEditingController();
  List<LandmarkModel> _landmarks = [];
  double? _driverLat;
  double? _driverLng;
  RideModel? _activeTrip;
  RideModel? _pendingCashTrip;
  Map<String, dynamic>? _earnings;

  String? _statusMsg;
  bool _isErrorMsg = false;
  Timer? _syncTimer;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _otpCtrl.dispose();
    _foodOtpCtrl.dispose();
    _parcelOtpCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    _plateCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String? msg, {bool error = false}) {
    setState(() {
      _statusMsg = msg;
      _isErrorMsg = error;
    });
  }

  bool get _isMerchant =>
      _userRole == 'MERCHANT_OWNER' || _userRole == 'MERCHANT_STAFF';

  Future<void> _restoreSession() async {
    await _api.loadSavedToken();
    if (_api.token != null && _api.token!.isNotEmpty) {
      try {
        final me = await _api.getMe();
        final role = (me?.role ?? 'PROVIDER').toUpperCase();
        if (role == 'MERCHANT_OWNER' || role == 'MERCHANT_STAFF') {
          if (mounted) {
            setState(() {
              _userRole = role;
              _authenticated = true;
              _needsRegistration = false;
              _checkingSession = false;
            });
          }
          return;
        }
        await _api.getProviderStatus();
        if (mounted) {
          setState(() {
            _userRole = role;
            _authenticated = true;
            _checkingSession = false;
          });
          await _syncFromServer();
          unawaited(_loadDocuments());
          _startSync();
          return;
        }
      } catch (_) {
        await _api.clearToken();
      }
    }
    if (mounted) setState(() => _checkingSession = false);
  }

  void _startSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_authenticated && !_needsRegistration && !_isMerchant) _syncFromServer();
    });
  }

  Future<void> _loginWithPassword() async {
    if (_userCtrl.text.trim().isEmpty || _passCtrl.text.isEmpty) {
      _setStatus('Enter username and password.', error: true);
      return;
    }
    setState(() {
      _loginLoading = true;
      _statusMsg = null;
      _isErrorMsg = false;
    });
    try {
      final loginData = await _api.loginWithPassword(
        username: _userCtrl.text.trim(),
        password: _passCtrl.text,
      );
      final userMap = loginData['user'] as Map<String, dynamic>?;
      final role = '${userMap?['role'] ?? 'PROVIDER'}'.toUpperCase();
      if (role == 'MERCHANT_OWNER' || role == 'MERCHANT_STAFF') {
        if (!mounted) return;
        _syncTimer?.cancel();
        setState(() {
          _userRole = role;
          _authenticated = true;
          _needsRegistration = false;
          _showMerchantSignup = false;
          _statusMsg = null;
          _isErrorMsg = false;
        });
        return;
      }
      try {
        await _api.getProviderStatus();
        if (!mounted) return;
        setState(() {
          _userRole = role;
          _authenticated = true;
          _needsRegistration = false;
          _statusMsg = null;
          _isErrorMsg = false;
        });
        await _syncFromServer();
        unawaited(_loadDocuments());
        _startSync();
      } on ApiException catch (e) {
        if (e.statusCode == 404 && mounted) {
          setState(() {
            _userRole = role;
            _authenticated = true;
            _needsRegistration = true;
            _statusMsg = null;
            _isErrorMsg = false;
          });
        } else {
          rethrow;
        }
      }
    } catch (e) {
      if (mounted) _setStatus('$e', error: true);
    } finally {
      if (mounted) setState(() => _loginLoading = false);
    }
  }

  Future<void> _registerProvider() async {
    if (_nameCtrl.text.trim().isEmpty ||
        _plateCtrl.text.trim().isEmpty ||
        _modelCtrl.text.trim().isEmpty) {
      _setStatus('Please complete all vehicle & profile fields.', error: true);
      return;
    }
    setState(() {
      _registerLoading = true;
      _statusMsg = null;
      _isErrorMsg = false;
    });
    try {
      await _api.registerProvider(
        fullName: _nameCtrl.text.trim(),
        vehicleCategory: _vehicleCat,
        plateNumber: _plateCtrl.text.trim(),
        vehicleModel: _modelCtrl.text.trim(),
        providerType: _regProviderType,
      );
      if (!mounted) return;
      setState(() {
        _needsRegistration = false;
        _statusMsg = 'Registered! Awaiting admin approval to go online.';
        _isErrorMsg = false;
      });
      await _syncFromServer();
      unawaited(_loadDocuments());
      _startSync();
    } catch (e) {
      if (mounted) _setStatus('$e', error: true);
    } finally {
      if (mounted) setState(() => _registerLoading = false);
    }
  }

  Future<void> _loadDocuments() async {
    if (_loadingDocs) return;
    setState(() {
      _loadingDocs = true;
      _docsError = null;
    });
    try {
      final list = await _api.getProviderDocuments();
      if (!mounted) return;
      setState(() {
        _documents = list;
        _loadingDocs = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _docsError = '$e';
        _loadingDocs = false;
      });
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
      final pType = '${prov['provider_type'] ?? 'DRIVER'}'.toUpperCase();
      final isCourier = pType == 'COURIER';
      final offers = (!isCourier && serverActive == null)
          ? await _api.getOffers(providerId: pid)
          : <DispatchOfferModel>[];
      List<FoodDeliveryOfferModel> foodOffers = isCourier ? <FoodDeliveryOfferModel>[] : _foodOffers;
      List<ParcelDeliveryOfferModel> parcelOffers = isCourier ? _parcelOffers : <ParcelDeliveryOfferModel>[];
      int upcomingFood = isCourier ? 0 : _upcomingFoodPrepCount;
      FoodOrderModel? activeFood = isCourier ? null : _activeFoodJob;
      ParcelOrderModel? activeParcel = isCourier ? _activeParcelJob : null;
      if (!isCourier) {
        try {
          activeFood = await _api.getActiveFoodJob();
          if (activeFood == null && serverActive == null) {
            final fRes = await _api.getFoodOffers();
            foodOffers = fRes.offers;
            upcomingFood = fRes.upcomingPreparingCount;
          } else {
            foodOffers = <FoodDeliveryOfferModel>[];
          }
        } catch (_) {}
      } else {
        try {
          activeParcel = await _api.getActiveParcelJob();
          if (activeParcel == null) {
            parcelOffers = await _api.getParcelOffers();
          } else {
            parcelOffers = <ParcelDeliveryOfferModel>[];
          }
        } catch (_) {}
      }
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
        _provider = prov;
        _providerType = pType;
        _driverLat = (prov['lat'] as num?)?.toDouble();
        _driverLng = (prov['lng'] as num?)?.toDouble();
        _isOnline = (prov['is_online'] as num? ?? 0).toInt() == 1;
        _zonePaused = zone['status'] == 'PAUSED';
        _pauseMsg = (zone['pause_message_en'] ?? '') as String;
        _activeTrip = serverActive;
        _offers = offers;
        _activeFoodJob = activeFood;
        _foodOffers = foodOffers;
        _activeParcelJob = activeParcel;
        _parcelOffers = parcelOffers;
        _upcomingFoodPrepCount = upcomingFood;
        if (earn != null) _earnings = earn;
        if (hadTrip && serverActive == null && !wasCompleted) {
          _statusMsg = 'Ride ended or cancelled by customer.';
          _isErrorMsg = false;
          _otpCtrl.clear();
        } else if (_statusMsg != null && _statusMsg!.startsWith('Sync error')) {
          _statusMsg = null;
          _isErrorMsg = false;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _offline = true;
        _statusMsg = 'Sync error (${_api.baseUrl}): $e';
        _isErrorMsg = true;
      });
    } finally {
      _syncing = false;
    }
  }

  Future<void> _toggleDuty() async {
    if (_busyDuty) return;
    final next = !_isOnline;
    setState(() => _busyDuty = true);
    try {
      final res = await _api.setProviderDuty(next);
      final prov = res['provider'] as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _provider = prov;
        _isOnline = (prov['is_online'] as num? ?? 0).toInt() == 1;
        _statusMsg = _isOnline ? 'You are now online.' : 'You are now offline.';
        _isErrorMsg = false;
      });
      await _syncFromServer();
    } catch (e) {
      if (mounted) _setStatus('Could not update duty: $e', error: true);
    } finally {
      if (mounted) setState(() => _busyDuty = false);
    }
  }

  Future<void> _accept(DispatchOfferModel o) async {
    try {
      final ride = await _api.acceptOffer(o.id);
      if (!mounted) return;
      setState(() {
        _activeTrip = ride;
        _offers = [];
        _tabIndex = 0;
        _statusMsg = 'Assigned! Head to pickup.';
        _isErrorMsg = false;
      });
    } catch (e) {
      if (mounted) _setStatus('Could not accept: $e', error: true);
      await _syncFromServer();
    }
  }

  Future<void> _acceptFood(FoodDeliveryOfferModel o) async {
    try {
      final job = await _api.acceptFoodOffer(o.id);
      if (!mounted) return;
      setState(() {
        _activeFoodJob = job;
        _foodOffers = [];
        _tabIndex = 0;
        _statusMsg = 'Food delivery assigned! Head to ${job.outletName}.';
        _isErrorMsg = false;
      });
    } catch (e) {
      if (mounted) _setStatus('Could not accept delivery: $e', error: true);
      await _syncFromServer();
    }
  }

  Future<void> _declineFood(FoodDeliveryOfferModel o) async {
    try {
      await _api.declineFoodOffer(o.id);
      if (!mounted) return;
      setState(() {
        _foodOffers = _foodOffers.where((x) => x.id != o.id).toList();
        _statusMsg = 'Food delivery declined.';
        _isErrorMsg = false;
      });
    } catch (e) {
      if (mounted) _setStatus('Could not decline: $e', error: true);
    }
  }

  Future<void> _pickupFood() async {
    if (_activeFoodJob == null) return;
    try {
      final job = await _api.pickupFoodJob(_activeFoodJob!.id, _foodOtpCtrl.text.trim());
      if (!mounted) return;
      setState(() {
        _activeFoodJob = job;
        _foodOtpCtrl.clear();
        _statusMsg = 'Picked up! Deliver to ${job.deliveryLabel}.';
        _isErrorMsg = false;
      });
    } catch (e) {
      if (mounted) _setStatus('Pickup OTP error: $e', error: true);
    }
  }

  Future<void> _deliverFood() async {
    if (_activeFoodJob == null) return;
    final done = _activeFoodJob!;
    try {
      await _api.deliverFoodJob(done.id);
      if (!mounted) return;
      setState(() {
        _activeFoodJob = null;
        _statusMsg = 'Food delivered (${formatInr(done.totalPaise)} cash collected).';
        _isErrorMsg = false;
      });
      await _syncFromServer();
    } catch (e) {
      if (mounted) _setStatus('Delivery error: $e', error: true);
    }
  }

  Future<void> _acceptParcel(ParcelDeliveryOfferModel o) async {
    try {
      final job = await _api.acceptParcelOffer(o.id);
      if (!mounted) return;
      setState(() {
        _activeParcelJob = job;
        _parcelOffers = [];
        _tabIndex = 0;
        _statusMsg = 'Parcel assigned! Head to ${job.pickupLabel}.';
        _isErrorMsg = false;
      });
    } catch (e) {
      if (mounted) _setStatus('Could not accept parcel: $e', error: true);
      await _syncFromServer();
    }
  }

  Future<void> _declineParcel(ParcelDeliveryOfferModel o) async {
    try {
      await _api.declineParcelOffer(o.id);
      if (!mounted) return;
      setState(() {
        _parcelOffers = _parcelOffers.where((x) => x.id != o.id).toList();
        _statusMsg = 'Parcel offer declined.';
        _isErrorMsg = false;
      });
    } catch (e) {
      if (mounted) _setStatus('Could not decline: $e', error: true);
    }
  }

  Future<void> _pickupParcel() async {
    if (_activeParcelJob == null) return;
    try {
      final job = await _api.pickupParcelJob(_activeParcelJob!.id, _parcelOtpCtrl.text.trim());
      if (!mounted) return;
      setState(() {
        _activeParcelJob = job;
        _parcelOtpCtrl.clear();
        _statusMsg = 'Parcel picked up! Deliver to ${job.dropLabel}.';
        _isErrorMsg = false;
      });
    } catch (e) {
      if (mounted) _setStatus('Pickup OTP error: $e', error: true);
    }
  }

  Future<void> _deliverParcel() async {
    if (_activeParcelJob == null) return;
    final done = _activeParcelJob!;
    try {
      await _api.deliverParcelJob(done.id, _parcelOtpCtrl.text.trim());
      if (!mounted) return;
      setState(() {
        _activeParcelJob = null;
        _parcelOtpCtrl.clear();
        _statusMsg = 'Parcel delivered (${formatInr(done.totalPaise)} cash collected).';
        _isErrorMsg = false;
      });
      await _syncFromServer();
    } catch (e) {
      if (mounted) _setStatus('Delivery OTP error: $e', error: true);
    }
  }

  Future<void> _decline(DispatchOfferModel o) async {
    try {
      await _api.declineOffer(o.id);
      if (!mounted) return;
      setState(() {
        _offers = _offers.where((x) => x.id != o.id).toList();
        _statusMsg = 'Offer declined.';
        _isErrorMsg = false;
      });
    } catch (e) {
      if (mounted) _setStatus('Could not decline: $e', error: true);
    }
  }

  Future<void> _markArrived() async {
    if (_activeTrip == null) return;
    try {
      final ride = await _api.markArrived(_activeTrip!.id);
      if (mounted) {
        setState(() {
          _activeTrip = ride;
          _statusMsg = 'Marked arrived. Ask rider for 4-digit OTP.';
          _isErrorMsg = false;
        });
      }
    } catch (e) {
      if (mounted) _setStatus('$e', error: true);
    }
  }

  Future<void> _startTrip() async {
    if (_activeTrip == null) return;
    try {
      final ride = await _api.startTrip(_activeTrip!.id, _otpCtrl.text.trim());
      if (mounted) {
        setState(() {
          _activeTrip = ride;
          _statusMsg = 'Trip started!';
          _isErrorMsg = false;
        });
      }
    } catch (e) {
      if (mounted) _setStatus('OTP error: $e', error: true);
    }
  }

  Future<void> _completeTrip() async {
    if (_activeTrip == null) return;
    final doneTrip = _activeTrip!;
    try {
      await _api.completeTrip(doneTrip.id);
      if (!mounted) return;
      setState(() {
        _statusMsg = doneTrip.paymentMode == 'CASH'
            ? 'Trip completed — confirm cash below!'
            : 'Trip completed — ledger updated!';
        _isErrorMsg = false;
        _pendingCashTrip = doneTrip.paymentMode == 'CASH' ? doneTrip : null;
        _activeTrip = null;
        _otpCtrl.clear();
      });
      await _syncFromServer();
    } catch (e) {
      if (mounted) _setStatus('$e', error: true);
    }
  }

  Future<void> _confirmCash() async {
    if (_pendingCashTrip == null) return;
    final t = _pendingCashTrip!;
    try {
      await _api.confirmCash(t.id, t.finalFarePaise);
      if (!mounted) return;
      setState(() {
        _pendingCashTrip = null;
        _statusMsg = 'Cash collection confirmed (${formatInr(t.finalFarePaise)}).';
        _isErrorMsg = false;
      });
      await _syncFromServer();
    } catch (e) {
      if (mounted) _setStatus('Cash confirm error: $e', error: true);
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
        _setStatus('GPS moved to ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}');
      }
    } catch (e) {
      if (mounted) _setStatus('Location error: $e', error: true);
    }
  }

  Future<void> _sendLocationPing(BuildContext ctx) async {
    final latCtrl = TextEditingController(text: _driverLat?.toStringAsFixed(5) ?? '');
    final lngCtrl = TextEditingController(text: _driverLng?.toStringAsFixed(5) ?? '');
    await showDialog<void>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Update GPS Location'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: latCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Latitude', hintText: '24.80740'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: lngCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Longitude', hintText: '93.94100'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final lat = double.tryParse(latCtrl.text.trim());
              final lng = double.tryParse(lngCtrl.text.trim());
              if (lat == null || lng == null) return;
              Navigator.pop(dialogCtx);
              await _updateDriverPin(lat, lng);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    latCtrl.dispose();
    lngCtrl.dispose();
  }

  Future<void> _openSupportDialog(BuildContext ctx) async {
    final subjCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    await showDialog<void>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Operations Support'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: subjCtrl, decoration: const InputDecoration(labelText: 'Subject')),
            const SizedBox(height: 10),
            TextField(controller: msgCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Message')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final subj = subjCtrl.text.trim();
              final msg = msgCtrl.text.trim();
              if (subj.isEmpty || msg.isEmpty) return;
              Navigator.pop(dialogCtx);
              try {
                final res = await _api.createSupportTicket(
                  bookingId: _activeTrip?.id,
                  subject: subj,
                  message: msg,
                );
                if (mounted) _setStatus('Support ticket opened (${res['ticketId']}).');
              } catch (e) {
                if (mounted) _setStatus('$e', error: true);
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

  Future<void> _logout() async {
    _syncTimer?.cancel();
    await _api.logout();
    if (!mounted) return;
    setState(() {
      _authenticated = false;
      _needsRegistration = false;
      _showMerchantSignup = false;
      _userRole = 'PROVIDER';
      _providerType = 'DRIVER';
      _regProviderType = 'DRIVER';
      _provider = null;
      _activeTrip = null;
      _activeFoodJob = null;
      _activeParcelJob = null;
      _pendingCashTrip = null;
      _offers = [];
      _foodOffers = [];
      _parcelOffers = [];
      _earnings = null;
      _documents = [];
      _tabIndex = 0;
      _statusMsg = null;
      _isErrorMsg = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ManipurStrings(_locale);
    return MaterialApp(
      title: s.driverAppTitle,
      debugShowCheckedModeBanner: false,
      theme: ManipurTheme.light(isMeitei: s.isMeitei),
      home: Builder(
        builder: (shellCtx) {
          if (_checkingSession) {
            return Scaffold(
              backgroundColor: ManipurTheme.surface,
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ManipurTheme.brandLogo(size: 84, padding: 5),
                    const SizedBox(height: 16),
                    Text(
                      s.driverAppTitle,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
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
            );
          }

          if (!_authenticated) {
            if (_showMerchantSignup) {
              return _RestaurantSignupScreen(
                api: _api,
                onBack: () => setState(() => _showMerchantSignup = false),
                onRegistered: () {
                  setState(() {
                    _userRole = 'MERCHANT_OWNER';
                    _authenticated = true;
                    _showMerchantSignup = false;
                    _needsRegistration = false;
                  });
                },
              );
            }
            return _buildLoginScreen(shellCtx, s);
          }
          if (_isMerchant) {
            return MerchantPortalShell(
              api: _api,
              strings: s,
              onToggleLocale: () => setState(() => _locale = s.isMeitei ? 'en' : 'mni-Mtei'),
              onLogout: () => unawaited(_logout()),
            );
          }
          if (_needsRegistration) return _buildRegistrationScreen(s);
          return _buildPartnerShell(shellCtx, s);
        },
      ),
    );
  }

  Widget _buildLoginScreen(BuildContext shellCtx, ManipurStrings s) {
    return Scaffold(
      backgroundColor: ManipurTheme.surface,
      body: SingleChildScrollView(
        child: Column(
          children: [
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
                              onTap: () => setState(() => _locale = s.isMeitei ? 'en' : 'mni-Mtei'),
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
                          s.driverAppTitle,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Driver & Delivery Partner Portal',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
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
                          'Partner Sign In',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Drivers & Restaurants sign in to the right portal automatically',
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
                          onSubmitted: (_) => _loginWithPassword(),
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
                        if (_statusMsg != null) ...[
                          const SizedBox(height: 12),
                          AppErrorState(message: _statusMsg!),
                        ],
                        const SizedBox(height: 18),
                        ManipurTheme.gradientButton(
                          label: 'Sign In',
                          icon: Icons.arrow_forward_rounded,
                          loading: _loginLoading,
                          onPressed: _loginWithPassword,
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ManipurTheme.foodColor,
                            side: const BorderSide(color: ManipurTheme.foodColor),
                          ),
                          onPressed: () => setState(() {
                            _statusMsg = null;
                            _isErrorMsg = false;
                            _showMerchantSignup = true;
                          }),
                          icon: const Icon(Icons.storefront_rounded, size: 18),
                          label: const Text('Register a Restaurant'),
                        ),
                        const SizedBox(height: 14),
                        Center(
                          child: TextButton.icon(
                            onPressed: () async {
                              final changed = await showServerUrlDialog(shellCtx, _api);
                              if (changed && mounted) setState(() {});
                            },
                            icon: const Icon(Icons.dns_outlined, size: 15, color: ManipurTheme.primaryBlue),
                            label: Text(
                              'Server: ${_api.baseUrl} (tap to change)',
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

  Widget _buildRegistrationScreen(ManipurStrings s) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Partner Onboarding'),
        flexibleSpace: ManipurTheme.gradientAppBarBackground(),
      ),
      body: ManipurTheme.gradientScaffoldBody(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            ManipurTheme.pageFrame(
              maxWidth: 460,
              child: Container(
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
                    const Text(
                      'Complete Driver Registration',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Your profile starts in Pending review until approved by operations.',
                      style: TextStyle(fontSize: 13, color: ManipurTheme.muted),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Partner Role',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ManipurTheme.inkSecondary),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Ride & Food Driver'),
                          selected: _regProviderType == 'DRIVER',
                          onSelected: (_) => setState(() => _regProviderType = 'DRIVER'),
                          selectedColor: ManipurTheme.rideBg,
                          side: BorderSide(color: _regProviderType == 'DRIVER' ? ManipurTheme.primaryBlue : ManipurTheme.border),
                          labelStyle: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: _regProviderType == 'DRIVER' ? ManipurTheme.primaryBlue : ManipurTheme.ink,
                          ),
                          showCheckmark: false,
                        ),
                        ChoiceChip(
                          label: const Text('Parcel Courier'),
                          selected: _regProviderType == 'COURIER',
                          onSelected: (_) => setState(() => _regProviderType = 'COURIER'),
                          selectedColor: ManipurTheme.parcelBg,
                          side: BorderSide(color: _regProviderType == 'COURIER' ? ManipurTheme.parcelColor : ManipurTheme.border),
                          labelStyle: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: _regProviderType == 'COURIER' ? ManipurTheme.parcelColor : ManipurTheme.ink,
                          ),
                          showCheckmark: false,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Full Name',
                        prefixIcon: Icon(Icons.person_outline_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _vehicleCat,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle Category',
                        prefixIcon: Icon(Icons.directions_car_outlined),
                      ),
                      items: const ['AUTO', 'E_RICKSHAW', 'HATCHBACK', 'SEDAN', 'BIKE']
                          .map((c) => DropdownMenuItem(value: c, child: Text(c.replaceAll('_', ' '))))
                          .toList(),
                      onChanged: (v) => setState(() => _vehicleCat = v ?? 'AUTO'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _plateCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Plate Number',
                        hintText: 'e.g. MN01T1234',
                        prefixIcon: Icon(Icons.confirmation_number_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _modelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle Model',
                        hintText: 'e.g. Bajaj RE Auto',
                        prefixIcon: Icon(Icons.local_taxi_outlined),
                      ),
                    ),
                    if (_statusMsg != null) ...[
                      const SizedBox(height: 12),
                      AppErrorState(message: _statusMsg!),
                    ],
                    const SizedBox(height: 18),
                    ManipurTheme.gradientButton(
                      label: 'Submit Registration',
                      icon: Icons.check_circle_outline_rounded,
                      loading: _registerLoading,
                      onPressed: _registerProvider,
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

  Widget _buildPartnerShell(BuildContext shellCtx, ManipurStrings s) {
    final isWide = MediaQuery.of(shellCtx).size.width >= 760;

    final tabs = [
      ProviderDashboardTab(
        api: _api,
        strings: s,
        provider: _provider,
        isOnline: _isOnline,
        offline: _offline,
        busyDuty: _busyDuty,
        driverLat: _driverLat,
        driverLng: _driverLng,
        landmarks: _landmarks,
        offers: _offers,
        foodOffers: _foodOffers,
        parcelOffers: _parcelOffers,
        activeTrip: _activeTrip,
        activeFoodJob: _activeFoodJob,
        activeParcelJob: _activeParcelJob,
        foodOtpCtrl: _foodOtpCtrl,
        parcelOtpCtrl: _parcelOtpCtrl,
        pendingCashTrip: _pendingCashTrip,
        earnings: _earnings,
        otpCtrl: _otpCtrl,
        statusMsg: _statusMsg,
        isErrorMsg: _isErrorMsg,
        onToggleLocale: () => setState(() => _locale = s.isMeitei ? 'en' : 'mni-Mtei'),
        onToggleDuty: () => unawaited(_toggleDuty()),
        onOpenProfile: () => setState(() => _tabIndex = 4),
        onOpenRequests: () => setState(() => _tabIndex = 1),
        onOpenEarnings: () => setState(() => _tabIndex = 2),
        onOpenCoordsDialog: () => unawaited(_sendLocationPing(shellCtx)),
        onUpdateDriverPin: (lat, lng) => unawaited(_updateDriverPin(lat, lng)),
        onAcceptOffer: (o) => unawaited(_accept(o)),
        onDeclineOffer: (o) => unawaited(_decline(o)),
        onAcceptFoodOffer: (o) => unawaited(_acceptFood(o)),
        onDeclineFoodOffer: (o) => unawaited(_declineFood(o)),
        onAcceptParcelOffer: (o) => unawaited(_acceptParcel(o)),
        onDeclineParcelOffer: (o) => unawaited(_declineParcel(o)),
        onPickupParcel: () => unawaited(_pickupParcel()),
        onDeliverParcel: () => unawaited(_deliverParcel()),
        onPickupFood: () => unawaited(_pickupFood()),
        onDeliverFood: () => unawaited(_deliverFood()),
        onMarkArrived: () => unawaited(_markArrived()),
        onStartTrip: () => unawaited(_startTrip()),
        onCompleteTrip: () => unawaited(_completeTrip()),
        onConfirmCash: () => unawaited(_confirmCash()),
      ),
      ProviderRequestsTab(
        strings: s,
        isOnline: _isOnline,
        isCourier: _isCourier,
        activeTrip: _activeTrip,
        activeFoodJob: _activeFoodJob,
        activeParcelJob: _activeParcelJob,
        offers: _offers,
        foodOffers: _foodOffers,
        parcelOffers: _parcelOffers,
        upcomingFoodPrepCount: _upcomingFoodPrepCount,
        onRefresh: _syncFromServer,
        onToggleDuty: () => unawaited(_toggleDuty()),
        onGoToActiveTrip: () => setState(() => _tabIndex = 0),
        onAccept: (o) => unawaited(_accept(o)),
        onDecline: (o) => unawaited(_decline(o)),
        onAcceptFood: (o) => unawaited(_acceptFood(o)),
        onDeclineFood: (o) => unawaited(_declineFood(o)),
        onAcceptParcel: (o) => unawaited(_acceptParcel(o)),
        onDeclineParcel: (o) => unawaited(_declineParcel(o)),
      ),
      ProviderEarningsTab(
        earnings: _earnings,
        onRefresh: _syncFromServer,
        onOpenSupport: () => unawaited(_openSupportDialog(shellCtx)),
      ),
      ProviderDocumentsTab(
        api: _api,
        provider: _provider,
        documents: _documents,
        loading: _loadingDocs,
        error: _docsError,
        onRefresh: _loadDocuments,
        onOpenSupport: () => unawaited(_openSupportDialog(shellCtx)),
      ),
      ProviderProfileTab(
        api: _api,
        strings: s,
        provider: _provider,
        offline: _offline,
        driverLat: _driverLat,
        driverLng: _driverLng,
        onToggleLocale: () => setState(() => _locale = s.isMeitei ? 'en' : 'mni-Mtei'),
        onOpenCoordsDialog: () => unawaited(_sendLocationPing(shellCtx)),
        onOpenDocs: () {
          setState(() => _tabIndex = 3);
          unawaited(_loadDocuments());
        },
        onOpenSupport: () => unawaited(_openSupportDialog(shellCtx)),
        onLogout: () => unawaited(_logout()),
      ),
    ];

    void onSelectTab(int idx) {
      setState(() => _tabIndex = idx);
      if (idx == 3) unawaited(_loadDocuments());
    }

    Widget requestIcon(bool selected) {
      final totalOpen = _isCourier
          ? _parcelOffers.length
          : (_offers.length + _foodOffers.length);
      final accent = _isCourier ? ManipurTheme.parcelColor : ManipurTheme.primaryBlue;
      final icon = Icon(
        _isCourier
            ? (selected ? Icons.local_shipping_rounded : Icons.local_shipping_outlined)
            : (selected ? Icons.notifications_active_rounded : Icons.notifications_none_rounded),
        color: selected ? accent : null,
      );
      if (totalOpen == 0) return icon;
      return Badge(
        label: Text('$totalOpen'),
        backgroundColor: accent,
        child: icon,
      );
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

    final activeAccent = _isCourier ? ManipurTheme.parcelColor : ManipurTheme.primaryBlue;
    final activeBg = _isCourier ? ManipurTheme.parcelBg : ManipurTheme.rideBg;
    final reqLabel = _isCourier ? 'Parcels' : s.navRequests;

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
                indicatorColor: activeBg,
                labelType: NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 16),
                  child: ManipurTheme.brandLogo(size: 40, padding: 3, shadow: false),
                ),
                destinations: [
                  NavigationRailDestination(
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded, color: activeAccent),
                    label: Text(s.navDashboard),
                  ),
                  NavigationRailDestination(
                    icon: requestIcon(false),
                    selectedIcon: requestIcon(true),
                    label: Text(reqLabel),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.account_balance_wallet_outlined),
                    selectedIcon: Icon(Icons.account_balance_wallet_rounded, color: activeAccent),
                    label: Text(s.navEarnings),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.folder_outlined),
                    selectedIcon: Icon(Icons.folder_rounded, color: activeAccent),
                    label: Text(s.navDocs),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.person_outline_rounded),
                    selectedIcon: Icon(Icons.person_rounded, color: activeAccent),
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
          indicatorColor: activeBg,
          onDestinationSelected: onSelectTab,
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded, color: activeAccent),
              label: s.navDashboard,
            ),
            NavigationDestination(
              icon: requestIcon(false),
              selectedIcon: requestIcon(true),
              label: reqLabel,
            ),
            NavigationDestination(
              icon: const Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: Icon(Icons.account_balance_wallet_rounded, color: activeAccent),
              label: s.navEarnings,
            ),
            NavigationDestination(
              icon: const Icon(Icons.folder_outlined),
              selectedIcon: Icon(Icons.folder_rounded, color: activeAccent),
              label: s.navDocs,
            ),
            NavigationDestination(
              icon: const Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded, color: activeAccent),
              label: s.navProfile,
            ),
          ],
        ),
      ),
    );
  }
}

/// Self-service Restaurant Registration screen inside the Partner App.
class _RestaurantSignupScreen extends StatefulWidget {
  final ManipurApiClient api;
  final VoidCallback onBack;
  final VoidCallback onRegistered;

  const _RestaurantSignupScreen({
    required this.api,
    required this.onBack,
    required this.onRegistered,
  });

  @override
  State<_RestaurantSignupScreen> createState() => _RestaurantSignupScreenState();
}

class _RestaurantSignupScreenState extends State<_RestaurantSignupScreen> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _outletCtrl = TextEditingController();
  final _cuisineCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _fssaiCtrl = TextEditingController();
  final _openCtrl = TextEditingController(text: '09:00');
  final _closeCtrl = TextEditingController(text: '21:30');
  final _prepCtrl = TextEditingController(text: '20');
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    _outletCtrl.dispose();
    _cuisineCtrl.dispose();
    _addrCtrl.dispose();
    _fssaiCtrl.dispose();
    _openCtrl.dispose();
    _closeCtrl.dispose();
    _prepCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final user = _userCtrl.text.trim();
    final pass = _passCtrl.text;
    final outlet = _outletCtrl.text.trim();
    if (user.isEmpty || pass.length < 4 || outlet.isEmpty) {
      setState(() => _error = 'Enter username, password (4+ chars), and restaurant name.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.api.merchantSignup(
        username: user,
        password: pass,
        outletName: outlet,
        cuisine: _cuisineCtrl.text.trim(),
        addressText: _addrCtrl.text.trim(),
        fssaiNumber: _fssaiCtrl.text.trim(),
        openTime: _openCtrl.text.trim().isEmpty ? '09:00' : _openCtrl.text.trim(),
        closeTime: _closeCtrl.text.trim().isEmpty ? '21:30' : _closeCtrl.text.trim(),
        defaultPrepMinutes: int.tryParse(_prepCtrl.text.trim()) ?? 20,
      );
      if (mounted) widget.onRegistered();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: widget.onBack,
        ),
        title: const Text('Register Restaurant'),
        flexibleSpace: const SizedBox.expand(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: ManipurTheme.foodGradient,
            ),
          ),
        ),
      ),
      body: ManipurTheme.gradientScaffoldBody(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            ManipurTheme.pageFrame(
              maxWidth: 460,
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: ManipurTheme.border),
                  boxShadow: ManipurTheme.softShadow(),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Create your Restaurant Portal',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Upload your menu, prep times, and hours immediately after signup.',
                      style: TextStyle(fontSize: 12.5, color: ManipurTheme.muted),
                    ),
                    const SizedBox(height: 16),
                    TextField(controller: _userCtrl, decoration: const InputDecoration(labelText: 'Login username')),
                    const SizedBox(height: 10),
                    TextField(controller: _passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Password (4+ chars)')),
                    const SizedBox(height: 10),
                    TextField(controller: _outletCtrl, decoration: const InputDecoration(labelText: 'Restaurant name')),
                    const SizedBox(height: 10),
                    TextField(controller: _cuisineCtrl, decoration: const InputDecoration(labelText: 'Cuisine (e.g. Manipuri Thali)')),
                    const SizedBox(height: 10),
                    TextField(controller: _addrCtrl, decoration: const InputDecoration(labelText: 'Address / bazar')),
                    const SizedBox(height: 10),
                    TextField(controller: _fssaiCtrl, decoration: const InputDecoration(labelText: 'FSSAI number')),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _openCtrl, decoration: const InputDecoration(labelText: 'Open (09:00)'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: _closeCtrl, decoration: const InputDecoration(labelText: 'Close (21:30)'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: _prepCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Prep (m)'))),
                      ],
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      AppErrorState(message: _error!),
                    ],
                    const SizedBox(height: 18),
                    ManipurTheme.gradientButton(
                      label: 'Create Restaurant Portal',
                      icon: Icons.storefront_rounded,
                      loading: _loading,
                      gradient: ManipurTheme.foodGradient,
                      onPressed: _submit,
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
