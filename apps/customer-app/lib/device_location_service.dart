import 'package:flutter/services.dart';

class DeviceLocationFix {
  final double lat;
  final double lng;
  final double? accuracyM;

  const DeviceLocationFix({
    required this.lat,
    required this.lng,
    this.accuracyM,
  });
}

class DeviceLocationException implements Exception {
  final String code;
  final String message;

  const DeviceLocationException(this.code, this.message);

  @override
  String toString() => message;
}

/// Fetches the device's current GPS coordinates via the native platform channel
/// (`com.manipur.superapp/location`) on Android without extra plugin bloat.
class DeviceLocationService {
  static const _channel = MethodChannel('com.manipur.superapp/location');

  static Future<DeviceLocationFix> getCurrentLocation() async {
    try {
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('getCurrentLocation')
          .timeout(const Duration(seconds: 15));
      if (raw == null || raw['lat'] == null || raw['lng'] == null) {
        throw const DeviceLocationException(
          'UNAVAILABLE',
          'Could not determine current location.',
        );
      }
      return DeviceLocationFix(
        lat: (raw['lat'] as num).toDouble(),
        lng: (raw['lng'] as num).toDouble(),
        accuracyM: (raw['accuracyM'] as num?)?.toDouble(),
      );
    } on MissingPluginException {
      throw const DeviceLocationException(
        'UNSUPPORTED',
        'Current location GPS is unavailable on this device. Tap the map or drop a pin to set pickup.',
      );
    } on PlatformException catch (e) {
      throw DeviceLocationException(
        e.code,
        e.message ?? 'Could not determine current location.',
      );
    } catch (e) {
      if (e is DeviceLocationException) rethrow;
      throw const DeviceLocationException(
        'TIMEOUT',
        'Timed out getting current location. Try again or pick on the map.',
      );
    }
  }
}
