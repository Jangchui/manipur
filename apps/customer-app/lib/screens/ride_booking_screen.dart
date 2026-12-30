import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';
import '../drop_pin_screen.dart';

/// Data snapshot passed from the home shell into the live map-based Ride Booking screen.
class RideBookingViewData {
  final bool offline;
  final bool zonePaused;
  final String pauseMsg;
  final bool locatingPickup;
  final bool pickupIsCurrentLocation;
  final List<LandmarkModel> landmarks;
  final LandmarkModel? pickup;
  final LandmarkModel? drop;
  final PinnedLocation? pickupPin;
  final PinnedLocation? dropPin;
  final String mapPinMode;
  final bool isCenterPinActive;
  final int mapFocusVersion;
  final double? mapFocusLat;
  final double? mapFocusLng;
  final List<FareQuoteModel> quotes;
  final bool quotesEmpty;
  final bool quotesLoading;
  final bool bookingLoading;
  final List<NearbyVehicleModel> nearbyVehicles;
  final RideModel? activeRide;
  final String? error;
  final String? infoMsg;

  const RideBookingViewData({
    required this.offline,
    required this.zonePaused,
    required this.pauseMsg,
    required this.locatingPickup,
    required this.pickupIsCurrentLocation,
    required this.landmarks,
    required this.pickup,
    required this.drop,
    required this.pickupPin,
    required this.dropPin,
    required this.mapPinMode,
    required this.isCenterPinActive,
    required this.mapFocusVersion,
    required this.mapFocusLat,
    required this.mapFocusLng,
    required this.quotes,
    required this.quotesEmpty,
    required this.quotesLoading,
    required this.bookingLoading,
    required this.nearbyVehicles,
    required this.activeRide,
    required this.error,
    required this.infoMsg,
  });
}

/// Full-screen map-first Ride Booking experience with an elegant draggable bottom sheet.
/// Keeps controls minimal so the map stays unobstructed.
class RideBookingScreen extends StatelessWidget {
  final Listenable stateListenable;
  final RideBookingViewData Function() readState;
  final ManipurApiClient api;
  final ManipurStrings strings;
  final VoidCallback onUseCurrentLocation;
  final VoidCallback onOpenDropSearch;
  final void Function(bool isPickup) onOpenPinPicker;
  final void Function(String mode) onPinModeChanged;
  final void Function(double lat, double lng) onCenterLocationChanged;
  final VoidCallback onClearPickupPin;
  final VoidCallback onClearDrop;
  final VoidCallback onFetchQuotes;
  final void Function(FareQuoteModel quote) onBook;
  final VoidCallback onCancelRide;
  final VoidCallback onShareTrip;
  final VoidCallback onOpenSupport;
  final void Function(String message) onVehicleInfo;

  const RideBookingScreen({
    super.key,
    required this.stateListenable,
    required this.readState,
    required this.api,
    required this.strings,
    required this.onUseCurrentLocation,
    required this.onOpenDropSearch,
    required this.onOpenPinPicker,
    required this.onPinModeChanged,
    required this.onCenterLocationChanged,
    required this.onClearPickupPin,
    required this.onClearDrop,
    required this.onFetchQuotes,
    required this.onBook,
    required this.onCancelRide,
    required this.onShareTrip,
    required this.onOpenSupport,
    required this.onVehicleInfo,
  });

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

  String _pickupLabel(RideBookingViewData d) {
    if (d.pickupPin != null) return d.pickupPin!.label;
    if (d.pickup != null) return d.pickup!.displayName(strings.isMeitei);
    if (d.locatingPickup) return 'Detecting current location…';
    return 'Set pickup location';
  }

  String _dropLabel(RideBookingViewData d) {
    if (d.dropPin != null) return d.dropPin!.label;
    if (d.drop != null) return d.drop!.displayName(strings.isMeitei);
    return 'Where are you going?';
  }

  @override
  Widget build(BuildContext context) {
    final s = strings;
    return Scaffold(
      body: AnimatedBuilder(
        animation: stateListenable,
        builder: (context, _) {
          final d = readState();
          final hasDrop = d.dropPin != null || d.drop != null;
          final mapHeight = MediaQuery.of(context).size.height * 0.56;

          return Stack(
            children: [
              // Map canvas (fills upper viewport cleanly behind the draggable sheet)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: mapHeight.clamp(300.0, 560.0),
                child: LiveMapCard(
                  height: mapHeight.clamp(300.0, 560.0),
                  pickupLat: d.activeRide?.pickupLat ?? d.pickupPin?.lat ?? d.pickup?.lat,
                  pickupLng: d.activeRide?.pickupLng ?? d.pickupPin?.lng ?? d.pickup?.lng,
                  dropLat: d.activeRide?.dropLat ?? d.dropPin?.lat ?? d.drop?.lat,
                  dropLng: d.activeRide?.dropLng ?? d.dropPin?.lng ?? d.drop?.lng,
                  driverLat: (d.activeRide?.driver?['lat'] as num?)?.toDouble(),
                  driverLng: (d.activeRide?.driver?['lng'] as num?)?.toDouble(),
                  landmarks: d.landmarks,
                  nearbyVehicles: d.activeRide == null ? d.nearbyVehicles : const [],
                  onVehicleTap: d.activeRide == null
                      ? (v) {
                          final km = (v.distanceM / 1000).toStringAsFixed(1);
                          onVehicleInfo('${v.shortLabel} available • $km km (~${v.etaMin} min)');
                        }
                      : null,
                  badgeText: d.activeRide != null ? 'Live Ride' : null,
                  showModeSwitcher: d.activeRide == null,
                  activePinMode: d.isCenterPinActive ? d.mapPinMode : null,
                  onPinModeChanged: d.activeRide == null ? onPinModeChanged : null,
                  centerPinMode: d.isCenterPinActive,
                  onCenterLocationChanged: d.isCenterPinActive ? onCenterLocationChanged : null,
                  actionLabel: d.activeRide == null ? 'Full Map' : null,
                  onActionTap: d.activeRide == null
                      ? () => onOpenPinPicker(d.mapPinMode == 'pickup')
                      : null,
                  focusVersion: d.mapFocusVersion,
                  focusLat: d.mapFocusLat,
                  focusLng: d.mapFocusLng,
                  apiClient: api,
                  userAgentPackageName: 'com.manipur.superapp.customer',
                ),
              ),

              // Minimal floating top controls
              Positioned(
                top: MediaQuery.of(context).padding.top + 10,
                left: 14,
                right: 14,
                child: Row(
                  children: [
                    _FloatingCircleBtn(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    if (d.activeRide == null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: ManipurTheme.floatingShadow(),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: d.nearbyVehicles.isNotEmpty
                                    ? const Color(0xFF16A34A)
                                    : ManipurTheme.muted,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              d.nearbyVehicles.isEmpty
                                  ? 'No vehicles nearby'
                                  : '${d.nearbyVehicles.length} online nearby',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: ManipurTheme.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(width: 8),
                    _FloatingCircleBtn(
                      icon: Icons.support_agent_rounded,
                      tooltip: 'Support',
                      onTap: onOpenSupport,
                    ),
                  ],
                ),
              ),

              // Elegant Draggable Bottom Sheet
              DraggableScrollableSheet(
                initialChildSize: d.activeRide != null ? 0.56 : (d.quotes.isNotEmpty ? 0.58 : 0.50),
                minChildSize: 0.30,
                maxChildSize: 0.88,
                snap: true,
                snapSizes: const [0.30, 0.50, 0.84],
                builder: (context, scrollCtrl) {
                  return Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                      boxShadow: [
                        BoxShadow(color: Color(0x1F0F172A), blurRadius: 24, offset: Offset(0, -6)),
                      ],
                    ),
                    child: ListView(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: ManipurTheme.borderStrong,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        ConnectionBanner(
                          isOffline: d.offline,
                          isZonePaused: d.zonePaused,
                          message: d.zonePaused ? '${s.zonePausedTitle}: ${d.pauseMsg}' : s.offlineBanner,
                        ),
                        if (d.offline || d.zonePaused) const SizedBox(height: 12),

                        if (d.infoMsg != null) ...[
                          AppBannerNotice.success(d.infoMsg!),
                          const SizedBox(height: 12),
                        ],

                        if (d.error != null) ...[
                          AppErrorState(message: d.error!),
                          const SizedBox(height: 12),
                        ],

                        if (d.activeRide != null)
                          _buildActiveRideSheet(context, d.activeRide!, s)
                        else
                          _buildBookingSheet(d, s, hasDrop),
                      ],
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBookingSheet(RideBookingViewData d, ManipurStrings s, bool hasDrop) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Plan your ride',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
              ),
            ),
            TextButton.icon(
              onPressed: d.locatingPickup ? null : onUseCurrentLocation,
              icon: d.locatingPickup
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded, size: 16),
              label: const Text('GPS', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
              style: TextButton.styleFrom(
                foregroundColor: ManipurTheme.okGreen,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Pickup row
        _LocationRow(
          dotColor: const Color(0xFF16A34A),
          isSquare: false,
          caption: d.pickupIsCurrentLocation ? '${s.pickup} • GPS' : s.pickup,
          value: _pickupLabel(d),
          hasValue: d.pickupPin != null || d.pickup != null,
          onTap: () => onOpenPinPicker(true),
          onClear: d.pickupPin != null ? onClearPickupPin : null,
          trailingIcon: Icons.edit_location_alt_outlined,
        ),
        const SizedBox(height: 10),

        // Drop row (prominent search trigger)
        _LocationRow(
          dotColor: ManipurTheme.primaryBlue,
          isSquare: true,
          caption: s.destination,
          value: _dropLabel(d),
          hasValue: hasDrop,
          highlighted: !hasDrop,
          onTap: onOpenDropSearch,
          onClear: hasDrop ? onClearDrop : null,
          trailingIcon: Icons.search_rounded,
        ),
        const SizedBox(height: 14),

        ManipurTheme.gradientButton(
          label: s.getQuotes,
          icon: Icons.directions_car_rounded,
          loading: d.quotesLoading,
          onPressed: (d.offline || d.zonePaused) ? null : onFetchQuotes,
        ),
        const SizedBox(height: 16),

        if (d.quotesLoading)
          const SkeletonCardList(count: 2)
        else if (d.quotes.isNotEmpty) ...[
          const SectionHeader(title: 'Available rides now'),
          const SizedBox(height: 10),
          ...d.quotes.map((q) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: ManipurTheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ManipurTheme.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: ManipurTheme.rideBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(_vehicleIcon(q.vehicleCategory), color: ManipurTheme.primaryBlue, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.isMeitei ? q.labelMni : q.label,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: ManipurTheme.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${(q.distanceM / 1000).toStringAsFixed(1)} km • ~${q.etaMin} min'
                            '${q.availableCount > 0 ? ' • ${q.availableCount} online' : ''} • incl. GST',
                            style: const TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatInrCompact(q.totalPaise),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: ManipurTheme.ink),
                        ),
                        const SizedBox(height: 6),
                        Material(
                          color: ManipurTheme.primaryBlue,
                          borderRadius: BorderRadius.circular(10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: d.bookingLoading ? null : () => onBook(q),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              child: d.bookingLoading
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : Text(
                                      s.bookCash,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              )),
        ] else if (d.quotesEmpty)
          const AppEmptyState(
            icon: Icons.directions_car_outlined,
            title: 'No rides available right now',
            message: 'All drivers are currently offline or on a trip. Please try again in a few minutes.',
          ),
      ],
    );
  }

  int _rideStepIndex(String status) {
    switch (status) {
      case 'OFFERING':
        return 0;
      case 'ASSIGNED':
        return 1;
      case 'DRIVER_ARRIVED':
      case 'ARRIVED':
        return 2;
      case 'TRIP_STARTED':
        return 3;
      default:
        return 0;
    }
  }

  Future<void> _confirmCancelRide(BuildContext context, RideModel ride) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel ride?'),
        content: Text('Are you sure you want to cancel ${ride.bookingCode}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep ride')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ManipurTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel ride'),
          ),
        ],
      ),
    );
    if (yes == true) onCancelRide();
  }

  Widget _buildActiveRideSheet(BuildContext context, RideModel ride, ManipurStrings s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                ride.bookingCode,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
              ),
            ),
            StatusChip(
              label: ride.status.replaceAll('_', ' '),
              foreground: ManipurTheme.primaryBlue,
              background: ManipurTheme.rideBg,
            ),
          ],
        ),
        const SizedBox(height: 12),
        OrderStepTracker(
          steps: const ['Finding', 'Assigned', 'Arrived', 'On trip'],
          activeIndex: _rideStepIndex(ride.status),
        ),
        const SizedBox(height: 14),

        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: ManipurTheme.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: ManipurTheme.routeTimeline(
            pickup: ride.pickupLabel,
            drop: ride.dropLabel,
          ),
        ),
        const SizedBox(height: 14),

        if (ride.rideOtp.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            decoration: BoxDecoration(
              color: ManipurTheme.rideBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ManipurTheme.infoBorder),
            ),
            child: Column(
              children: [
                Text(
                  s.rideOtp,
                  style: const TextStyle(fontSize: 12, color: ManipurTheme.inkSecondary, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  ride.rideOtp,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 7,
                    color: ManipurTheme.primaryBlue,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),

        if (ride.driver != null) ...[
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ManipurTheme.border),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  backgroundColor: ManipurTheme.rideBg,
                  child: Icon(Icons.person_rounded, color: ManipurTheme.primaryBlue),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${ride.driver!['full_name'] ?? 'Driver'}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: ManipurTheme.ink),
                      ),
                      Text(
                        '${ride.driver!['plate_number'] ?? ''}'
                        '${ride.driver!['vehicle_model'] != null ? ' • ${ride.driver!['vehicle_model']}' : ''}',
                        style: const TextStyle(color: ManipurTheme.muted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                if (ride.driver!['rating_avg'] != null)
                  StatusChip(
                    label: '${ride.driver!['rating_avg']} ★',
                    foreground: ManipurTheme.amber,
                    background: ManipurTheme.amberBg,
                    dense: true,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Fare (${ride.paymentMode})',
              style: const TextStyle(fontSize: 13.5, color: ManipurTheme.muted),
            ),
            Text(
              formatInr(ride.finalFarePaise),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
            ),
          ],
        ),
        const SizedBox(height: 16),

        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onShareTrip,
                icon: const Icon(Icons.share_rounded, size: 17),
                label: const Text('Share trip'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: ManipurTheme.danger,
                  side: const BorderSide(color: ManipurTheme.dangerBorder),
                ),
                onPressed: () => _confirmCancelRide(context, ride),
                icon: const Icon(Icons.close_rounded, size: 17),
                label: Text(s.cancelRide),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _FloatingCircleBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _FloatingCircleBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.96),
      shape: const CircleBorder(),
      elevation: 0,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: ManipurTheme.floatingShadow(),
            ),
            child: Icon(icon, color: ManipurTheme.ink, size: 21),
          ),
        ),
      ),
    );
  }
}

class _LocationRow extends StatelessWidget {
  final Color dotColor;
  final bool isSquare;
  final String caption;
  final String value;
  final bool hasValue;
  final bool highlighted;
  final IconData trailingIcon;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const _LocationRow({
    required this.dotColor,
    required this.isSquare,
    required this.caption,
    required this.value,
    required this.hasValue,
    this.highlighted = false,
    required this.trailingIcon,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlighted ? ManipurTheme.rideBg : ManipurTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlighted ? ManipurTheme.primaryBlue : ManipurTheme.border,
              width: highlighted ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: isSquare ? BoxShape.rectangle : BoxShape.circle,
                  borderRadius: isSquare ? BorderRadius.circular(2.5) : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      caption,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: highlighted ? ManipurTheme.primaryBlue : ManipurTheme.muted,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: hasValue ? FontWeight.w700 : FontWeight.w600,
                        color: hasValue ? ManipurTheme.ink : ManipurTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (onClear != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.close_rounded, size: 17, color: ManipurTheme.muted),
                  onPressed: onClear,
                )
              else
                Icon(
                  trailingIcon,
                  size: 19,
                  color: highlighted ? ManipurTheme.primaryBlue : ManipurTheme.muted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
