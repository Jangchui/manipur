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
  final String baseUrl;
  final _uuid = const Uuid();
  String? _token;

  ManipurApiClient({this.baseUrl = AppConfig.apiBaseUrl});

  String? get token => _token;

  Future<void> loadSavedToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('auth_token');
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
  }) =>
      _request('POST', '/api/v1/support/tickets', body: {
        if (bookingId != null) 'bookingId': bookingId,
        'subject': subject,
        'message': message,
      });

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
  }) =>
      _request('POST', '/api/v1/providers/onboarding/register', body: {
        'fullName': fullName,
        'vehicleCategory': vehicleCategory,
        'plateNumber': plateNumber,
        'vehicleModel': vehicleModel,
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
}
