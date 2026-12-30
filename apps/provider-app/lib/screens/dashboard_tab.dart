import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

/// Shared helper to style verification status chips consistently across provider screens.
(Color, Color, String) providerVerificationStyle(String status) {
  switch (status.toUpperCase()) {
    case 'APPROVED':
      return (ManipurTheme.okGreen, ManipurTheme.okBg, 'Approved');
    case 'REJECTED':
    case 'SUSPENDED':
      return (ManipurTheme.danger, ManipurTheme.dangerBg, status.toUpperCase());
    case 'PENDING':
      return (ManipurTheme.amber, ManipurTheme.amberBg, 'Pending review');
    default:
      return (ManipurTheme.inkSecondary, ManipurTheme.moreBg, status);
  }
}

/// Primary Driver / Partner dashboard focused on one-handed outdoor clarity:
/// greeting + verification pill → big ONLINE/OFFLINE toggle → today's snapshot →
/// cash confirmation / active trip action card → live GeoPackage map → top offer preview.
class ProviderDashboardTab extends StatelessWidget {
  final ManipurApiClient api;
  final ManipurStrings strings;
  final Map<String, dynamic>? provider;
  final bool isOnline;
  final bool offline;
  final bool busyDuty;
  final double? driverLat;
  final double? driverLng;
  final List<LandmarkModel> landmarks;
  final List<DispatchOfferModel> offers;
  final List<FoodDeliveryOfferModel> foodOffers;
  final List<ParcelDeliveryOfferModel> parcelOffers;
  final RideModel? activeTrip;
  final FoodOrderModel? activeFoodJob;
  final ParcelOrderModel? activeParcelJob;
  final TextEditingController foodOtpCtrl;
  final TextEditingController? parcelOtpCtrl;
  final RideModel? pendingCashTrip;
  final Map<String, dynamic>? earnings;
  final TextEditingController otpCtrl;
  final String? statusMsg;
  final bool isErrorMsg;
  final VoidCallback onToggleLocale;
  final VoidCallback onToggleDuty;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenRequests;
  final VoidCallback onOpenEarnings;
  final VoidCallback onOpenCoordsDialog;
  final void Function(double lat, double lng) onUpdateDriverPin;
  final void Function(DispatchOfferModel offer) onAcceptOffer;
  final void Function(DispatchOfferModel offer) onDeclineOffer;
  final void Function(FoodDeliveryOfferModel offer) onAcceptFoodOffer;
  final void Function(FoodDeliveryOfferModel offer) onDeclineFoodOffer;
  final void Function(ParcelDeliveryOfferModel offer)? onAcceptParcelOffer;
  final void Function(ParcelDeliveryOfferModel offer)? onDeclineParcelOffer;
  final VoidCallback? onPickupParcel;
  final VoidCallback? onDeliverParcel;
  final VoidCallback onPickupFood;
  final VoidCallback onDeliverFood;
  final VoidCallback onMarkArrived;
  final VoidCallback onStartTrip;
  final VoidCallback onCompleteTrip;
  final VoidCallback onConfirmCash;

  const ProviderDashboardTab({
    super.key,
    required this.api,
    required this.strings,
    required this.provider,
    required this.isOnline,
    required this.offline,
    required this.busyDuty,
    required this.driverLat,
    required this.driverLng,
    required this.landmarks,
    required this.offers,
    this.foodOffers = const [],
    this.parcelOffers = const [],
    required this.activeTrip,
    this.activeFoodJob,
    this.activeParcelJob,
    required this.foodOtpCtrl,
    this.parcelOtpCtrl,
    required this.pendingCashTrip,
    required this.earnings,
    required this.otpCtrl,
    required this.statusMsg,
    required this.isErrorMsg,
    required this.onToggleLocale,
    required this.onToggleDuty,
    required this.onOpenProfile,
    required this.onOpenRequests,
    required this.onOpenEarnings,
    required this.onOpenCoordsDialog,
    required this.onUpdateDriverPin,
    required this.onAcceptOffer,
    required this.onDeclineOffer,
    required this.onAcceptFoodOffer,
    required this.onDeclineFoodOffer,
    this.onAcceptParcelOffer,
    this.onDeclineParcelOffer,
    this.onPickupParcel,
    this.onDeliverParcel,
    required this.onPickupFood,
    required this.onDeliverFood,
    required this.onMarkArrived,
    required this.onStartTrip,
    required this.onCompleteTrip,
    required this.onConfirmCash,
  });

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final fullName = '${provider?['full_name'] ?? 'Partner'}'.trim();
    final firstName = fullName.isNotEmpty ? fullName.split(RegExp(r'\s+')).first : 'Partner';
    final plate = '${provider?['plate_number'] ?? ''}'.trim();
    final vcat = '${provider?['vehicle_category'] ?? 'AUTO'}'.replaceAll('_', ' ');
    final verStatus = '${provider?['verification_status'] ?? 'PENDING'}';
    final verStyle = providerVerificationStyle(verStatus);
    final isCourier = '${provider?['provider_type'] ?? 'DRIVER'}'.toUpperCase() == 'COURIER';
    final cashPaused = earnings?['cashLimitPaused'] == true;
    final todayNet = (earnings?['netEarningsTodayPaise'] as num?)?.toInt() ?? 0;
    final todayTrips = (earnings?['completedTripsToday'] as num?)?.toInt() ?? 0;
    final ratingAvg = earnings?['ratingAvg'] ?? provider?['rating_avg'] ?? '-';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        ManipurTheme.pageFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Greeting header
              Row(
                children: [
                  ManipurTheme.brandLogo(size: 42, padding: 3, shadow: false),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_greeting()}, $firstName',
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
                        Row(
                          children: [
                            StatusChip(
                              label: verStyle.$3,
                              foreground: verStyle.$1,
                              background: verStyle.$2,
                              dense: true,
                            ),
                            if (isCourier) ...[
                              const SizedBox(width: 6),
                              const StatusChip(
                                label: 'Courier',
                                foreground: ManipurTheme.parcelColor,
                                background: ManipurTheme.parcelBg,
                                dense: true,
                              ),
                            ],
                            if (plate.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  '$vcat • $plate',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: ManipurTheme.muted,
                                  ),
                                ),
                              ),
                            ],
                          ],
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
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: ManipurTheme.ink),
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
                          firstName.isNotEmpty ? firstName[0].toUpperCase() : 'P',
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

              // Big outdoor-readable Duty Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isOnline ? ManipurTheme.okBg : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isOnline ? ManipurTheme.okBorder : ManipurTheme.border,
                    width: isOnline ? 1.4 : 1,
                  ),
                  boxShadow: ManipurTheme.softShadow(),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: isOnline ? ManipurTheme.onlineGreen : ManipurTheme.moreBg,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isOnline ? Icons.wifi_tethering_rounded : Icons.pause_rounded,
                        color: isOnline ? Colors.white : ManipurTheme.muted,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isOnline ? 'You are online' : 'You are offline',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: isOnline ? ManipurTheme.okGreen : ManipurTheme.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            cashPaused
                                ? 'Paused: settle cash owed to receive offers'
                                : (isOnline
                                    ? (isCourier
                                        ? 'Listening for nearby parcel deliveries'
                                        : 'Listening for nearby ride & food requests')
                                    : (isCourier
                                        ? 'Switch on to receive parcel pickups'
                                        : 'Switch on to start receiving trips')),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: cashPaused ? ManipurTheme.danger : ManipurTheme.muted,
                              fontWeight: cashPaused ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    busyDuty
                        ? const SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : Switch(
                            value: isOnline,
                            activeThumbColor: Colors.white,
                            activeTrackColor: ManipurTheme.onlineGreen,
                            onChanged: offline ? null : (_) => onToggleDuty(),
                          ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Today's quick stats strip (tap to open Earnings tab)
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: onOpenEarnings,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: ManipurTheme.border),
                      boxShadow: ManipurTheme.softShadow(),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: MetricTile(
                            label: 'Today',
                            value: formatInrCompact(todayNet),
                            accent: ManipurTheme.primaryBlue,
                          ),
                        ),
                        Container(width: 1, height: 32, color: ManipurTheme.border),
                        Expanded(
                          child: MetricTile(
                            label: isCourier ? 'Deliveries today' : 'Trips today',
                            value: '$todayTrips',
                          ),
                        ),
                        Container(width: 1, height: 32, color: ManipurTheme.border),
                        Expanded(
                          child: MetricTile(
                            label: 'Rating',
                            value: '★ $ratingAvg',
                            accent: ManipurTheme.amber,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              if (statusMsg != null) ...[
                const SizedBox(height: 12),
                isErrorMsg
                    ? AppErrorState(message: statusMsg!)
                    : AppBannerNotice(message: statusMsg!),
              ],

              // Cash collection confirmation card
              if (pendingCashTrip != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: ManipurTheme.okBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: ManipurTheme.okBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.payments_rounded, color: ManipurTheme.okGreen, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Confirm cash collected (${pendingCashTrip!.bookingCode})',
                              style: const TextStyle(fontWeight: FontWeight.w800, color: ManipurTheme.okGreen),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        formatInr(pendingCashTrip!.finalFarePaise),
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: ManipurTheme.okGreen),
                      ),
                      const SizedBox(height: 12),
                      ManipurTheme.gradientButton(
                        label: 'Confirm Cash Received',
                        icon: Icons.check_circle_rounded,
                        gradient: ManipurTheme.successGradient,
                        onPressed: onConfirmCash,
                      ),
                    ],
                  ),
                ),
              ],

              // Active job card (highest priority while on a job!)
              if (activeParcelJob != null) ...[
                const SizedBox(height: 16),
                _ActiveParcelJobCard(
                  job: activeParcelJob!,
                  otpCtrl: parcelOtpCtrl ?? foodOtpCtrl,
                  onPickup: onPickupParcel ?? () {},
                  onDeliver: onDeliverParcel ?? () {},
                ),
              ] else if (activeFoodJob != null) ...[
                const SizedBox(height: 16),
                _ActiveFoodJobCard(
                  job: activeFoodJob!,
                  otpCtrl: foodOtpCtrl,
                  onPickup: onPickupFood,
                  onDeliver: onDeliverFood,
                ),
              ] else if (activeTrip != null) ...[
                const SizedBox(height: 16),
                _ActiveTripCard(
                  trip: activeTrip!,
                  strings: s,
                  otpCtrl: otpCtrl,
                  onMarkArrived: onMarkArrived,
                  onStartTrip: onStartTrip,
                  onCompleteTrip: onCompleteTrip,
                ),
              ] else if (parcelOffers.isNotEmpty) ...[
                const SizedBox(height: 16),
                SectionHeader(
                  title: 'Incoming parcel delivery (${parcelOffers.length})',
                  actionLabel: 'View all',
                  onAction: onOpenRequests,
                ),
                const SizedBox(height: 8),
                ProviderParcelOfferCard(
                  offer: parcelOffers.first,
                  strings: s,
                  onAccept: () => onAcceptParcelOffer?.call(parcelOffers.first),
                  onDecline: () => onDeclineParcelOffer?.call(parcelOffers.first),
                ),
              ] else if (foodOffers.isNotEmpty) ...[
                const SizedBox(height: 16),
                SectionHeader(
                  title: 'Incoming food delivery (${foodOffers.length})',
                  actionLabel: 'View all',
                  onAction: onOpenRequests,
                ),
                const SizedBox(height: 8),
                ProviderFoodOfferCard(
                  offer: foodOffers.first,
                  strings: s,
                  onAccept: () => onAcceptFoodOffer(foodOffers.first),
                  onDecline: () => onDeclineFoodOffer(foodOffers.first),
                ),
              ] else if (offers.isNotEmpty) ...[
                const SizedBox(height: 16),
                SectionHeader(
                  title: 'Incoming request (${offers.length})',
                  actionLabel: offers.length > 1 ? 'View all' : null,
                  onAction: offers.length > 1 ? onOpenRequests : null,
                ),
                const SizedBox(height: 8),
                ProviderOfferCard(
                  offer: offers.first,
                  strings: s,
                  onAccept: () => onAcceptOffer(offers.first),
                  onDecline: () => onDeclineOffer(offers.first),
                ),
              ],

              const SizedBox(height: 16),
              const SectionHeader(title: 'Live map & GPS pin'),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: LiveMapCard(
                  height: 250,
                  pickupLat: activeParcelJob?.pickupLat ?? activeFoodJob?.outletLat ?? activeTrip?.pickupLat ?? (parcelOffers.isNotEmpty ? parcelOffers.first.pickupLat : (foodOffers.isNotEmpty ? foodOffers.first.outletLat : (offers.isNotEmpty ? offers.first.pickupLat : null))),
                  pickupLng: activeParcelJob?.pickupLng ?? activeFoodJob?.outletLng ?? activeTrip?.pickupLng ?? (parcelOffers.isNotEmpty ? parcelOffers.first.pickupLng : (foodOffers.isNotEmpty ? foodOffers.first.outletLng : (offers.isNotEmpty ? offers.first.pickupLng : null))),
                  dropLat: activeParcelJob?.dropLat ?? activeFoodJob?.deliveryLat ?? activeTrip?.dropLat ?? (parcelOffers.isNotEmpty ? parcelOffers.first.dropLat : (foodOffers.isNotEmpty ? foodOffers.first.deliveryLat : (offers.isNotEmpty ? offers.first.dropLat : null))),
                  dropLng: activeParcelJob?.dropLng ?? activeFoodJob?.deliveryLng ?? activeTrip?.dropLng ?? (parcelOffers.isNotEmpty ? parcelOffers.first.dropLng : (foodOffers.isNotEmpty ? foodOffers.first.deliveryLng : (offers.isNotEmpty ? offers.first.dropLng : null))),
                  driverLat: driverLat,
                  driverLng: driverLng,
                  landmarks: landmarks,
                  activePinMode: 'driver',
                  onMapTap: onUpdateDriverPin,
                  onLandmarkTap: (lm) => onUpdateDriverPin(lm.lat, lm.lng),
                  badgeText: activeTrip != null
                      ? 'Active Trip • Tap map to move GPS'
                      : (offers.isNotEmpty ? 'Offer Route • Tap map to move GPS' : 'Tap map to move GPS'),
                  actionLabel: 'Set Coords',
                  onActionTap: onOpenCoordsDialog,
                  apiClient: api,
                  userAgentPackageName: 'com.manipur.superapp.provider',
                ),
              ),
              if (driverLat != null && driverLng != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Last GPS pin: ${driverLat!.toStringAsFixed(5)}, ${driverLng!.toStringAsFixed(5)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ActiveTripCard extends StatelessWidget {
  final RideModel trip;
  final ManipurStrings strings;
  final TextEditingController otpCtrl;
  final VoidCallback onMarkArrived;
  final VoidCallback onStartTrip;
  final VoidCallback onCompleteTrip;

  const _ActiveTripCard({
    required this.trip,
    required this.strings,
    required this.otpCtrl,
    required this.onMarkArrived,
    required this.onStartTrip,
    required this.onCompleteTrip,
  });

  int _stepIndex(String status) {
    switch (status) {
      case 'ASSIGNED':
        return 0;
      case 'DRIVER_ARRIVED':
        return 1;
      case 'TRIP_STARTED':
        return 2;
      default:
        return 0;
    }
  }

  String _stepLabel(String status) {
    switch (status) {
      case 'ASSIGNED':
        return 'Head to pickup';
      case 'DRIVER_ARRIVED':
        return 'Verify customer OTP';
      case 'TRIP_STARTED':
        return 'Trip in progress';
      default:
        return status.replaceAll('_', ' ');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ManipurTheme.primaryBlue.withValues(alpha: 0.35)),
        boxShadow: ManipurTheme.softShadow(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: const BoxDecoration(
              gradient: ManipurTheme.headerGradient,
              borderRadius: BorderRadius.vertical(top: Radius.circular(19)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  trip.bookingCode,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15.5),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _stepLabel(trip.status),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OrderStepTracker(
                  steps: const ['Assigned', 'Arrived', 'On trip'],
                  activeIndex: _stepIndex(trip.status),
                ),
                const SizedBox(height: 14),
                ManipurTheme.routeTimeline(pickup: trip.pickupLabel, drop: trip.dropLabel),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: ManipurTheme.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Collect (${trip.paymentMode})',
                        style: const TextStyle(fontSize: 13, color: ManipurTheme.muted, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        formatInr(trip.finalFarePaise),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (trip.status == 'ASSIGNED')
                  ManipurTheme.gradientButton(
                    label: strings.arrived,
                    icon: Icons.where_to_vote_rounded,
                    onPressed: onMarkArrived,
                  ),
                if (trip.status == 'DRIVER_ARRIVED') ...[
                  TextField(
                    controller: otpCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 6),
                    decoration: const InputDecoration(
                      labelText: 'Customer 4-digit OTP',
                      counterText: '',
                      prefixIcon: Icon(Icons.pin_rounded, color: ManipurTheme.primaryBlue),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ManipurTheme.gradientButton(
                    label: strings.startTrip,
                    icon: Icons.play_arrow_rounded,
                    onPressed: onStartTrip,
                  ),
                ],
                if (trip.status == 'TRIP_STARTED')
                  ManipurTheme.gradientButton(
                    label: strings.completeTrip,
                    icon: Icons.check_circle_rounded,
                    gradient: ManipurTheme.successGradient,
                    onPressed: onCompleteTrip,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveParcelJobCard extends StatelessWidget {
  final ParcelOrderModel job;
  final TextEditingController otpCtrl;
  final VoidCallback onPickup;
  final VoidCallback onDeliver;

  const _ActiveParcelJobCard({
    required this.job,
    required this.otpCtrl,
    required this.onPickup,
    required this.onDeliver,
  });

  @override
  Widget build(BuildContext context) {
    final waitingPickup = job.status == 'DRIVER_ASSIGNED';
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ManipurTheme.parcelColor.withValues(alpha: 0.45)),
        boxShadow: ManipurTheme.softShadow(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: const BoxDecoration(
              gradient: ManipurTheme.parcelGradient,
              borderRadius: BorderRadius.vertical(top: Radius.circular(19)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('PARCEL • ${job.orderCode}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    waitingPickup ? 'Pick up parcel' : 'In transit',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OrderStepTracker(
                  steps: const ['Assigned', 'Picked up', 'Delivered'],
                  activeIndex: waitingPickup ? 0 : 1,
                  activeColor: ManipurTheme.parcelColor,
                ),
                const SizedBox(height: 14),
                ManipurTheme.routeTimeline(pickup: job.pickupLabel, drop: job.dropLabel),
                const SizedBox(height: 10),
                Text(
                  '${job.packageSize} • ${job.packageDesc}\n'
                  '${waitingPickup ? 'Sender: ${job.senderName} ${job.senderPhone}' : 'Recipient: ${job.recipientName} ${job.recipientPhone}'}',
                  style: const TextStyle(fontSize: 12.5, color: ManipurTheme.inkSecondary, height: 1.35),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: ManipurTheme.surface, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Collect cash / Courier earn', style: TextStyle(fontSize: 12, color: ManipurTheme.muted, fontWeight: FontWeight.w600)),
                      Text(
                        '${formatInrCompact(job.totalPaise)} / +${formatInrCompact(job.driverEarningsPaise)}',
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: otpCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 6),
                  decoration: InputDecoration(
                    labelText: waitingPickup ? 'Sender 4-digit Pickup OTP' : 'Recipient 4-digit Delivery OTP',
                    counterText: '',
                    prefixIcon: const Icon(Icons.pin_rounded, color: ManipurTheme.parcelColor),
                  ),
                ),
                const SizedBox(height: 12),
                ManipurTheme.gradientButton(
                  label: waitingPickup ? 'Verify OTP & Pick Up Parcel' : 'Verify OTP & Mark Delivered',
                  icon: waitingPickup ? Icons.inventory_2_rounded : Icons.check_circle_rounded,
                  gradient: waitingPickup ? ManipurTheme.parcelGradient : ManipurTheme.successGradient,
                  onPressed: waitingPickup ? onPickup : onDeliver,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ProviderParcelOfferCard extends StatelessWidget {
  final ParcelDeliveryOfferModel offer;
  final ManipurStrings strings;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const ProviderParcelOfferCard({
    super.key,
    required this.offer,
    required this.strings,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ManipurTheme.parcelColor.withValues(alpha: 0.45), width: 1.4),
        boxShadow: ManipurTheme.softShadow(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              gradient: ManipurTheme.parcelGradient,
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(offer.orderCode, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5)),
                      Text(
                        'PARCEL • ${offer.packageSize} • ${(offer.distanceM / 1000).toStringAsFixed(1)} km',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(formatInrCompact(offer.offeredEarningsPaise), style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                    Text('Courier earn', style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 10.5)),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ManipurTheme.routeTimeline(pickup: offer.pickupLabel, drop: offer.dropLabel),
                if (offer.packageDesc.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Package: ${offer.packageDesc}', style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: ManipurTheme.gradientButton(
                        label: strings.accept,
                        icon: Icons.check_rounded,
                        height: 48,
                        gradient: ManipurTheme.successGradient,
                        onPressed: onAccept,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ManipurTheme.danger,
                          side: const BorderSide(color: ManipurTheme.dangerBorder),
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: onDecline,
                        child: Text(strings.decline),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveFoodJobCard extends StatelessWidget {
  final FoodOrderModel job;
  final TextEditingController otpCtrl;
  final VoidCallback onPickup;
  final VoidCallback onDeliver;

  const _ActiveFoodJobCard({
    required this.job,
    required this.otpCtrl,
    required this.onPickup,
    required this.onDeliver,
  });

  int _foodStepIndex(String status) {
    switch (status) {
      case 'DRIVER_ASSIGNED':
        return 0;
      case 'READY_FOR_PICKUP':
        return 1;
      case 'PICKED_UP':
        return 2;
      default:
        return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final itemsText = job.items.map((i) => '${i['qty']}× ${i['name']}').join(', ');
    final waitingPickup = job.status == 'DRIVER_ASSIGNED' || job.status == 'READY_FOR_PICKUP';
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ManipurTheme.foodColor.withValues(alpha: 0.45)),
        boxShadow: ManipurTheme.softShadow(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: const BoxDecoration(
              gradient: ManipurTheme.foodGradient,
              borderRadius: BorderRadius.vertical(top: Radius.circular(19)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('FOOD • ${job.orderCode}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    job.status == 'READY_FOR_PICKUP' ? 'Ready now' : (waitingPickup ? 'At restaurant' : 'Delivering'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OrderStepTracker(
                  steps: const ['Assigned', 'Ready', 'Picked up'],
                  activeIndex: _foodStepIndex(job.status),
                  activeColor: ManipurTheme.foodColor,
                ),
                const SizedBox(height: 14),
                ManipurTheme.routeTimeline(pickup: job.outletName, drop: job.deliveryLabel),
                if (itemsText.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Order: $itemsText', style: const TextStyle(fontSize: 12.5, color: ManipurTheme.inkSecondary)),
                ],
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: ManipurTheme.surface, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Collect cash / Delivery earn', style: TextStyle(fontSize: 12, color: ManipurTheme.muted, fontWeight: FontWeight.w600)),
                      Text('${formatInrCompact(job.totalPaise)} / +${formatInrCompact(job.driverEarningsPaise)}',
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (waitingPickup) ...[
                  TextField(
                    controller: otpCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 6),
                    decoration: const InputDecoration(
                      labelText: 'Restaurant 4-digit Pickup OTP',
                      counterText: '',
                      prefixIcon: Icon(Icons.pin_rounded, color: ManipurTheme.foodColor),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ManipurTheme.gradientButton(
                    label: 'Verify OTP & Pick Up',
                    icon: Icons.shopping_bag_rounded,
                    gradient: ManipurTheme.foodGradient,
                    onPressed: onPickup,
                  ),
                ] else
                  ManipurTheme.gradientButton(
                    label: 'Mark Delivered (Cash Collected)',
                    icon: Icons.check_circle_rounded,
                    gradient: ManipurTheme.successGradient,
                    onPressed: onDeliver,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ProviderFoodOfferCard extends StatelessWidget {
  final FoodDeliveryOfferModel offer;
  final ManipurStrings strings;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const ProviderFoodOfferCard({
    super.key,
    required this.offer,
    required this.strings,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ManipurTheme.foodColor.withValues(alpha: 0.45), width: 1.4),
        boxShadow: ManipurTheme.softShadow(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              gradient: ManipurTheme.foodGradient,
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(offer.orderCode, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5)),
                      Text(
                        offer.orderStatus == 'READY_FOR_PICKUP' ? 'FOOD DELIVERY • READY NOW' : 'FOOD DELIVERY',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(formatInrCompact(offer.offeredEarningsPaise), style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                    Text('Delivery earn', style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 10.5)),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                ManipurTheme.routeTimeline(pickup: offer.outletName, drop: offer.deliveryLabel),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: ManipurTheme.gradientButton(
                        label: strings.accept,
                        icon: Icons.check_rounded,
                        height: 48,
                        gradient: ManipurTheme.successGradient,
                        onPressed: onAccept,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ManipurTheme.danger,
                          side: const BorderSide(color: ManipurTheme.dangerBorder),
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: onDecline,
                        child: Text(strings.decline),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable bright, high-contrast incoming offer card used on both Dashboard and Requests tab.
class ProviderOfferCard extends StatelessWidget {
  final DispatchOfferModel offer;
  final ManipurStrings strings;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const ProviderOfferCard({
    super.key,
    required this.offer,
    required this.strings,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ManipurTheme.primaryBlue.withValues(alpha: 0.45), width: 1.4),
        boxShadow: ManipurTheme.softShadow(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              gradient: ManipurTheme.headerGradient,
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        offer.bookingCode,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                      Text(
                        offer.vehicleCategory.replaceAll('_', ' '),
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatInrCompact(offer.offeredEarningsPaise),
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      'Est. net earn',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 10.5),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                ManipurTheme.routeTimeline(pickup: offer.pickupLabel, drop: offer.dropLabel),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: ManipurTheme.gradientButton(
                        label: strings.accept,
                        icon: Icons.check_rounded,
                        height: 48,
                        gradient: ManipurTheme.successGradient,
                        onPressed: onAccept,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ManipurTheme.danger,
                          side: const BorderSide(color: ManipurTheme.dangerBorder),
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: onDecline,
                        child: Text(strings.decline),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

