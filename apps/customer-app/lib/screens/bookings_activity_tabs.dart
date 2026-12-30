import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

String _formatShortDate(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return iso;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final m = dt.minute.toString().padLeft(2, '0');
  final ampm = dt.hour >= 12 ? 'PM' : 'AM';
  return '${dt.day} ${months[dt.month - 1]}, $h:$m $ampm';
}

(Color, Color, String) _rideStatusStyle(String status) {
  switch (status) {
    case 'TRIP_COMPLETED':
      return (ManipurTheme.okGreen, ManipurTheme.okBg, 'Completed');
    case 'CANCELLED_BY_CUSTOMER':
      return (ManipurTheme.danger, ManipurTheme.dangerBg, 'Cancelled');
    case 'NO_PROVIDER_AVAILABLE':
      return (ManipurTheme.amber, ManipurTheme.amberBg, 'No driver');
    case 'OFFERING':
      return (ManipurTheme.primaryBlue, ManipurTheme.rideBg, 'Finding driver');
    case 'ASSIGNED':
    case 'ARRIVED':
      return (ManipurTheme.primaryBlue, ManipurTheme.rideBg, 'Driver on way');
    case 'TRIP_STARTED':
      return (ManipurTheme.transitColor, ManipurTheme.transitBg, 'In transit');
    default:
      return (ManipurTheme.inkSecondary, ManipurTheme.moreBg, status.replaceAll('_', ' '));
  }
}

/// Real Bookings tab showing active ride + past rides from `GET /api/v1/rides`.
class BookingsTab extends StatelessWidget {
  final ManipurStrings strings;
  final RideModel? activeRide;
  final List<RideModel> rides;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenActiveRide;
  final VoidCallback onBookNewRide;
  final void Function(RideModel ride) onRebook;
  final void Function(String rideId) onRate;
  final void Function(String? bookingId) onHelp;

  const BookingsTab({
    super.key,
    required this.strings,
    required this.activeRide,
    required this.rides,
    required this.loading,
    this.error,
    required this.onRefresh,
    required this.onOpenActiveRide,
    required this.onBookNewRide,
    required this.onRebook,
    required this.onRate,
    required this.onHelp,
  });

  void _showReceiptSheet(BuildContext context, RideModel r) {
    final style = _rideStatusStyle(r.status);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      r.bookingCode,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                    ),
                  ),
                  StatusChip(label: style.$3, foreground: style.$1, background: style.$2),
                ],
              ),
              if (r.createdAt != null) ...[
                const SizedBox(height: 4),
                Text(_formatShortDate(r.createdAt), style: const TextStyle(fontSize: 12.5, color: ManipurTheme.muted)),
              ],
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: ManipurTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ManipurTheme.routeTimeline(pickup: r.pickupLabel, drop: r.dropLabel),
              ),
              const SizedBox(height: 14),
              _kv('Vehicle', r.vehicleCategory.replaceAll('_', ' ')),
              if (r.distanceM != null)
                _kv('Distance', '${(r.distanceM! / 1000).toStringAsFixed(1)} km'),
              _kv('Payment', r.paymentMode),
              _kv('Total Fare', formatInr(r.finalFarePaise), bold: true),
              if (r.driver != null) _kv('Driver', '${r.driver!['full_name']} (${r.driver!['plate_number']})'),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        onHelp(r.id);
                      },
                      icon: const Icon(Icons.help_outline_rounded, size: 17),
                      label: const Text('Get help'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        onRebook(r);
                      },
                      icon: const Icon(Icons.replay_rounded, size: 17),
                      label: const Text('Rebook'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kv(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: const TextStyle(fontSize: 13, color: ManipurTheme.muted)),
            Text(
              v,
              style: TextStyle(
                fontSize: bold ? 16 : 13.5,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                color: ManipurTheme.ink,
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final pastRides = activeRide == null
        ? rides
        : rides.where((r) => r.id != activeRide!.id).toList();

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          ManipurTheme.pageFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Bookings',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: ManipurTheme.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Your active ride and past booking receipts.',
                  style: TextStyle(fontSize: 13.5, color: ManipurTheme.muted),
                ),
                const SizedBox(height: 16),

                if (error != null) ...[
                  AppErrorState(message: error!, onRetry: () => onRefresh()),
                  const SizedBox(height: 14),
                ],

                if (activeRide != null) ...[
                  const SectionHeader(title: 'Active now'),
                  const SizedBox(height: 8),
                  _buildRideCard(context, activeRide!, isActive: true),
                  const SizedBox(height: 18),
                ],

                const SectionHeader(title: 'Past rides'),
                const SizedBox(height: 8),
                if (loading && rides.isEmpty)
                  const SkeletonCardList(count: 3)
                else if (pastRides.isEmpty)
                  AppEmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No bookings yet',
                    message: 'Once you book a ride across Imphal, your receipts and trip details will appear here.',
                    actionLabel: 'Book a ride',
                    onAction: onBookNewRide,
                  )
                else
                  ...pastRides.map((r) => _buildRideCard(context, r)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRideCard(BuildContext context, RideModel r, {bool isActive = false}) {
    final style = _rideStatusStyle(r.status);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: isActive ? onOpenActiveRide : () => _showReceiptSheet(context, r),
          child: Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isActive ? ManipurTheme.primaryBlue.withValues(alpha: 0.5) : ManipurTheme.border,
              ),
              boxShadow: ManipurTheme.softShadow(),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      r.bookingCode,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                    ),
                    const SizedBox(width: 8),
                    StatusChip(label: style.$3, foreground: style.$1, background: style.$2, dense: true),
                    const Spacer(),
                    Text(
                      formatInrCompact(r.finalFarePaise),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ManipurTheme.routeTimeline(pickup: r.pickupLabel, drop: r.dropLabel),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      _formatShortDate(r.createdAt),
                      style: const TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
                    ),
                    const Spacer(),
                    if (isActive)
                      const Text(
                        'Track live →',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ManipurTheme.primaryBlue),
                      )
                    else if (r.status == 'TRIP_COMPLETED')
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () => onRate(r.id),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              minimumSize: const Size(0, 28),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Rate', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 4),
                          TextButton(
                            onPressed: () => onRebook(r),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              minimumSize: const Size(0, 28),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Rebook', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ],
                      )
                    else
                      TextButton(
                        onPressed: () => onRebook(r),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          minimumSize: const Size(0, 28),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Try again', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Unified Activity feed combining real rides, support tickets, and DPDP data requests.
class ActivityTab extends StatefulWidget {
  final List<RideModel> rides;
  final List<SupportTicketModel> tickets;
  final List<DataRequestModel> dataRequests;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenSupport;

  const ActivityTab({
    super.key,
    required this.rides,
    required this.tickets,
    required this.dataRequests,
    required this.loading,
    this.error,
    required this.onRefresh,
    required this.onOpenSupport,
  });

  @override
  State<ActivityTab> createState() => _ActivityTabState();
}

class _ActivityItem {
  final String kind; // 'RIDE' | 'SUPPORT' | 'PRIVACY'
  final String title;
  final String subtitle;
  final String badge;
  final Color fg;
  final Color bg;
  final IconData icon;
  final DateTime sortTime;
  final String timeLabel;

  const _ActivityItem({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.fg,
    required this.bg,
    required this.icon,
    required this.sortTime,
    required this.timeLabel,
  });
}

class _ActivityTabState extends State<ActivityTab> {
  String _filter = 'ALL';

  List<_ActivityItem> _buildItems() {
    final items = <_ActivityItem>[];
    for (final r in widget.rides) {
      final st = _rideStatusStyle(r.status);
      items.add(_ActivityItem(
        kind: 'RIDE',
        title: '${r.pickupLabel} → ${r.dropLabel}',
        subtitle: '${r.bookingCode} • ${formatInrCompact(r.finalFarePaise)}',
        badge: st.$3,
        fg: st.$1,
        bg: st.$2,
        icon: Icons.directions_car_rounded,
        sortTime: DateTime.tryParse(r.createdAt ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
        timeLabel: _formatShortDate(r.createdAt),
      ));
    }
    for (final t in widget.tickets) {
      final resolved = t.status == 'RESOLVED' || t.status == 'CLOSED';
      items.add(_ActivityItem(
        kind: 'SUPPORT',
        title: t.subject.isNotEmpty ? t.subject : 'Support request',
        subtitle: t.message,
        badge: t.status,
        fg: resolved ? ManipurTheme.okGreen : ManipurTheme.amber,
        bg: resolved ? ManipurTheme.okBg : ManipurTheme.amberBg,
        icon: Icons.support_agent_rounded,
        sortTime: DateTime.tryParse(t.createdAt ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
        timeLabel: _formatShortDate(t.createdAt),
      ));
    }
    for (final d in widget.dataRequests) {
      items.add(_ActivityItem(
        kind: 'PRIVACY',
        title: 'Privacy request: ${d.requestType}',
        subtitle: d.details.isNotEmpty ? d.details : 'DPDP data rights request',
        badge: d.status,
        fg: ManipurTheme.primaryBlue,
        bg: ManipurTheme.rideBg,
        icon: Icons.privacy_tip_outlined,
        sortTime: DateTime.tryParse(d.createdAt ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
        timeLabel: _formatShortDate(d.createdAt),
      ));
    }
    items.sort((a, b) => b.sortTime.compareTo(a.sortTime));
    if (_filter == 'ALL') return items;
    return items.where((e) => e.kind == _filter).toList();
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildItems();
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          ManipurTheme.pageFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Activity',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: ManipurTheme.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'All updates across rides, support, and privacy requests.',
                  style: TextStyle(fontSize: 13.5, color: ManipurTheme.muted),
                ),
                const SizedBox(height: 14),

                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _chip('ALL', 'All'),
                      const SizedBox(width: 8),
                      _chip('RIDE', 'Rides'),
                      const SizedBox(width: 8),
                      _chip('SUPPORT', 'Support'),
                      const SizedBox(width: 8),
                      _chip('PRIVACY', 'Privacy'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                if (widget.error != null) ...[
                  AppErrorState(message: widget.error!, onRetry: () => widget.onRefresh()),
                  const SizedBox(height: 14),
                ],

                if (widget.loading && items.isEmpty)
                  const SkeletonCardList(count: 3)
                else if (items.isEmpty)
                  AppEmptyState(
                    icon: Icons.notifications_none_rounded,
                    title: 'No activity yet',
                    message: 'Trip updates, support messages, and account requests will appear here.',
                    actionLabel: 'Contact support',
                    onAction: widget.onOpenSupport,
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: ManipurTheme.border),
                      boxShadow: ManipurTheme.softShadow(),
                    ),
                    child: Column(
                      children: List.generate(items.length, (i) {
                        final it = items[i];
                        final isLast = i == items.length - 1;
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: it.bg,
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Icon(it.icon, color: it.fg, size: 19),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                it.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: ManipurTheme.ink,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            StatusChip(label: it.badge, foreground: it.fg, background: it.bg, dense: true),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          it.subtitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12.5, color: ManipurTheme.muted),
                                        ),
                                        if (it.timeLabel.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            it.timeLabel,
                                            style: const TextStyle(fontSize: 11, color: ManipurTheme.muted),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!isLast) const Divider(height: 1, indent: 64),
                          ],
                        );
                      }),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String key, String label) {
    final selected = _filter == key;
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => setState(() => _filter = key),
      label: Text(label),
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: selected ? Colors.white : ManipurTheme.ink,
      ),
      selectedColor: ManipurTheme.primaryBlue,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? ManipurTheme.primaryBlue : ManipurTheme.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      showCheckmark: false,
    );
  }
}
