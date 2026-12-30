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
  final int availableCount;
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
    this.availableCount = 0,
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
      availableCount: (j['availableCount'] as num?)?.toInt() ?? 0,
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
  final int? distanceM;
  final String? paymentStatus;
  final String? createdAt;
  final String? cancelReasonCode;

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
    this.distanceM,
    this.paymentStatus,
    this.createdAt,
    this.cancelReasonCode,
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
        distanceM: (j['distanceM'] as num?)?.toInt(),
        paymentStatus: j['paymentStatus'] as String?,
        createdAt: j['createdAt'] as String?,
        cancelReasonCode: j['cancelReasonCode'] as String?,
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

class MapPolygonFeature {
  final String layer;
  final String kind;
  final List<LatLng> points;

  const MapPolygonFeature({
    required this.layer,
    required this.kind,
    required this.points,
  });
}

class MapLineFeature {
  final String layer;
  final String kind;
  final List<LatLng> points;

  const MapLineFeature({
    required this.layer,
    required this.kind,
    required this.points,
  });
}

class MapLabelFeature {
  final String name;
  final String kind;
  final double lat;
  final double lng;
  final int priority;

  const MapLabelFeature({
    required this.name,
    required this.kind,
    required this.lat,
    required this.lng,
    this.priority = 50,
  });
}

class MapVectorFeaturesModel {
  final bool available;
  final String source;
  final double zoom;
  final List<MapPolygonFeature> polygons;
  final List<MapLineFeature> lines;
  final List<MapLabelFeature> labels;

  const MapVectorFeaturesModel({
    required this.available,
    required this.source,
    required this.zoom,
    required this.polygons,
    required this.lines,
    required this.labels,
  });

  factory MapVectorFeaturesModel.fromJson(Map<String, dynamic> j) {
    List<LatLng> parsePts(dynamic raw) {
      if (raw is! List) return const [];
      final out = <LatLng>[];
      for (final p in raw) {
        if (p is List && p.length >= 2) {
          final lat = (p[0] as num?)?.toDouble();
          final lng = (p[1] as num?)?.toDouble();
          if (lat != null && lng != null) out.add(LatLng(lat, lng));
        }
      }
      return out;
    }

    final polys = <MapPolygonFeature>[];
    for (final e in (j['polygons'] as List<dynamic>? ?? const [])) {
      if (e is Map<String, dynamic>) {
        final pts = parsePts(e['p']);
        if (pts.length >= 3) {
          polys.add(MapPolygonFeature(
            layer: (e['l'] ?? '') as String,
            kind: (e['k'] ?? '') as String,
            points: pts,
          ));
        }
      }
    }

    final lines = <MapLineFeature>[];
    for (final e in (j['lines'] as List<dynamic>? ?? const [])) {
      if (e is Map<String, dynamic>) {
        final pts = parsePts(e['p']);
        if (pts.length >= 2) {
          lines.add(MapLineFeature(
            layer: (e['l'] ?? '') as String,
            kind: (e['k'] ?? '') as String,
            points: pts,
          ));
        }
      }
    }

    final labels = <MapLabelFeature>[];
    for (final e in (j['labels'] as List<dynamic>? ?? const [])) {
      if (e is Map<String, dynamic>) {
        final lat = (e['lat'] as num?)?.toDouble();
        final lng = (e['lng'] as num?)?.toDouble();
        final name = (e['n'] ?? '') as String;
        if (lat != null && lng != null && name.isNotEmpty) {
          labels.add(MapLabelFeature(
            name: name,
            kind: (e['k'] ?? '') as String,
            lat: lat,
            lng: lng,
            priority: (e['p'] as num?)?.toInt() ?? 50,
          ));
        }
      }
    }

    return MapVectorFeaturesModel(
      available: (j['available'] as bool?) ?? false,
      source: (j['source'] ?? 'gpkg') as String,
      zoom: (j['zoom'] as num?)?.toDouble() ?? 13.5,
      polygons: polys,
      lines: lines,
      labels: labels,
    );
  }
}

class UserProfileModel {
  final String id;
  final String? fullName;
  final String? phoneE164;
  final String? role;
  final String preferredLocale;
  final bool isAdultDeclared;

  const UserProfileModel({
    required this.id,
    this.fullName,
    this.phoneE164,
    this.role,
    this.preferredLocale = 'en',
    this.isAdultDeclared = true,
  });

  factory UserProfileModel.fromJson(Map<String, dynamic> j) => UserProfileModel(
        id: (j['id'] ?? '') as String,
        fullName: j['full_name'] as String?,
        phoneE164: j['phone_e164'] as String?,
        role: j['role'] as String?,
        preferredLocale: (j['preferred_locale'] ?? 'en') as String,
        isAdultDeclared: (j['is_adult_declared'] ?? 1) == 1 || j['is_adult_declared'] == true,
      );

  String get displayName {
    final name = (fullName ?? '').trim();
    if (name.isNotEmpty) return name;
    final phone = (phoneE164 ?? '').trim();
    if (phone.isNotEmpty) return phone;
    return 'Rider';
  }

  String get firstName {
    final parts = displayName.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    return parts.isNotEmpty ? parts.first : displayName;
  }
}

class SupportTicketModel {
  final String id;
  final String? bookingId;
  final String category;
  final String subject;
  final String message;
  final String status;
  final String? createdAt;

  const SupportTicketModel({
    required this.id,
    this.bookingId,
    required this.category,
    required this.subject,
    required this.message,
    required this.status,
    this.createdAt,
  });

  factory SupportTicketModel.fromJson(Map<String, dynamic> j) => SupportTicketModel(
        id: (j['id'] ?? '') as String,
        bookingId: j['booking_id'] as String?,
        category: (j['category'] ?? 'GENERAL') as String,
        subject: (j['subject'] ?? '') as String,
        message: (j['message'] ?? '') as String,
        status: (j['status'] ?? 'OPEN') as String,
        createdAt: j['created_at'] as String?,
      );
}

class DataRequestModel {
  final String id;
  final String requestType;
  final String details;
  final String status;
  final String? createdAt;

  const DataRequestModel({
    required this.id,
    required this.requestType,
    required this.details,
    required this.status,
    this.createdAt,
  });

  factory DataRequestModel.fromJson(Map<String, dynamic> j) => DataRequestModel(
        id: (j['id'] ?? '') as String,
        requestType: (j['request_type'] ?? '') as String,
        details: (j['details'] ?? '') as String,
        status: (j['status'] ?? 'SUBMITTED') as String,
        createdAt: j['created_at'] as String?,
      );
}

class FoodOutletModel {
  final String id;
  final String name;
  final String cuisine;
  final String description;
  final String addressText;
  final double lat;
  final double lng;
  final bool isOpen;
  final String openTime;
  final String closeTime;
  final int defaultPrepMinutes;
  final int packagingPaise;
  final int inStockItemCount;

  const FoodOutletModel({
    required this.id,
    required this.name,
    required this.cuisine,
    required this.description,
    required this.addressText,
    required this.lat,
    required this.lng,
    required this.isOpen,
    this.openTime = '09:00',
    this.closeTime = '21:30',
    required this.defaultPrepMinutes,
    required this.packagingPaise,
    required this.inStockItemCount,
  });

  factory FoodOutletModel.fromJson(Map<String, dynamic> j) => FoodOutletModel(
        id: (j['id'] ?? '') as String,
        name: (j['name'] ?? 'Restaurant') as String,
        cuisine: (j['cuisine'] ?? '') as String,
        description: (j['description'] ?? '') as String,
        addressText: (j['addressText'] ?? '') as String,
        lat: (j['lat'] as num?)?.toDouble() ?? 24.8074,
        lng: (j['lng'] as num?)?.toDouble() ?? 93.9410,
        isOpen: (j['isOpen'] as bool?) ?? true,
        openTime: (j['openTime'] ?? '09:00') as String,
        closeTime: (j['closeTime'] ?? '21:30') as String,
        defaultPrepMinutes: (j['defaultPrepMinutes'] as num?)?.toInt() ?? 20,
        packagingPaise: (j['packagingPaise'] as num?)?.toInt() ?? 0,
        inStockItemCount: (j['inStockItemCount'] as num?)?.toInt() ?? 0,
      );
}

class MenuItemModel {
  final String id;
  final String outletId;
  final String category;
  final String name;
  final String description;
  final int pricePaise;
  final bool isVeg;
  final bool inStock;
  final int prepMinutes;

  const MenuItemModel({
    required this.id,
    required this.outletId,
    required this.category,
    required this.name,
    required this.description,
    required this.pricePaise,
    required this.isVeg,
    required this.inStock,
    required this.prepMinutes,
  });

  factory MenuItemModel.fromJson(Map<String, dynamic> j) => MenuItemModel(
        id: (j['id'] ?? '') as String,
        outletId: (j['outletId'] ?? '') as String,
        category: (j['category'] ?? 'Main Course') as String,
        name: (j['name'] ?? '') as String,
        description: (j['description'] ?? '') as String,
        pricePaise: (j['pricePaise'] as num?)?.toInt() ?? 0,
        isVeg: (j['isVeg'] as bool?) ?? false,
        inStock: (j['inStock'] as bool?) ?? true,
        prepMinutes: (j['prepMinutes'] as num?)?.toInt() ?? 15,
      );
}

class FoodOrderModel {
  final String id;
  final String orderCode;
  final String outletId;
  final String outletName;
  final String outletAddress;
  final double outletLat;
  final double outletLng;
  final String status;
  final String deliveryLabel;
  final double deliveryLat;
  final double deliveryLng;
  final String paymentMode;
  final int subtotalPaise;
  final int packagingPaise;
  final int deliveryFeePaise;
  final int gstPaise;
  final int totalPaise;
  final int driverEarningsPaise;
  final int estimatedPrepMin;
  final int? confirmedPrepMin;
  final String? promisedPrepAt;
  final String? dispatchAfterAt;
  final String pickupOtp;
  final String rejectReason;
  final List<Map<String, dynamic>> items;
  final Map<String, dynamic>? driver;
  final String? createdAt;

  const FoodOrderModel({
    required this.id,
    required this.orderCode,
    required this.outletId,
    required this.outletName,
    required this.outletAddress,
    required this.outletLat,
    required this.outletLng,
    required this.status,
    required this.deliveryLabel,
    required this.deliveryLat,
    required this.deliveryLng,
    required this.paymentMode,
    required this.subtotalPaise,
    required this.packagingPaise,
    required this.deliveryFeePaise,
    required this.gstPaise,
    required this.totalPaise,
    required this.driverEarningsPaise,
    required this.estimatedPrepMin,
    this.confirmedPrepMin,
    this.promisedPrepAt,
    this.dispatchAfterAt,
    required this.pickupOtp,
    required this.rejectReason,
    required this.items,
    this.driver,
    this.createdAt,
  });

  factory FoodOrderModel.fromJson(Map<String, dynamic> j) => FoodOrderModel(
        id: (j['id'] ?? '') as String,
        orderCode: (j['orderCode'] ?? '') as String,
        outletId: (j['outletId'] ?? '') as String,
        outletName: (j['outletName'] ?? 'Restaurant') as String,
        outletAddress: (j['outletAddress'] ?? '') as String,
        outletLat: (j['outletLat'] as num?)?.toDouble() ?? 24.8074,
        outletLng: (j['outletLng'] as num?)?.toDouble() ?? 93.9410,
        status: (j['status'] ?? 'PLACED') as String,
        deliveryLabel: (j['deliveryLabel'] ?? '') as String,
        deliveryLat: (j['deliveryLat'] as num?)?.toDouble() ?? 24.8074,
        deliveryLng: (j['deliveryLng'] as num?)?.toDouble() ?? 93.9410,
        paymentMode: (j['paymentMode'] ?? 'CASH') as String,
        subtotalPaise: (j['subtotalPaise'] as num?)?.toInt() ?? 0,
        packagingPaise: (j['packagingPaise'] as num?)?.toInt() ?? 0,
        deliveryFeePaise: (j['deliveryFeePaise'] as num?)?.toInt() ?? 0,
        gstPaise: (j['gstPaise'] as num?)?.toInt() ?? 0,
        totalPaise: (j['totalPaise'] as num?)?.toInt() ?? 0,
        driverEarningsPaise: (j['driverEarningsPaise'] as num?)?.toInt() ?? 0,
        estimatedPrepMin: (j['estimatedPrepMin'] as num?)?.toInt() ?? 20,
        confirmedPrepMin: (j['confirmedPrepMin'] as num?)?.toInt(),
        promisedPrepAt: j['promisedPrepAt'] as String?,
        dispatchAfterAt: j['dispatchAfterAt'] as String?,
        pickupOtp: (j['pickupOtp'] ?? '') as String,
        rejectReason: (j['rejectReason'] ?? '') as String,
        items: ((j['items'] as List<dynamic>?) ?? const []).whereType<Map<String, dynamic>>().toList(),
        driver: j['driver'] as Map<String, dynamic>?,
        createdAt: j['createdAt'] as String?,
      );
}

class FoodDeliveryOfferModel {
  final String id;
  final String foodOrderId;
  final String orderCode;
  final String outletName;
  final String outletAddress;
  final double outletLat;
  final double outletLng;
  final String deliveryLabel;
  final double deliveryLat;
  final double deliveryLng;
  final int offeredEarningsPaise;
  final int totalPaise;
  final String paymentMode;
  final String orderStatus;
  final String? promisedPrepAt;
  final String? expiresAt;

  const FoodDeliveryOfferModel({
    required this.id,
    required this.foodOrderId,
    required this.orderCode,
    required this.outletName,
    required this.outletAddress,
    required this.outletLat,
    required this.outletLng,
    required this.deliveryLabel,
    required this.deliveryLat,
    required this.deliveryLng,
    required this.offeredEarningsPaise,
    required this.totalPaise,
    required this.paymentMode,
    required this.orderStatus,
    this.promisedPrepAt,
    this.expiresAt,
  });

  factory FoodDeliveryOfferModel.fromJson(Map<String, dynamic> j) => FoodDeliveryOfferModel(
        id: (j['id'] ?? '') as String,
        foodOrderId: (j['foodOrderId'] ?? '') as String,
        orderCode: (j['orderCode'] ?? '') as String,
        outletName: (j['outletName'] ?? 'Restaurant') as String,
        outletAddress: (j['outletAddress'] ?? '') as String,
        outletLat: (j['outletLat'] as num?)?.toDouble() ?? 24.8074,
        outletLng: (j['outletLng'] as num?)?.toDouble() ?? 93.9410,
        deliveryLabel: (j['deliveryLabel'] ?? '') as String,
        deliveryLat: (j['deliveryLat'] as num?)?.toDouble() ?? 24.8074,
        deliveryLng: (j['deliveryLng'] as num?)?.toDouble() ?? 93.9410,
        offeredEarningsPaise: (j['offeredEarningsPaise'] as num?)?.toInt() ?? 0,
        totalPaise: (j['totalPaise'] as num?)?.toInt() ?? 0,
        paymentMode: (j['paymentMode'] ?? 'CASH') as String,
        orderStatus: (j['orderStatus'] ?? 'OFFERING_DRIVER') as String,
        promisedPrepAt: j['promisedPrepAt'] as String?,
        expiresAt: j['expiresAt'] as String?,
      );
}

class ParcelQuoteOption {
  final String packageSize;
  final String label;
  final String weightHint;
  final double maxWeightKg;
  final int distanceM;
  final int basePaise;
  final int distancePaise;
  final int subtotalPaise;
  final int gstPaise;
  final int commissionPaise;
  final int driverEarningsPaise;
  final int totalPaise;
  final int estimatedMinutes;

  const ParcelQuoteOption({
    required this.packageSize,
    required this.label,
    required this.weightHint,
    required this.maxWeightKg,
    required this.distanceM,
    required this.basePaise,
    required this.distancePaise,
    required this.subtotalPaise,
    required this.gstPaise,
    required this.commissionPaise,
    required this.driverEarningsPaise,
    required this.totalPaise,
    required this.estimatedMinutes,
  });

  factory ParcelQuoteOption.fromJson(Map<String, dynamic> j) => ParcelQuoteOption(
        packageSize: (j['packageSize'] ?? 'SMALL') as String,
        label: (j['label'] ?? 'Small Packet') as String,
        weightHint: (j['weightHint'] ?? '') as String,
        maxWeightKg: (j['maxWeightKg'] as num?)?.toDouble() ?? 2.0,
        distanceM: (j['distanceM'] as num?)?.toInt() ?? 1000,
        basePaise: (j['basePaise'] as num?)?.toInt() ?? 0,
        distancePaise: (j['distancePaise'] as num?)?.toInt() ?? 0,
        subtotalPaise: (j['subtotalPaise'] as num?)?.toInt() ?? 0,
        gstPaise: (j['gstPaise'] as num?)?.toInt() ?? 0,
        commissionPaise: (j['commissionPaise'] as num?)?.toInt() ?? 0,
        driverEarningsPaise: (j['driverEarningsPaise'] as num?)?.toInt() ?? 0,
        totalPaise: (j['totalPaise'] as num?)?.toInt() ?? 0,
        estimatedMinutes: (j['estimatedMinutes'] as num?)?.toInt() ?? 20,
      );
}

class ParcelOrderModel {
  final String id;
  final String orderCode;
  final String status;
  final String pickupLabel;
  final double pickupLat;
  final double pickupLng;
  final String senderName;
  final String senderPhone;
  final String pickupNote;
  final String dropLabel;
  final double dropLat;
  final double dropLng;
  final String recipientName;
  final String recipientPhone;
  final String dropNote;
  final String packageSize;
  final String packageDesc;
  final double weightKg;
  final int distanceM;
  final String paymentMode;
  final int subtotalPaise;
  final int gstPaise;
  final int totalPaise;
  final int driverEarningsPaise;
  final String pickupOtp;
  final String deliveryOtp;
  final Map<String, dynamic>? driver;
  final String? createdAt;

  const ParcelOrderModel({
    required this.id,
    required this.orderCode,
    required this.status,
    required this.pickupLabel,
    required this.pickupLat,
    required this.pickupLng,
    required this.senderName,
    required this.senderPhone,
    required this.pickupNote,
    required this.dropLabel,
    required this.dropLat,
    required this.dropLng,
    required this.recipientName,
    required this.recipientPhone,
    required this.dropNote,
    required this.packageSize,
    required this.packageDesc,
    required this.weightKg,
    required this.distanceM,
    required this.paymentMode,
    required this.subtotalPaise,
    required this.gstPaise,
    required this.totalPaise,
    required this.driverEarningsPaise,
    required this.pickupOtp,
    required this.deliveryOtp,
    this.driver,
    this.createdAt,
  });

  factory ParcelOrderModel.fromJson(Map<String, dynamic> j) => ParcelOrderModel(
        id: (j['id'] ?? '') as String,
        orderCode: (j['orderCode'] ?? '') as String,
        status: (j['status'] ?? 'REQUESTED') as String,
        pickupLabel: (j['pickupLabel'] ?? '') as String,
        pickupLat: (j['pickupLat'] as num?)?.toDouble() ?? 24.8074,
        pickupLng: (j['pickupLng'] as num?)?.toDouble() ?? 93.9410,
        senderName: (j['senderName'] ?? '') as String,
        senderPhone: (j['senderPhone'] ?? '') as String,
        pickupNote: (j['pickupNote'] ?? '') as String,
        dropLabel: (j['dropLabel'] ?? '') as String,
        dropLat: (j['dropLat'] as num?)?.toDouble() ?? 24.8039,
        dropLng: (j['dropLng'] as num?)?.toDouble() ?? 93.9377,
        recipientName: (j['recipientName'] ?? '') as String,
        recipientPhone: (j['recipientPhone'] ?? '') as String,
        dropNote: (j['dropNote'] ?? '') as String,
        packageSize: (j['packageSize'] ?? 'SMALL') as String,
        packageDesc: (j['packageDesc'] ?? '') as String,
        weightKg: (j['weightKg'] as num?)?.toDouble() ?? 1.0,
        distanceM: (j['distanceM'] as num?)?.toInt() ?? 0,
        paymentMode: (j['paymentMode'] ?? 'CASH') as String,
        subtotalPaise: (j['subtotalPaise'] as num?)?.toInt() ?? 0,
        gstPaise: (j['gstPaise'] as num?)?.toInt() ?? 0,
        totalPaise: (j['totalPaise'] as num?)?.toInt() ?? 0,
        driverEarningsPaise: (j['driverEarningsPaise'] as num?)?.toInt() ?? 0,
        pickupOtp: (j['pickupOtp'] ?? '') as String,
        deliveryOtp: (j['deliveryOtp'] ?? '') as String,
        driver: j['driver'] as Map<String, dynamic>?,
        createdAt: j['createdAt'] as String?,
      );
}

class ParcelDeliveryOfferModel {
  final String id;
  final String parcelOrderId;
  final String orderCode;
  final String pickupLabel;
  final double pickupLat;
  final double pickupLng;
  final String dropLabel;
  final double dropLat;
  final double dropLng;
  final String packageSize;
  final String packageDesc;
  final double weightKg;
  final int distanceM;
  final String senderName;
  final String recipientName;
  final int offeredEarningsPaise;
  final int totalPaise;
  final String paymentMode;
  final String orderStatus;
  final String? expiresAt;

  const ParcelDeliveryOfferModel({
    required this.id,
    required this.parcelOrderId,
    required this.orderCode,
    required this.pickupLabel,
    required this.pickupLat,
    required this.pickupLng,
    required this.dropLabel,
    required this.dropLat,
    required this.dropLng,
    required this.packageSize,
    required this.packageDesc,
    required this.weightKg,
    required this.distanceM,
    required this.senderName,
    required this.recipientName,
    required this.offeredEarningsPaise,
    required this.totalPaise,
    required this.paymentMode,
    required this.orderStatus,
    this.expiresAt,
  });

  factory ParcelDeliveryOfferModel.fromJson(Map<String, dynamic> j) => ParcelDeliveryOfferModel(
        id: (j['id'] ?? '') as String,
        parcelOrderId: (j['parcelOrderId'] ?? '') as String,
        orderCode: (j['orderCode'] ?? '') as String,
        pickupLabel: (j['pickupLabel'] ?? '') as String,
        pickupLat: (j['pickupLat'] as num?)?.toDouble() ?? 24.8074,
        pickupLng: (j['pickupLng'] as num?)?.toDouble() ?? 93.9410,
        dropLabel: (j['dropLabel'] ?? '') as String,
        dropLat: (j['dropLat'] as num?)?.toDouble() ?? 24.8039,
        dropLng: (j['dropLng'] as num?)?.toDouble() ?? 93.9377,
        packageSize: (j['packageSize'] ?? 'SMALL') as String,
        packageDesc: (j['packageDesc'] ?? '') as String,
        weightKg: (j['weightKg'] as num?)?.toDouble() ?? 1.0,
        distanceM: (j['distanceM'] as num?)?.toInt() ?? 0,
        senderName: (j['senderName'] ?? '') as String,
        recipientName: (j['recipientName'] ?? '') as String,
        offeredEarningsPaise: (j['offeredEarningsPaise'] as num?)?.toInt() ?? 0,
        totalPaise: (j['totalPaise'] as num?)?.toInt() ?? 0,
        paymentMode: (j['paymentMode'] ?? 'CASH') as String,
        orderStatus: (j['orderStatus'] ?? 'OFFERING_DRIVER') as String,
        expiresAt: j['expiresAt'] as String?,
      );
}
