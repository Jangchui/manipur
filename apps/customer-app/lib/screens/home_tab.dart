import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

/// All-in-one super-app Home tab for Manipur.
/// Clean hierarchy: greeting + location → prominent search → active ride (if any) →
/// 4 core services → nearby live vehicles → frequent places → recent → info & support.
class HomeTab extends StatelessWidget {
  final ManipurStrings strings;
  final UserProfileModel? profile;
  final String currentLocationLabel;
  final bool locatingPickup;
  final bool offline;
  final bool foodEnabled;
  final bool parcelEnabled;
  final String helpline;
  final RideModel? activeRide;
  final List<NearbyVehicleModel> nearbyVehicles;
  final List<FoodOutletModel> foodOutlets;
  final List<LandmarkModel> landmarks;
  final List<LandmarkModel> recentDestinations;
  final List<RideModel> rideHistory;
  final VoidCallback onToggleLocale;
  final VoidCallback onOpenProfile;
  final VoidCallback onSelectLocation;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenRideBooking;
  final VoidCallback onOpenFood;
  final VoidCallback onOpenParcel;
  final VoidCallback onOpenAllServices;
  final VoidCallback onOpenBookings;
  final VoidCallback onOpenSupport;
  final void Function(LandmarkModel landmark) onQuickDestination;
  final void Function(RideModel ride) onRebookRide;

  const HomeTab({
    super.key,
    required this.strings,
    required this.profile,
    required this.currentLocationLabel,
    required this.locatingPickup,
    required this.offline,
    required this.foodEnabled,
    required this.parcelEnabled,
    required this.helpline,
    required this.activeRide,
    required this.nearbyVehicles,
    this.foodOutlets = const [],
    required this.landmarks,
    required this.recentDestinations,
    required this.rideHistory,
    required this.onToggleLocale,
    required this.onOpenProfile,
    required this.onSelectLocation,
    required this.onOpenSearch,
    required this.onOpenRideBooking,
    required this.onOpenFood,
    required this.onOpenParcel,
    required this.onOpenAllServices,
    required this.onOpenBookings,
    required this.onOpenSupport,
    required this.onQuickDestination,
    required this.onRebookRide,
  });

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  List<LandmarkModel> _frequentLandmarks() {
    if (landmarks.isEmpty) return const [];
    // Prefer iconic Manipur destinations when present in the loaded directory
    const preferredKeywords = [
      'airport',
      'ima keithel',
      'kangla',
      'rims',
      'isbt',
      'paona',
      'singjamei',
    ];
    final picked = <LandmarkModel>[];
    for (final kw in preferredKeywords) {
      for (final lm in landmarks) {
        if (picked.length >= 6) break;
        final n = lm.primaryName.toLowerCase();
        if (n.contains(kw) && !picked.any((e) => e.id == lm.id)) {
          picked.add(lm);
          break;
        }
      }
    }
    if (picked.length < 4) {
      for (final lm in landmarks) {
        if (picked.length >= 4) break;
        if (!picked.any((e) => e.id == lm.id)) picked.add(lm);
      }
    }
    return picked;
  }

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final name = profile?.firstName ?? 'there';
    final frequent = _frequentLandmarks();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        ManipurTheme.pageFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Personalized header + current location selector
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ManipurTheme.brandLogo(size: 42, padding: 3, shadow: false),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_greeting()}, $name',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: ManipurTheme.ink,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: onSelectLocation,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  locatingPickup
                                      ? Icons.my_location_rounded
                                      : Icons.location_on_rounded,
                                  size: 15,
                                  color: ManipurTheme.primaryBlue,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    locatingPickup
                                        ? 'Locating you in Imphal…'
                                        : currentLocationLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: ManipurTheme.inkSecondary,
                                    ),
                                  ),
                                ),
                                const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 17,
                                  color: ManipurTheme.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onToggleLocale,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: ManipurTheme.border),
                      ),
                      child: Text(
                        s.isMeitei ? 'EN' : 'ꯃꯩꯇꯩ',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: ManipurTheme.ink,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onOpenProfile,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: ManipurTheme.rideBg,
                        shape: BoxShape.circle,
                        border: Border.all(color: ManipurTheme.border),
                      ),
                      child: Center(
                        child: Text(
                          (profile?.firstName.isNotEmpty ?? false)
                              ? profile!.firstName[0].toUpperCase()
                              : 'R',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: ManipurTheme.primaryBlue,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Prominent unified search bar
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: onOpenSearch,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: ManipurTheme.border),
                      boxShadow: ManipurTheme.softShadow(),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: const BoxDecoration(
                            color: ManipurTheme.rideBg,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.search_rounded,
                            color: ManipurTheme.primaryBlue,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            s.searchPrompt,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: ManipurTheme.muted,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: ManipurTheme.moreBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.map_outlined, size: 13, color: ManipurTheme.inkSecondary),
                              SizedBox(width: 4),
                              Text(
                                'Map',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: ManipurTheme.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Active ride resume banner (when a ride is in progress)
              if (activeRide != null) ...[
                Material(
                  color: ManipurTheme.navy,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: onOpenRideBooking,
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: ManipurTheme.headerGradient,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: ManipurTheme.softShadow(),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.directions_car_rounded, color: Colors.white, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      activeRide!.bookingCode,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        activeRide!.status.replaceAll('_', ' '),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${activeRide!.pickupLabel} → ${activeRide!.dropLabel}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.85),
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 15),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
              ],

              // Live services (only shows services currently enabled on the server)
              SectionHeader(
                title: 'Services',
                actionLabel: 'See all',
                onAction: onOpenAllServices,
              ),
              const SizedBox(height: 10),
              ServiceCardTile(
                icon: Icons.directions_car_rounded,
                title: s.rideBooking,
                subtitle: nearbyVehicles.isNotEmpty
                    ? '${nearbyVehicles.length} online nearby • Autos, e-rickshaws & cabs'
                    : 'Autos, e-rickshaws & cabs',
                accentColor: ManipurTheme.rideColor,
                accentBg: ManipurTheme.rideBg,
                badgeLabel: 'LIVE',
                badgeFg: ManipurTheme.okGreen,
                badgeBg: ManipurTheme.okBg,
                onTap: onOpenRideBooking,
              ),
              if (foodEnabled || parcelEnabled) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (foodEnabled)
                      Expanded(
                        child: ServiceCardTile(
                          icon: Icons.restaurant_rounded,
                          title: s.foodDelivery,
                          subtitle: 'Local eateries & menus',
                          accentColor: ManipurTheme.foodColor,
                          accentBg: ManipurTheme.foodBg,
                          badgeLabel: 'LIVE',
                          badgeFg: ManipurTheme.okGreen,
                          badgeBg: ManipurTheme.okBg,
                          onTap: onOpenFood,
                        ),
                      ),
                    if (foodEnabled && parcelEnabled) const SizedBox(width: 12),
                    if (parcelEnabled)
                      Expanded(
                        child: ServiceCardTile(
                          icon: Icons.local_shipping_rounded,
                          title: s.parcelDelivery,
                          subtitle: 'Send parcels across town',
                          accentColor: ManipurTheme.parcelColor,
                          accentBg: ManipurTheme.parcelBg,
                          badgeLabel: 'LIVE',
                          badgeFg: ManipurTheme.okGreen,
                          badgeBg: ManipurTheme.okBg,
                          onTap: onOpenParcel,
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),

              // Live nearby availability strip
              if (!offline || nearbyVehicles.isNotEmpty)
                _LiveNearbyStrip(
                  vehicles: nearbyVehicles,
                  onTap: onOpenRideBooking,
                ),
              const SizedBox(height: 20),

              // Frequently used destinations
              if (frequent.isNotEmpty) ...[
                const SectionHeader(title: 'Popular in Imphal'),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: frequent.map((lm) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => onQuickDestination(lm),
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 168),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: ManipurTheme.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.place_rounded, size: 17, color: ManipurTheme.primaryBlue),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      lm.displayName(s.isMeitei),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: ManipurTheme.ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Live Food Discovery (only real LIVE/APPROVED outlets from backend)
              if (foodEnabled && foodOutlets.isNotEmpty) ...[
                SectionHeader(
                  title: 'Order food nearby',
                  actionLabel: 'Browse all',
                  onAction: onOpenFood,
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: foodOutlets.take(5).map((o) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: SurfaceCard(
                          padding: EdgeInsets.zero,
                          radius: ManipurTheme.radiusMd,
                          child: InkWell(
                            onTap: onOpenFood,
                            child: Container(
                              width: 215,
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: ManipurTheme.foodBg,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Icon(Icons.restaurant_menu_rounded, color: ManipurTheme.foodColor, size: 22),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          o.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${o.openTime}–${o.closeTime} • ~${o.defaultPrepMinutes}m',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Recent searches or recent rides
              if (recentDestinations.isNotEmpty) ...[
                const SectionHeader(title: 'Recent places'),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: ManipurTheme.border),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: List.generate(
                        recentDestinations.take(3).length,
                        (i) {
                          final lm = recentDestinations[i];
                          final isLast = i == recentDestinations.take(3).length - 1;
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.history_rounded, color: ManipurTheme.muted, size: 20),
                                title: Text(
                                  lm.displayName(s.isMeitei),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: ManipurTheme.ink),
                                ),
                                subtitle: lm.locality.isNotEmpty
                                    ? Text(
                                        lm.locality,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
                                      )
                                    : null,
                                trailing: const Icon(Icons.chevron_right_rounded, size: 18, color: ManipurTheme.muted),
                                onTap: () => onQuickDestination(lm),
                              ),
                              if (!isLast) const Divider(height: 1, indent: 52),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ] else if (rideHistory.isNotEmpty) ...[
                SectionHeader(
                  title: 'Recent trips',
                  actionLabel: 'View all',
                  onAction: onOpenBookings,
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: ManipurTheme.border),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: List.generate(
                        rideHistory.take(2).length,
                        (i) {
                          final r = rideHistory[i];
                          final isLast = i == rideHistory.take(2).length - 1;
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                dense: true,
                                leading: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: ManipurTheme.rideBg,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.directions_car_rounded, color: ManipurTheme.rideColor, size: 18),
                                ),
                                title: Text(
                                  r.dropLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: ManipurTheme.ink),
                                ),
                                subtitle: Text(
                                  'From ${r.pickupLabel}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
                                ),
                                trailing: Text(
                                  formatInrCompact(r.finalFarePaise),
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                                ),
                                onTap: () => onRebookRide(r),
                              ),
                              if (!isLast) const Divider(height: 1, indent: 56),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Honest local platform highlight (no fabricated promo codes)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0F6FF),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFDBEAFE)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.verified_user_outlined, color: ManipurTheme.primaryBlue, size: 22),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Transparent fares in ₹',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Every ride shows upfront fare estimates incl. GST — only live available vehicles appear when booking.',
                            style: TextStyle(fontSize: 12, color: ManipurTheme.inkSecondary, height: 1.35),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Quick customer support bar
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: onOpenSupport,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: ManipurTheme.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: ManipurTheme.moreBg,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(Icons.support_agent_rounded, color: ManipurTheme.inkSecondary, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Need help with a trip?',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: ManipurTheme.ink),
                              ),
                              Text(
                                '${helpline.isNotEmpty ? 'Helpline: $helpline • ' : ''}Emergency: ${AppConfig.emergencyNumber}',
                                style: const TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, color: ManipurTheme.muted, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LiveNearbyStrip extends StatelessWidget {
  final List<NearbyVehicleModel> vehicles;
  final VoidCallback onTap;

  const _LiveNearbyStrip({required this.vehicles, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    final minEta = <String, int>{};
    for (final v in vehicles) {
      counts[v.vehicleCategory] = (counts[v.vehicleCategory] ?? 0) + 1;
      final prev = minEta[v.vehicleCategory];
      if (prev == null || v.etaMin < prev) minEta[v.vehicleCategory] = v.etaMin;
    }

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ManipurTheme.border),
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
                    'No vehicles online nearby right now',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ManipurTheme.muted),
                  ),
                )
              else ...[
                Text(
                  '${vehicles.length} nearby',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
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
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(nearbyVehicleIcon(cat), size: 13, color: color),
                              const SizedBox(width: 4),
                              Text(
                                '$count $label • ${eta}m',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
              const Icon(Icons.chevron_right_rounded, size: 18, color: ManipurTheme.muted),
            ],
          ),
        ),
      ),
    );
  }
}
