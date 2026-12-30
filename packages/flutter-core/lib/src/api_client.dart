import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'config.dart';
import 'models.dart';

class ApiException implements Exception {
  final String code;
  final String message;
  final int statusCode;
  ApiException(this.code, this.message, this.statusCode);

  @override
  String toString() => '$code: $message';
}

/// Shared REST client talking directly to the PC test server (`AppConfig.apiBaseUrl`)
/// or the production NestJS `/api/v1` backend.
class ManipurApiClient {
  String _baseUrl;
  final String _defaultBaseUrl;
  final _uuid = const Uuid();
  String? _token;

  ManipurApiClient({String baseUrl = AppConfig.apiBaseUrl})
      : _baseUrl = _normalizeBaseUrl(baseUrl),
        _defaultBaseUrl = _normalizeBaseUrl(baseUrl);

  String get baseUrl => _baseUrl;
  String get defaultBaseUrl => _defaultBaseUrl;

  static String _normalizeBaseUrl(String raw) {
    var u = raw.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  String? get token => _token;

  Future<void> loadSavedToken() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString('api_base_url');
    if (savedUrl != null && savedUrl.trim().isNotEmpty) {
      _baseUrl = _normalizeBaseUrl(savedUrl);
    }
    _token = prefs.getString('auth_token');
  }

  Future<void> setBaseUrl(String url) async {
    final norm = _normalizeBaseUrl(url);
    final prefs = await SharedPreferences.getInstance();
    if (norm.isEmpty) {
      _baseUrl = _defaultBaseUrl;
      await prefs.remove('api_base_url');
    } else {
      _baseUrl = norm;
      await prefs.setString('api_base_url', norm);
    }
  }

  Future<void> saveToken(String token) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', token);
  }

  Future<void> clearToken() async {
    _token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
  }

  Map<String, String> _headers({String? idempotencyKey}) => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
        if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
      };

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? idempotencyKey,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final hdrs = _headers(idempotencyKey: idempotencyKey);
    late http.Response res;
    if (method == 'GET') {
      res = await http.get(uri, headers: hdrs).timeout(const Duration(seconds: 8));
    } else if (method == 'POST') {
      res = await http
          .post(uri, headers: hdrs, body: jsonEncode(body ?? {}))
          .timeout(const Duration(seconds: 8));
    } else if (method == 'PATCH') {
      res = await http
          .patch(uri, headers: hdrs, body: jsonEncode(body ?? {}))
          .timeout(const Duration(seconds: 8));
    } else if (method == 'DELETE') {
      res = await http.delete(uri, headers: hdrs).timeout(const Duration(seconds: 8));
    } else {
      throw UnimplementedError('Method $method not supported');
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400) {
      final err = decoded['error'] as Map<String, dynamic>? ?? {};
      throw ApiException(
        (err['code'] ?? 'HTTP_ERROR') as String,
        (err['message'] ?? 'Request failed') as String,
        res.statusCode,
      );
    }
    return decoded['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> bootstrap() => _request('GET', '/api/v1/config/bootstrap');

  Future<Map<String, dynamic>> requestOtp({required String phoneE164}) =>
      _request('POST', '/api/v1/auth/otp/request', body: {'phoneE164': phoneE164});

  Future<Map<String, dynamic>> loginWithPassword({
    required String username,
    required String password,
  }) async {
    final data = await _request('POST', '/api/v1/auth/login', body: {
      'username': username,
      'password': password,
    });
    await saveToken(data['accessToken'] as String);
    return data;
  }

  Future<Map<String, dynamic>> verifyOtp({
    required String phoneE164,
    required String otp,
    required String role,
  }) async {
    final data = await _request('POST', '/api/v1/auth/otp/verify', body: {
      'phoneE164': phoneE164,
      'otp': otp,
      'role': role,
    });
    await saveToken(data['accessToken'] as String);
    return data;
  }

  Future<void> recordConsent({required String purposeCode, required String locale}) async {
    await _request('POST', '/api/v1/me/consents', body: {
      'purposeCode': purposeCode,
      'noticeVersion': 'v1.0',
      'locale': locale,
      'granted': true,
    });
  }

  Future<List<LandmarkModel>> searchLandmarks(String q) async {
    final data = await _request('GET', '/api/v1/locations/search?q=${Uri.encodeComponent(q)}');
    final list = data['landmarks'] as List<dynamic>;
    return list.map((e) => LandmarkModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Map<String, dynamic>> reverseGeocode(double lat, double lng) =>
      _request('GET', '/api/v1/locations/reverse?lat=$lat&lng=$lng');

  Future<RoutePathModel> getRoadRoute({
    required double pickupLat,
    required double pickupLng,
    required double dropLat,
    required double dropLng,
  }) async {
    final data = await _request(
      'GET',
      '/api/v1/locations/route?pickupLat=$pickupLat&pickupLng=$pickupLng&dropLat=$dropLat&dropLng=$dropLng',
    );
    return RoutePathModel.fromJson(data);
  }

  Future<MapVectorFeaturesModel> getMapFeatures({
    required double minLat,
    required double minLng,
    required double maxLat,
    required double maxLng,
    required double zoom,
  }) async {
    final data = await _request(
      'GET',
      '/api/v1/map/features?minLat=$minLat&minLng=$minLng&maxLat=$maxLat&maxLng=$maxLng&zoom=${zoom.toStringAsFixed(1)}',
    );
    return MapVectorFeaturesModel.fromJson(data);
  }

  Future<List<NearbyVehicleModel>> getNearbyVehicles({
    required double lat,
    required double lng,
    int radiusM = 8000,
  }) async {
    final data = await _request(
      'GET',
      '/api/v1/providers/nearby?lat=$lat&lng=$lng&radiusM=$radiusM',
    );
    final list = data['vehicles'] as List<dynamic>;
    return list
        .map((e) => NearbyVehicleModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<FareQuoteModel>> getRideQuotes({
    String? pickupLandmarkId,
    String? dropLandmarkId,
    double? pickupLat,
    double? pickupLng,
    String? pickupLabel,
    double? dropLat,
    double? dropLng,
    String? dropLabel,
    double multiplier = 1.0,
  }) async {
    final body = <String, dynamic>{'multiplier': multiplier};
    if (pickupLat != null && pickupLng != null) {
      body['pickupLat'] = pickupLat;
      body['pickupLng'] = pickupLng;
      if (pickupLabel != null) body['pickupLabel'] = pickupLabel;
    } else if (pickupLandmarkId != null) {
      body['pickupLandmarkId'] = pickupLandmarkId;
    }
    if (dropLat != null && dropLng != null) {
      body['dropLat'] = dropLat;
      body['dropLng'] = dropLng;
      if (dropLabel != null) body['dropLabel'] = dropLabel;
    } else if (dropLandmarkId != null) {
      body['dropLandmarkId'] = dropLandmarkId;
    }
    final data = await _request('POST', '/api/v1/rides/quotes', body: body);
    final list = data['quotes'] as List<dynamic>;
    return list.map((e) => FareQuoteModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<RideModel> bookRide({required String quoteId, String pickupNote = ''}) async {
    final data = await _request(
      'POST',
      '/api/v1/rides',
      body: {'quoteId': quoteId, 'paymentMode': 'CASH', 'pickupNote': pickupNote},
      idempotencyKey: _uuid.v4(), // Prevents duplicate bookings on flaky networks
    );
    return RideModel.fromJson(data);
  }

  Future<RideModel?> getActiveRide() async {
    final data = await _request('GET', '/api/v1/rides/active');
    final r = data['activeRide'];
    return r == null ? null : RideModel.fromJson(r as Map<String, dynamic>);
  }

  Future<RideModel> cancelRide(String rideId) async {
    final data = await _request('POST', '/api/v1/rides/$rideId/cancel', body: {
      'reasonCode': 'USER_CANCELLED',
    });
    return RideModel.fromJson(data);
  }

  Future<void> logout() async {
    try {
      await _request('POST', '/api/v1/auth/logout');
    } catch (_) {}
    await clearToken();
  }

  Future<void> rateRide(String rideId, int stars, {List<String> tags = const []}) async {
    await _request('POST', '/api/v1/rides/$rideId/rate', body: {'stars': stars, 'tags': tags});
  }

  Future<Map<String, dynamic>> shareTrip(String bookingId) =>
      _request('POST', '/api/v1/safety/share-trip', body: {'bookingId': bookingId, 'ttlMinutes': 120});

  Future<Map<String, dynamic>> createSupportTicket({
    String? bookingId,
    required String subject,
    required String message,
    String category = 'GENERAL',
  }) =>
      _request('POST', '/api/v1/support/tickets', body: {
        if (bookingId != null) 'bookingId': bookingId,
        'category': category,
        'subject': subject,
        'message': message,
      });

  Future<List<RideModel>> getRideHistory() async {
    final data = await _request('GET', '/api/v1/rides');
    final list = data['rides'] as List<dynamic>? ?? const [];
    return list.map((e) => RideModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<UserProfileModel?> getMe() async {
    final data = await _request('GET', '/api/v1/me');
    final u = data['user'];
    if (u is Map<String, dynamic>) return UserProfileModel.fromJson(u);
    return null;
  }

  Future<UserProfileModel?> updateMe({
    String? fullName,
    String? preferredLocale,
  }) async {
    final body = <String, dynamic>{};
    if (fullName != null) body['fullName'] = fullName;
    if (preferredLocale != null) body['preferredLocale'] = preferredLocale;
    final data = await _request('PATCH', '/api/v1/me', body: body);
    final u = data['user'];
    if (u is Map<String, dynamic>) return UserProfileModel.fromJson(u);
    return null;
  }

  Future<List<SupportTicketModel>> getSupportTickets() async {
    final data = await _request('GET', '/api/v1/support/tickets');
    final list = data['tickets'] as List<dynamic>? ?? const [];
    return list
        .map((e) => SupportTicketModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<DataRequestModel>> getDataRequests() async {
    final data = await _request('GET', '/api/v1/me/data-requests');
    final list = data['requests'] as List<dynamic>? ?? const [];
    return list
        .map((e) => DataRequestModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> createDataRequest({
    required String requestType,
    String details = '',
  }) =>
      _request('POST', '/api/v1/me/data-requests', body: {
        'requestType': requestType,
        'details': details,
      });

  Future<List<Map<String, dynamic>>> getFoodOutlets() async {
    final data = await _request('GET', '/api/v1/food/outlets');
    final list = data['outlets'] as List<dynamic>? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  Future<List<FoodOutletModel>> getFoodOutletModels() async {
    final raw = await getFoodOutlets();
    return raw.map(FoodOutletModel.fromJson).toList();
  }

  Future<(FoodOutletModel, List<MenuItemModel>)> getFoodOutletMenu(String outletId) async {
    final data = await _request('GET', '/api/v1/food/outlets/$outletId/menu');
    final outlet = FoodOutletModel.fromJson(data['outlet'] as Map<String, dynamic>);
    final items = ((data['items'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MenuItemModel.fromJson)
        .toList();
    return (outlet, items);
  }

  Future<Map<String, dynamic>> getFoodQuote({
    required String outletId,
    required List<Map<String, dynamic>> items,
    required double deliveryLat,
    required double deliveryLng,
  }) =>
      _request('POST', '/api/v1/food/quotes', body: {
        'outletId': outletId,
        'items': items,
        'deliveryLat': deliveryLat,
        'deliveryLng': deliveryLng,
      });

  Future<FoodOrderModel> placeFoodOrder({
    required String outletId,
    required List<Map<String, dynamic>> items,
    required String deliveryLabel,
    required double deliveryLat,
    required double deliveryLng,
    String deliveryNote = '',
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/food/orders',
      body: {
        'outletId': outletId,
        'items': items,
        'deliveryLabel': deliveryLabel,
        'deliveryLat': deliveryLat,
        'deliveryLng': deliveryLng,
        'deliveryNote': deliveryNote,
        'paymentMode': 'CASH',
      },
      idempotencyKey: _uuid.v4(),
    );
    return FoodOrderModel.fromJson(data);
  }

  Future<List<FoodOrderModel>> getFoodOrders() async {
    final data = await _request('GET', '/api/v1/food/orders');
    final list = data['orders'] as List<dynamic>? ?? const [];
    return list.whereType<Map<String, dynamic>>().map(FoodOrderModel.fromJson).toList();
  }

  Future<FoodOrderModel> cancelFoodOrder(String orderId) async =>
      FoodOrderModel.fromJson(await _request('POST', '/api/v1/food/orders/$orderId/cancel'));

  Future<({List<FoodDeliveryOfferModel> offers, int upcomingPreparingCount})> getFoodOffers() async {
    final data = await _request('GET', '/api/v1/providers/food-offers');
    final offers = ((data['offers'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(FoodDeliveryOfferModel.fromJson)
        .toList();
    final upcoming = (data['upcomingPreparingCount'] as num?)?.toInt() ?? 0;
    return (offers: offers, upcomingPreparingCount: upcoming);
  }

  Future<FoodOrderModel> acceptFoodOffer(String offerId) async =>
      FoodOrderModel.fromJson(
        await _request('POST', '/api/v1/providers/food-offers/$offerId/accept', idempotencyKey: _uuid.v4()),
      );

  Future<void> declineFoodOffer(String offerId) async {
    await _request('POST', '/api/v1/providers/food-offers/$offerId/decline');
  }

  Future<FoodOrderModel?> getActiveFoodJob() async {
    final data = await _request('GET', '/api/v1/providers/food-jobs/active');
    final j = data['activeJob'];
    return j is Map<String, dynamic> ? FoodOrderModel.fromJson(j) : null;
  }

  Future<FoodOrderModel> pickupFoodJob(String orderId, String otp) async =>
      FoodOrderModel.fromJson(
        await _request('POST', '/api/v1/providers/food-jobs/$orderId/pickup', body: {'otp': otp}),
      );

  Future<FoodOrderModel> deliverFoodJob(String orderId) async =>
      FoodOrderModel.fromJson(
        await _request('POST', '/api/v1/providers/food-jobs/$orderId/deliver'),
      );

  Future<void> saveRecentDestination(LandmarkModel lm) async {
    final prefs = await SharedPreferences.getInstance();
    final existing = await loadRecentDestinations();
    final filtered = existing.where((e) => e.id != lm.id).toList();
    filtered.insert(0, lm);
    final trimmed = filtered.take(6).toList();
    final payload = trimmed
        .map((l) => {
              'id': l.id,
              'primaryName': l.primaryName,
              'nameMni': l.nameMni,
              'locality': l.locality,
              'pickupTip': l.pickupTip,
              'lat': l.lat,
              'lng': l.lng,
              if (l.category != null) 'category': l.category,
              if (l.source != null) 'source': l.source,
            })
        .toList();
    await prefs.setString('recent_destinations', jsonEncode(payload));
  }

  Future<List<LandmarkModel>> loadRecentDestinations() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('recent_destinations');
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => LandmarkModel.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> cacheBootstrap(Map<String, dynamic> boot) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cached_bootstrap', jsonEncode(boot));
  }

  Future<Map<String, dynamic>?> loadCachedBootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('cached_bootstrap');
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> cacheLandmarks(List<LandmarkModel> list) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = list
        .map((l) => {
              'id': l.id,
              'primaryName': l.primaryName,
              'nameMni': l.nameMni,
              'locality': l.locality,
              'pickupTip': l.pickupTip,
              'lat': l.lat,
              'lng': l.lng,
              if (l.category != null) 'category': l.category,
              if (l.source != null) 'source': l.source,
              if (l.altSpellings != null && l.altSpellings!.isNotEmpty)
                'altSpellings': l.altSpellings,
            })
        .toList();
    await prefs.setString('cached_landmarks', jsonEncode(payload));
  }

  Future<List<LandmarkModel>> loadCachedLandmarks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('cached_landmarks');
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => LandmarkModel.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  // ---- Provider / Driver calls ----
  Future<Map<String, dynamic>> getProviderStatus() =>
      _request('GET', '/api/v1/providers/me/status');

  Future<Map<String, dynamic>> registerProvider({
    required String fullName,
    required String vehicleCategory,
    required String plateNumber,
    required String vehicleModel,
    String providerType = 'DRIVER',
  }) =>
      _request('POST', '/api/v1/providers/onboarding/register', body: {
        'fullName': fullName,
        'vehicleCategory': vehicleCategory,
        'plateNumber': plateNumber,
        'vehicleModel': vehicleModel,
        'providerType': providerType,
      });

  Future<Map<String, dynamic>> setProviderDuty(bool isOnline) =>
      _request('POST', '/api/v1/providers/duty', body: {'isOnline': isOnline});

  Future<Map<String, dynamic>> getEarningsSummary() =>
      _request('GET', '/api/v1/providers/earnings/summary');

  Future<void> confirmCash(String rideId, int collectedPaise) async {
    await _request('POST', '/api/v1/providers/rides/$rideId/confirm-cash',
        body: {'collectedPaise': collectedPaise});
  }

  Future<void> sendLocation({required double lat, required double lng}) async {
    await _request('POST', '/api/v1/providers/location', body: {'lat': lat, 'lng': lng});
  }

  Future<List<DispatchOfferModel>> getOffers({String? providerId}) async {
    final q = providerId != null && providerId.isNotEmpty
        ? '?providerId=${Uri.encodeComponent(providerId)}'
        : '';
    final data = await _request('GET', '/api/v1/providers/offers$q');
    final list = data['offers'] as List<dynamic>;
    return list.map((e) => DispatchOfferModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> declineOffer(String offerId) async {
    await _request('POST', '/api/v1/providers/offers/$offerId/decline');
  }

  Future<RideModel> acceptOffer(String offerId) async {
    final data = await _request('POST', '/api/v1/providers/offers/$offerId/accept',
        idempotencyKey: _uuid.v4());
    return RideModel.fromJson(data);
  }

  Future<RideModel> markArrived(String rideId) async =>
      RideModel.fromJson(await _request('POST', '/api/v1/providers/rides/$rideId/arrived'));

  Future<RideModel> startTrip(String rideId, String otp) async =>
      RideModel.fromJson(await _request('POST', '/api/v1/providers/rides/$rideId/start',
          body: {'otp': otp}));

  Future<RideModel> completeTrip(String rideId) async =>
      RideModel.fromJson(await _request('POST', '/api/v1/providers/rides/$rideId/complete'));

  Future<List<Map<String, dynamic>>> getProviderDocuments() async {
    final data = await _request('GET', '/api/v1/providers/onboarding/documents');
    final list = data['documents'] as List<dynamic>? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>> submitProviderDocument({
    required String docType,
    required String storageKey,
    String? expiresAt,
  }) =>
      _request('POST', '/api/v1/providers/onboarding/documents', body: {
        'docType': docType,
        'storageKey': storageKey,
        if (expiresAt != null && expiresAt.isNotEmpty) 'expiresAt': expiresAt,
      });

  // ---- Merchant / Restaurant Portal calls ----
  Future<Map<String, dynamic>> merchantSignup({
    required String username,
    required String password,
    required String outletName,
    String cuisine = '',
    String addressText = '',
    String fssaiNumber = '',
    String openTime = '09:00',
    String closeTime = '21:30',
    int defaultPrepMinutes = 20,
  }) async {
    final data = await _request('POST', '/api/v1/merchant/signup', body: {
      'username': username,
      'password': password,
      'outletName': outletName,
      'cuisine': cuisine,
      'addressText': addressText,
      'fssaiNumber': fssaiNumber,
      'openTime': openTime,
      'closeTime': closeTime,
      'defaultPrepMinutes': defaultPrepMinutes,
    });
    await saveToken(data['accessToken'] as String);
    return data;
  }

  Future<List<Map<String, dynamic>>> getMerchantOutlets() async {
    final data = await _request('GET', '/api/v1/merchant/outlets');
    final list = data['outlets'] as List<dynamic>? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>> updateOutletStatus(
    String outletId, {
    bool? isOpen,
    String? openTime,
    String? closeTime,
    int? defaultPrepMinutes,
    int? packagingPaise,
  }) =>
      _request('PATCH', '/api/v1/merchant/outlets/$outletId/status', body: {
        if (isOpen != null) 'isOpen': isOpen,
        if (openTime != null) 'openTime': openTime,
        if (closeTime != null) 'closeTime': closeTime,
        if (defaultPrepMinutes != null) 'defaultPrepMinutes': defaultPrepMinutes,
        if (packagingPaise != null) 'packagingPaise': packagingPaise,
      });

  Future<(Map<String, dynamic>, List<MenuItemModel>)> getMerchantOutletMenu(String outletId) async {
    final data = await _request('GET', '/api/v1/merchant/outlets/$outletId/menu');
    final outlet = data['outlet'] as Map<String, dynamic>;
    final items = ((data['items'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MenuItemModel.fromJson)
        .toList();
    return (outlet, items);
  }

  Future<MenuItemModel> addMerchantMenuItem(
    String outletId, {
    required String name,
    required String category,
    required double priceRs,
    required int prepMinutes,
    String description = '',
    bool isVeg = false,
  }) async {
    final data = await _request('POST', '/api/v1/merchant/outlets/$outletId/items', body: {
      'name': name,
      'category': category,
      'priceRs': priceRs,
      'prepMinutes': prepMinutes,
      'description': description,
      'isVeg': isVeg,
    });
    return MenuItemModel.fromJson(data);
  }

  Future<Map<String, dynamic>> uploadMerchantMenuCsv(String outletId, String csvText) =>
      _request('POST', '/api/v1/merchant/outlets/$outletId/items/bulk', body: {'csv': csvText});

  Future<MenuItemModel> updateMerchantMenuItem(
    String outletId,
    String itemId, {
    bool? inStock,
    int? prepMinutes,
    int? pricePaise,
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/merchant/outlets/$outletId/items/$itemId/stock',
      body: {
        if (inStock != null) 'inStock': inStock,
        if (prepMinutes != null) 'prepMinutes': prepMinutes,
        if (pricePaise != null) 'pricePaise': pricePaise,
      },
    );
    return MenuItemModel.fromJson(data);
  }

  Future<void> deleteMerchantMenuItem(String outletId, String itemId) async {
    await _request('DELETE', '/api/v1/merchant/outlets/$outletId/items/$itemId');
  }

  Future<List<FoodOrderModel>> getMerchantOrders({String? outletId}) async {
    final q = (outletId != null && outletId.isNotEmpty) ? '?outletId=${Uri.encodeComponent(outletId)}' : '';
    final data = await _request('GET', '/api/v1/merchant/orders$q');
    final list = data['orders'] as List<dynamic>? ?? const [];
    return list.whereType<Map<String, dynamic>>().map(FoodOrderModel.fromJson).toList();
  }

  Future<FoodOrderModel> acceptMerchantOrder(String orderId, {required int prepMinutes}) async =>
      FoodOrderModel.fromJson(
        await _request('POST', '/api/v1/merchant/orders/$orderId/accept', body: {'prepMinutes': prepMinutes}),
      );

  Future<FoodOrderModel> rejectMerchantOrder(String orderId, {String reason = 'OUT_OF_STOCK'}) async =>
      FoodOrderModel.fromJson(
        await _request('POST', '/api/v1/merchant/orders/$orderId/reject', body: {'reason': reason}),
      );

  Future<FoodOrderModel> markMerchantOrderReady(String orderId) async =>
      FoodOrderModel.fromJson(
        await _request('POST', '/api/v1/merchant/orders/$orderId/ready'),
      );

  // ---- Parcel / Courier Delivery ----
  Future<({int distanceM, int availableDrivers, List<ParcelQuoteOption> quotes})> getParcelQuotes({
    required double pickupLat,
    required double pickupLng,
    required double dropLat,
    required double dropLng,
  }) async {
    final data = await _request('POST', '/api/v1/parcels/quotes', body: {
      'pickupLat': pickupLat,
      'pickupLng': pickupLng,
      'dropLat': dropLat,
      'dropLng': dropLng,
    });
    final list = (data['quotes'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ParcelQuoteOption.fromJson)
        .toList();
    return (
      distanceM: (data['distanceM'] as num?)?.toInt() ?? 0,
      availableDrivers: (data['availableDrivers'] as num?)?.toInt() ?? 0,
      quotes: list,
    );
  }

  Future<ParcelOrderModel> createParcelOrder({
    required String pickupLabel,
    required double pickupLat,
    required double pickupLng,
    String senderName = '',
    String senderPhone = '',
    String pickupNote = '',
    required String dropLabel,
    required double dropLat,
    required double dropLng,
    required String recipientName,
    required String recipientPhone,
    String dropNote = '',
    required String packageSize,
    String packageDesc = '',
    double weightKg = 1.0,
    String paymentMode = 'CASH',
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/parcels/orders',
      idempotencyKey: 'pcl-${DateTime.now().microsecondsSinceEpoch}',
      body: {
        'pickupLabel': pickupLabel,
        'pickupLat': pickupLat,
        'pickupLng': pickupLng,
        'senderName': senderName,
        'senderPhone': senderPhone,
        'pickupNote': pickupNote,
        'dropLabel': dropLabel,
        'dropLat': dropLat,
        'dropLng': dropLng,
        'recipientName': recipientName,
        'recipientPhone': recipientPhone,
        'dropNote': dropNote,
        'packageSize': packageSize,
        'packageDesc': packageDesc,
        'weightKg': weightKg,
        'paymentMode': paymentMode,
      },
    );
    return ParcelOrderModel.fromJson(data);
  }

  Future<List<ParcelOrderModel>> getParcelOrders() async {
    final data = await _request('GET', '/api/v1/parcels/orders');
    final list = data['orders'] as List<dynamic>? ?? const [];
    return list.whereType<Map<String, dynamic>>().map(ParcelOrderModel.fromJson).toList();
  }

  Future<ParcelOrderModel> cancelParcelOrder(String orderId) async =>
      ParcelOrderModel.fromJson(
        await _request('POST', '/api/v1/parcels/orders/$orderId/cancel'),
      );

  Future<List<ParcelDeliveryOfferModel>> getParcelOffers() async {
    final data = await _request('GET', '/api/v1/providers/parcel-offers');
    final list = data['offers'] as List<dynamic>? ?? const [];
    return list.whereType<Map<String, dynamic>>().map(ParcelDeliveryOfferModel.fromJson).toList();
  }

  Future<ParcelOrderModel> acceptParcelOffer(String offerId) async =>
      ParcelOrderModel.fromJson(
        await _request('POST', '/api/v1/providers/parcel-offers/$offerId/accept'),
      );

  Future<void> declineParcelOffer(String offerId) async {
    await _request('POST', '/api/v1/providers/parcel-offers/$offerId/decline');
  }

  Future<ParcelOrderModel?> getActiveParcelJob() async {
    final data = await _request('GET', '/api/v1/providers/parcel-jobs/active');
    final raw = data['activeJob'] as Map<String, dynamic>?;
    return raw == null ? null : ParcelOrderModel.fromJson(raw);
  }

  Future<ParcelOrderModel> pickupParcelJob(String orderId, String otp) async =>
      ParcelOrderModel.fromJson(
        await _request('POST', '/api/v1/providers/parcel-jobs/$orderId/pickup', body: {'otp': otp}),
      );

  Future<ParcelOrderModel> deliverParcelJob(String orderId, String otp) async =>
      ParcelOrderModel.fromJson(
        await _request('POST', '/api/v1/providers/parcel-jobs/$orderId/deliver', body: {'otp': otp}),
      );
}
