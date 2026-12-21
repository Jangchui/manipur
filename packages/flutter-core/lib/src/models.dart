import 'package:latlong2/latlong.dart';

class LandmarkModel {
  final String id;
  final String primaryName;
  final String nameMni;
  final String locality;
  final String pickupTip;
  final double lat;
  final double lng;
  final String? category;
  final String? source;
  final List<String>? altSpellings;

  LandmarkModel({
    required this.id,
    required this.primaryName,
    required this.nameMni,
    required this.locality,
    required this.pickupTip,
    required this.lat,
    required this.lng,
    this.category,
    this.source,
    this.altSpellings,
  });

  factory LandmarkModel.fromJson(Map<String, dynamic> j) {
    final rawAlts = j['altSpellings'];
    List<String>? alts;
    if (rawAlts is List) {
      alts = rawAlts.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    return LandmarkModel(
      id: j['id'] as String,
      primaryName: j['primaryName'] as String,
      nameMni: (j['nameMni'] ?? j['primaryName']) as String,
      locality: (j['locality'] ?? '') as String,
      pickupTip: (j['pickupTip'] ?? '') as String,
      lat: (j['lat'] as num).toDouble(),
      lng: (j['lng'] as num).toDouble(),
      category: j['category'] as String?,
      source: j['source'] as String?,
      altSpellings: alts,
    );
  }

  String displayName(bool isMeitei) => isMeitei ? '$nameMni — $primaryName' : primaryName;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is LandmarkModel && other.id == id);

  @override
  int get hashCode => id.hashCode;
}

class FareQuoteModel {
  final String quoteId;
  final String vehicleCategory;
  final String label;
  final String labelMni;
  final int distanceM;
  final int etaMin;
  final int totalPaise;
  final int subtotalPaise;
  final int gstPaise;
  final int driverNetPaise;
  final double multiplier;

  FareQuoteModel({
    required this.quoteId,
    required this.vehicleCategory,
    required this.label,
    required this.labelMni,
    required this.distanceM,
    required this.etaMin,
    required this.totalPaise,
    required this.subtotalPaise,
    required this.gstPaise,
    required this.driverNetPaise,
    required this.multiplier,
  });

  factory FareQuoteModel.fromJson(Map<String, dynamic> j) {
    final bd = j['breakdown'] as Map<String, dynamic>;
    return FareQuoteModel(
      quoteId: j['quoteId'] as String,
      vehicleCategory: j['vehicleCategory'] as String,
      label: j['label'] as String,
      labelMni: (j['labelMni'] ?? j['label']) as String,
      distanceM: (j['distanceM'] as num).toInt(),
      etaMin: (j['etaMin'] as num).toInt(),
      totalPaise: (j['totalPaise'] as num).toInt(),
      subtotalPaise: (bd['subtotalPaise'] as num).toInt(),
      gstPaise: (bd['gst9_5Paise'] as num).toInt(),
      driverNetPaise: (bd['driverNetPaise'] as num).toInt(),
      multiplier: (bd['multiplierApplied'] as num).toDouble(),
    );
  }
}

class RideModel {
  final String id;
  final String bookingCode;
  final String status;
  final String vehicleCategory;
  final String pickupLabel;
  final String dropLabel;
  final double? pickupLat;
  final double? pickupLng;
  final double? dropLat;
  final double? dropLng;
  final String rideOtp;
  final String paymentMode;
  final int finalFarePaise;
  final Map<String, dynamic>? driver;

  RideModel({
    required this.id,
    required this.bookingCode,
    required this.status,
    required this.vehicleCategory,
    required this.pickupLabel,
    required this.dropLabel,
    this.pickupLat,
    this.pickupLng,
    this.dropLat,
    this.dropLng,
    required this.rideOtp,
    required this.paymentMode,
    required this.finalFarePaise,
    this.driver,
  });

  factory RideModel.fromJson(Map<String, dynamic> j) => RideModel(
        id: j['id'] as String,
        bookingCode: j['bookingCode'] as String,
        status: j['status'] as String,
        vehicleCategory: j['vehicleCategory'] as String,
        pickupLabel: j['pickupLabel'] as String,
        dropLabel: j['dropLabel'] as String,
        pickupLat: (j['pickupLat'] as num?)?.toDouble(),
        pickupLng: (j['pickupLng'] as num?)?.toDouble(),
        dropLat: (j['dropLat'] as num?)?.toDouble(),
        dropLng: (j['dropLng'] as num?)?.toDouble(),
        rideOtp: (j['rideOtp'] ?? '') as String,
        paymentMode: j['paymentMode'] as String,
        finalFarePaise: (j['finalFarePaise'] as num).toInt(),
        driver: j['driver'] as Map<String, dynamic>?,
      );
}

class DispatchOfferModel {
  final String id;
  final String bookingId;
  final String bookingCode;
  final String pickupLabel;
  final String dropLabel;
  final double? pickupLat;
  final double? pickupLng;
  final double? dropLat;
  final double? dropLng;
  final String vehicleCategory;
  final String providerName;
  final String plateNumber;
  final int offeredEarningsPaise;

  DispatchOfferModel({
    required this.id,
    required this.bookingId,
    required this.bookingCode,
    required this.pickupLabel,
    required this.dropLabel,
    this.pickupLat,
    this.pickupLng,
    this.dropLat,
    this.dropLng,
    required this.vehicleCategory,
    required this.providerName,
    required this.plateNumber,
    required this.offeredEarningsPaise,
  });

  factory DispatchOfferModel.fromJson(Map<String, dynamic> j) => DispatchOfferModel(
        id: j['id'] as String,
        bookingId: j['booking_id'] as String,
        bookingCode: j['booking_code'] as String,
        pickupLabel: j['pickup_label'] as String,
        dropLabel: j['drop_label'] as String,
        pickupLat: (j['pickup_lat'] as num?)?.toDouble(),
        pickupLng: (j['pickup_lng'] as num?)?.toDouble(),
        dropLat: (j['drop_lat'] as num?)?.toDouble(),
        dropLng: (j['drop_lng'] as num?)?.toDouble(),
        vehicleCategory: j['vehicle_category'] as String,
        providerName: (j['provider_name'] ?? 'Driver') as String,
        plateNumber: (j['plate_number'] ?? '') as String,
        offeredEarningsPaise: (j['offered_earnings_paise'] as num).toInt(),
      );
}

class NearbyVehicleModel {
  final String id;
  final String vehicleCategory;
  final double lat;
  final double lng;
  final int distanceM;
  final int etaMin;
  final String? lastLocationAt;

  const NearbyVehicleModel({
    required this.id,
    required this.vehicleCategory,
    required this.lat,
    required this.lng,
    required this.distanceM,
    required this.etaMin,
    this.lastLocationAt,
  });

  factory NearbyVehicleModel.fromJson(Map<String, dynamic> j) => NearbyVehicleModel(
        id: j['id'] as String,
        vehicleCategory: (j['vehicleCategory'] ?? 'AUTO') as String,
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        distanceM: (j['distanceM'] as num?)?.toInt() ?? 0,
        etaMin: (j['etaMin'] as num?)?.toInt() ?? 1,
        lastLocationAt: j['lastLocationAt'] as String?,
      );

  String get shortLabel {
    switch (vehicleCategory) {
      case 'AUTO':
        return 'Auto';
      case 'E_RICKSHAW':
        return 'E-Rickshaw';
      case 'HATCHBACK':
        return 'Hatchback';
      case 'SEDAN':
        return 'Sedan';
      case 'BIKE':
        return 'Bike';
      default:
        return vehicleCategory;
    }
  }
}

class RoutePathModel {
  final List<LatLng> points;
  final int distanceM;
  final int durationS;
  final int etaMin;
  final int straightDistanceM;
  final int alternativesConsidered;
  final String provider;
  final String selection;
  final bool isRoadRoute;

  const RoutePathModel({
    required this.points,
    required this.distanceM,
    required this.durationS,
    required this.etaMin,
    required this.straightDistanceM,
    this.alternativesConsidered = 1,
    required this.provider,
    this.selection = 'shortest_distance',
    required this.isRoadRoute,
  });

  factory RoutePathModel.fromJson(Map<String, dynamic> j) {
    final rawPts = (j['points'] as List<dynamic>? ?? const []);
    final pts = <LatLng>[];
    for (final p in rawPts) {
      if (p is List && p.length >= 2) {
        final lat = (p[0] as num?)?.toDouble();
        final lng = (p[1] as num?)?.toDouble();
        if (lat != null && lng != null) {
          pts.add(LatLng(lat, lng));
        }
      }
    }
    return RoutePathModel(
      points: pts,
      distanceM: (j['distanceM'] as num?)?.toInt() ?? 0,
      durationS: (j['durationS'] as num?)?.toInt() ?? 0,
      etaMin: (j['etaMin'] as num?)?.toInt() ?? 1,
      straightDistanceM: (j['straightDistanceM'] as num?)?.toInt() ?? 0,
      alternativesConsidered: (j['alternativesConsidered'] as num?)?.toInt() ?? 1,
      provider: (j['provider'] ?? 'fallback') as String,
      selection: (j['selection'] ?? 'shortest_distance') as String,
      isRoadRoute: (j['isRoadRoute'] as bool?) ?? false,
    );
  }
}
