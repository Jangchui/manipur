import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';
import 'dashboard_tab.dart';

/// Unified live requests board for Ride Booking AND JIT Food Delivery offers.
class ProviderRequestsTab extends StatelessWidget {
  final ManipurStrings strings;
  final bool isOnline;
  final bool isCourier;
  final RideModel? activeTrip;
  final FoodOrderModel? activeFoodJob;
  final ParcelOrderModel? activeParcelJob;
  final List<DispatchOfferModel> offers;
  final List<FoodDeliveryOfferModel> foodOffers;
  final List<ParcelDeliveryOfferModel> parcelOffers;
  final int upcomingFoodPrepCount;
  final Future<void> Function() onRefresh;
  final VoidCallback onToggleDuty;
  final VoidCallback onGoToActiveTrip;
  final void Function(DispatchOfferModel offer) onAccept;
  final void Function(DispatchOfferModel offer) onDecline;
  final void Function(FoodDeliveryOfferModel offer) onAcceptFood;
  final void Function(FoodDeliveryOfferModel offer) onDeclineFood;
  final void Function(ParcelDeliveryOfferModel offer)? onAcceptParcel;
  final void Function(ParcelDeliveryOfferModel offer)? onDeclineParcel;

  const ProviderRequestsTab({
    super.key,
    required this.strings,
    required this.isOnline,
    this.isCourier = false,
    required this.activeTrip,
    this.activeFoodJob,
    this.activeParcelJob,
    required this.offers,
    this.foodOffers = const [],
    this.parcelOffers = const [],
    this.upcomingFoodPrepCount = 0,
    required this.onRefresh,
    required this.onToggleDuty,
    required this.onGoToActiveTrip,
    required this.onAccept,
    required this.onDecline,
    required this.onAcceptFood,
    required this.onDeclineFood,
    this.onAcceptParcel,
    this.onDeclineParcel,
  });

  @override
  Widget build(BuildContext context) {
    final totalOpen = offers.length + foodOffers.length + parcelOffers.length;
    final busy = activeTrip != null || activeFoodJob != null || activeParcelJob != null;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          ManipurTheme.pageFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isCourier ? 'Parcel Deliveries' : 'Job Requests',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: ManipurTheme.ink,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    StatusChip(
                      label: isOnline ? 'Online' : 'Offline',
                      foreground: isOnline ? ManipurTheme.okGreen : ManipurTheme.muted,
                      background: isOnline ? ManipurTheme.okBg : ManipurTheme.moreBg,
                      icon: isOnline ? Icons.circle : Icons.pause_circle_outline_rounded,
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  isCourier
                      ? 'Incoming parcel pickup and drop-off jobs.'
                      : 'Live ride bookings and ready food delivery pickups.',
                  style: const TextStyle(fontSize: 13.5, color: ManipurTheme.muted),
                ),
                const SizedBox(height: 16),

                if (upcomingFoodPrepCount > 0 && !busy) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ManipurTheme.foodBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: ManipurTheme.foodColor.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.restaurant_rounded, color: ManipurTheme.foodColor, size: 19),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$upcomingFoodPrepCount food order${upcomingFoodPrepCount == 1 ? '' : 's'} currently preparing — offer sends when nearly ready.',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ManipurTheme.foodColor),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                if (busy)
                  AppEmptyState(
                    icon: activeParcelJob != null
                        ? Icons.local_shipping_rounded
                        : (activeFoodJob != null ? Icons.restaurant_rounded : Icons.directions_car_rounded),
                    title: activeParcelJob != null
                        ? 'Parcel delivery active (${activeParcelJob!.orderCode})'
                        : (activeFoodJob != null
                            ? 'Food delivery active (${activeFoodJob!.orderCode})'
                            : 'Trip in progress (${activeTrip!.bookingCode})'),
                    message: 'Complete your current job before accepting new requests.',
                    actionLabel: 'View active job',
                    onAction: onGoToActiveTrip,
                  )
                else if (totalOpen == 0)
                  AppEmptyState(
                    icon: isOnline ? Icons.radar_rounded : Icons.wifi_off_rounded,
                    title: isOnline
                        ? (isCourier ? 'Listening for parcels' : 'Listening for requests')
                        : 'You are currently offline',
                    message: isOnline
                        ? (isCourier
                            ? 'New parcel delivery offers appear here automatically.'
                            : 'New ride and food delivery offers appear here automatically.')
                        : 'Go online from Home or tap below to start receiving live job offers.',
                    actionLabel: isOnline ? 'Refresh now' : 'Go online',
                    onAction: isOnline ? () => onRefresh() : onToggleDuty,
                    accentColor: isOnline
                        ? (isCourier ? ManipurTheme.parcelColor : ManipurTheme.transitColor)
                        : ManipurTheme.primaryBlue,
                    accentBg: isOnline
                        ? (isCourier ? ManipurTheme.parcelBg : ManipurTheme.transitBg)
                        : ManipurTheme.rideBg,
                  )
                else ...[
                  SectionHeader(title: '$totalOpen open ${totalOpen == 1 ? 'request' : 'requests'}'),
                  const SizedBox(height: 10),
                  ...parcelOffers.map(
                    (o) => ProviderParcelOfferCard(
                      offer: o,
                      strings: strings,
                      onAccept: () => onAcceptParcel?.call(o),
                      onDecline: () => onDeclineParcel?.call(o),
                    ),
                  ),
                  ...foodOffers.map(
                    (o) => ProviderFoodOfferCard(
                      offer: o,
                      strings: strings,
                      onAccept: () => onAcceptFood(o),
                      onDecline: () => onDeclineFood(o),
                    ),
                  ),
                  ...offers.map(
                    (o) => ProviderOfferCard(
                      offer: o,
                      strings: strings,
                      onAccept: () => onAccept(o),
                      onDecline: () => onDecline(o),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
