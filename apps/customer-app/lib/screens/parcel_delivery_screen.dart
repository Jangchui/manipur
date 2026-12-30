import 'dart:async';
import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';
import '../drop_pin_screen.dart';
import 'destination_search_sheet.dart';

/// Complete Parcel / Courier Delivery screen:
/// live road-distance quotes by size tier → booking with dual OTPs → live tracking.
class ParcelDeliveryScreen extends StatefulWidget {
  final ManipurApiClient api;
  final ManipurStrings strings;
  final bool parcelEnabled;
  final List<LandmarkModel> landmarks;
  final List<LandmarkModel> recentDestinations;
  final bool googlePlacesEnabled;
  final bool osmSearchEnabled;
  final int? placesDbCount;
  final double initialPickupLat;
  final double initialPickupLng;
  final String initialPickupLabel;
  final String initialSenderName;
  final String initialSenderPhone;

  const ParcelDeliveryScreen({
    super.key,
    required this.api,
    required this.strings,
    required this.parcelEnabled,
    this.landmarks = const [],
    this.recentDestinations = const [],
    this.googlePlacesEnabled = false,
    this.osmSearchEnabled = false,
    this.placesDbCount,
    this.initialPickupLat = 24.8074,
    this.initialPickupLng = 93.9410,
    this.initialPickupLabel = 'Kangla Fort (West Gate)',
    this.initialSenderName = '',
    this.initialSenderPhone = '',
  });

  @override
  State<ParcelDeliveryScreen> createState() => _ParcelDeliveryScreenState();
}

class _ParcelDeliveryScreenState extends State<ParcelDeliveryScreen> {
  Timer? _pollTimer;
  bool _loadingOrders = true;
  bool _loadingQuotes = false;
  bool _submitting = false;
  String? _error;
  String? _info;

  List<ParcelOrderModel> _orders = [];
  List<ParcelQuoteOption> _quotes = [];
  int _availableDrivers = 0;
  int _distanceM = 0;
  String _selectedSize = 'SMALL';

  late double _pickupLat;
  late double _pickupLng;
  late String _pickupLabel;
  double? _dropLat;
  double? _dropLng;
  String _dropLabel = '';

  late final TextEditingController _senderNameCtrl;
  late final TextEditingController _senderPhoneCtrl;
  final _recipientNameCtrl = TextEditingController();
  final _recipientPhoneCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _pickupLat = widget.initialPickupLat;
    _pickupLng = widget.initialPickupLng;
    _pickupLabel = widget.initialPickupLabel;
    _senderNameCtrl = TextEditingController(text: widget.initialSenderName);
    _senderPhoneCtrl = TextEditingController(text: widget.initialSenderPhone);
    if (widget.parcelEnabled) {
      unawaited(_loadOrders(initial: true));
      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _loadOrders());
    } else {
      _loadingOrders = false;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _senderNameCtrl.dispose();
    _senderPhoneCtrl.dispose();
    _recipientNameCtrl.dispose();
    _recipientPhoneCtrl.dispose();
    _descCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOrders({bool initial = false}) async {
    if (initial) {
      setState(() {
        _loadingOrders = true;
        _error = null;
      });
    }
    try {
      final list = await widget.api.getParcelOrders();
      if (!mounted) return;
      setState(() {
        _orders = list;
        _loadingOrders = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (initial) _error = '$e';
        _loadingOrders = false;
      });
    }
  }

  Future<void> _pickLocation({required bool isPickup}) async {
    final lm = await showModalBottomSheet<LandmarkModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => DestinationSearchSheet(
        api: widget.api,
        landmarks: widget.landmarks,
        recentDestinations: widget.recentDestinations,
        isMeitei: widget.strings.isMeitei,
        googlePlacesEnabled: widget.googlePlacesEnabled,
        osmSearchEnabled: widget.osmSearchEnabled,
        placesDbCount: widget.placesDbCount,
        title: isPickup ? 'Select pickup location' : 'Select drop-off location',
        onPickOnMap: () {
          Navigator.pop(ctx);
          unawaited(_pickOnMap(isPickup: isPickup));
        },
      ),
    );
    if (lm == null || !mounted) return;
    setState(() {
      if (isPickup) {
        _pickupLat = lm.lat;
        _pickupLng = lm.lng;
        _pickupLabel = lm.primaryName;
      } else {
        _dropLat = lm.lat;
        _dropLng = lm.lng;
        _dropLabel = lm.primaryName;
      }
      _error = null;
    });
    if (_dropLat != null && _dropLng != null) {
      await _fetchQuotes();
    }
  }

  Future<void> _pickOnMap({required bool isPickup}) async {
    final pin = await Navigator.of(context).push<PinnedLocation>(
      MaterialPageRoute(
        builder: (_) => DropPinScreen(
          api: widget.api,
          landmarks: widget.landmarks,
          isPickup: isPickup,
          isMeitei: widget.strings.isMeitei,
          initialLat: isPickup ? _pickupLat : (_dropLat ?? _pickupLat),
          initialLng: isPickup ? _pickupLng : (_dropLng ?? _pickupLng),
        ),
      ),
    );
    if (pin == null || !mounted) return;
    setState(() {
      if (isPickup) {
        _pickupLat = pin.lat;
        _pickupLng = pin.lng;
        _pickupLabel = pin.label;
      } else {
        _dropLat = pin.lat;
        _dropLng = pin.lng;
        _dropLabel = pin.label;
      }
      _error = null;
    });
    if (_dropLat != null && _dropLng != null) {
      await _fetchQuotes();
    }
  }

  Future<void> _fetchQuotes() async {
    if (_dropLat == null || _dropLng == null) return;
    setState(() {
      _loadingQuotes = true;
      _error = null;
    });
    try {
      final res = await widget.api.getParcelQuotes(
        pickupLat: _pickupLat,
        pickupLng: _pickupLng,
        dropLat: _dropLat!,
        dropLng: _dropLng!,
      );
      if (!mounted) return;
      setState(() {
        _quotes = res.quotes;
        _distanceM = res.distanceM;
        _availableDrivers = res.availableDrivers;
        _loadingQuotes = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingQuotes = false;
        _error = '$e';
      });
    }
  }

  ParcelQuoteOption? get _selectedQuote {
    for (final q in _quotes) {
      if (q.packageSize == _selectedSize) return q;
    }
    return _quotes.isNotEmpty ? _quotes.first : null;
  }

  Future<void> _bookParcel() async {
    if (_dropLat == null || _dropLng == null || _dropLabel.isEmpty) {
      setState(() => _error = 'Choose a drop-off address first.');
      return;
    }
    final rName = _recipientNameCtrl.text.trim();
    final rPhone = _recipientPhoneCtrl.text.trim();
    if (rName.isEmpty || rPhone.isEmpty) {
      setState(() => _error = 'Enter recipient name and phone number.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _info = null;
    });
    try {
      final order = await widget.api.createParcelOrder(
        pickupLabel: _pickupLabel,
        pickupLat: _pickupLat,
        pickupLng: _pickupLng,
        senderName: _senderNameCtrl.text.trim(),
        senderPhone: _senderPhoneCtrl.text.trim(),
        dropLabel: _dropLabel,
        dropLat: _dropLat!,
        dropLng: _dropLng!,
        recipientName: rName,
        recipientPhone: rPhone,
        dropNote: _noteCtrl.text.trim(),
        packageSize: _selectedSize,
        packageDesc: _descCtrl.text.trim().isEmpty ? 'General parcel' : _descCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _info = 'Parcel ${order.orderCode} booked! Share Pickup OTP ${order.pickupOtp} with the courier.';
        _recipientNameCtrl.clear();
        _recipientPhoneCtrl.clear();
        _descCtrl.clear();
        _noteCtrl.clear();
        _dropLat = null;
        _dropLng = null;
        _dropLabel = '';
        _quotes = [];
      });
      await _loadOrders();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '$e';
      });
    }
  }

  Future<void> _confirmCancel(ParcelOrderModel o) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel parcel delivery?'),
        content: Text('Cancel ${o.orderCode}? Any assigned courier will be released immediately.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ManipurTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel Parcel'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await widget.api.cancelParcelOrder(o.id);
      if (!mounted) return;
      setState(() => _info = 'Cancelled ${o.orderCode}.');
      await _loadOrders();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  int _stepIndex(String status) {
    switch (status) {
      case 'REQUESTED':
      case 'OFFERING_DRIVER':
        return 0;
      case 'DRIVER_ASSIGNED':
        return 1;
      case 'PICKED_UP':
        return 2;
      case 'DELIVERED':
        return 3;
      default:
        return 0;
    }
  }

  bool _isActive(ParcelOrderModel o) =>
      const {'REQUESTED', 'OFFERING_DRIVER', 'DRIVER_ASSIGNED', 'PICKED_UP'}.contains(o.status);

  @override
  Widget build(BuildContext context) {
    final active = _orders.where(_isActive).toList();
    final past = _orders.where((o) => !_isActive(o)).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.strings.parcelDelivery),
        flexibleSpace: const SizedBox.expand(
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: ManipurTheme.parcelGradient),
          ),
        ),
      ),
      body: ManipurTheme.gradientScaffoldBody(
        child: !widget.parcelEnabled
            ? ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
                  ManipurTheme.pageFrame(
                    child: const AppEmptyState(
                      icon: Icons.local_shipping_outlined,
                      title: 'Parcel delivery is currently disabled',
                      message: 'Turn on the parcel_enabled feature flag in the Admin Console to enable courier delivery.',
                      accentColor: ManipurTheme.parcelColor,
                      accentBg: ManipurTheme.parcelBg,
                    ),
                  ),
                ],
              )
            : RefreshIndicator(
                onRefresh: _loadOrders,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  children: [
                    ManipurTheme.pageFrame(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_info != null) ...[
                            AppBannerNotice.success(
                              _info!,
                              onDismiss: () => setState(() => _info = null),
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (_error != null) ...[
                            AppErrorState(message: _error!, onRetry: _dropLat != null ? _fetchQuotes : _loadOrders),
                            const SizedBox(height: 12),
                          ],

                          // Active parcels (highest priority)
                          if (active.isNotEmpty) ...[
                            SectionHeader(title: 'Active deliveries (${active.length})'),
                            const SizedBox(height: 8),
                            ...active.map((o) => _parcelOrderCard(o, isActive: true)),
                            const SizedBox(height: 16),
                          ],

                          // Send a Parcel booking card
                          const SectionHeader(title: 'Send a parcel'),
                          const SizedBox(height: 8),
                          SurfaceCard(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _locationField(
                                  label: 'Pickup address',
                                  value: _pickupLabel,
                                  icon: Icons.radio_button_checked_rounded,
                                  iconColor: ManipurTheme.okGreen,
                                  onTap: () => _pickLocation(isPickup: true),
                                ),
                                const SizedBox(height: 10),
                                _locationField(
                                  label: 'Drop-off address',
                                  value: _dropLabel.isEmpty ? 'Tap to search destination' : _dropLabel,
                                  isPlaceholder: _dropLabel.isEmpty,
                                  icon: Icons.location_on_rounded,
                                  iconColor: ManipurTheme.parcelColor,
                                  onTap: () => _pickLocation(isPickup: false),
                                ),
                                const SizedBox(height: 14),

                                // Quotes / package size tiers
                                if (_loadingQuotes)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 12),
                                    child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
                                  )
                                else if (_quotes.isNotEmpty) ...[
                                  Row(
                                    children: [
                                      Text(
                                        'Distance: ${(_distanceM / 1000).toStringAsFixed(1)} km',
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ManipurTheme.inkSecondary),
                                      ),
                                      const Spacer(),
                                      StatusChip(
                                        label: _availableDrivers > 0
                                            ? '$_availableDrivers courier${_availableDrivers == 1 ? '' : 's'} online'
                                            : 'No couriers online',
                                        foreground: _availableDrivers > 0 ? ManipurTheme.okGreen : ManipurTheme.amber,
                                        background: _availableDrivers > 0 ? ManipurTheme.okBg : ManipurTheme.amberBg,
                                        dense: true,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  ..._quotes.map((q) {
                                    final selected = q.packageSize == _selectedSize;
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Material(
                                        color: selected ? ManipurTheme.parcelBg : ManipurTheme.surface,
                                        borderRadius: BorderRadius.circular(14),
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(14),
                                          onTap: () => setState(() => _selectedSize = q.packageSize),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(14),
                                              border: Border.all(
                                                color: selected ? ManipurTheme.parcelColor : ManipurTheme.border,
                                                width: selected ? 1.5 : 1,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  q.packageSize == 'LARGE'
                                                      ? Icons.local_shipping_rounded
                                                      : (q.packageSize == 'MEDIUM'
                                                          ? Icons.inventory_2_rounded
                                                          : Icons.mail_outline_rounded),
                                                  color: selected ? ManipurTheme.parcelColor : ManipurTheme.muted,
                                                  size: 22,
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        q.label,
                                                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                                                      ),
                                                      Text(
                                                        '${q.weightHint} • ~${q.estimatedMinutes} min',
                                                        style: const TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Text(
                                                  formatInrCompact(q.totalPaise),
                                                  style: TextStyle(
                                                    fontSize: 15.5,
                                                    fontWeight: FontWeight.w900,
                                                    color: selected ? ManipurTheme.parcelColor : ManipurTheme.ink,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                                  const SizedBox(height: 6),
                                ],

                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _senderNameCtrl,
                                        decoration: const InputDecoration(labelText: 'Sender name'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: TextField(
                                        controller: _senderPhoneCtrl,
                                        keyboardType: TextInputType.phone,
                                        decoration: const InputDecoration(labelText: 'Sender phone'),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _recipientNameCtrl,
                                        decoration: const InputDecoration(labelText: 'Recipient name *'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: TextField(
                                        controller: _recipientPhoneCtrl,
                                        keyboardType: TextInputType.phone,
                                        decoration: const InputDecoration(labelText: 'Recipient phone *'),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _descCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'What are you sending?',
                                    hintText: 'e.g. Documents, clothes, gift box',
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _noteCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Drop-off instructions (optional)',
                                    hintText: 'e.g. Call when reaching gate',
                                  ),
                                ),
                                const SizedBox(height: 14),
                                ManipurTheme.gradientButton(
                                  label: _selectedQuote != null
                                      ? 'Book Courier • ${formatInrCompact(_selectedQuote!.totalPaise)} (Cash)'
                                      : 'Book Courier (Cash)',
                                  icon: Icons.send_rounded,
                                  loading: _submitting,
                                  gradient: ManipurTheme.parcelGradient,
                                  onPressed: _submitting ? null : _bookParcel,
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Includes 5% GST • Cash collected at pickup or drop-off. Protected by sender & recipient OTPs.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 11, color: ManipurTheme.muted),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 20),
                          if (_loadingOrders)
                            const SkeletonCardList(count: 2)
                          else if (past.isNotEmpty) ...[
                            SectionHeader(title: 'Past deliveries (${past.length})'),
                            const SizedBox(height: 8),
                            ...past.map((o) => _parcelOrderCard(o, isActive: false)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _locationField({
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
    bool isPlaceholder = false,
    required VoidCallback onTap,
  }) {
    return Material(
      color: ManipurTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ManipurTheme.border),
          ),
          child: Row(
            children: [
              Icon(icon, color: iconColor, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 11, color: ManipurTheme.muted, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 1),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: isPlaceholder ? FontWeight.w500 : FontWeight.w700,
                        color: isPlaceholder ? ManipurTheme.muted : ManipurTheme.ink,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: ManipurTheme.muted, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _parcelOrderCard(ParcelOrderModel o, {required bool isActive}) {
    final isDone = o.status == 'DELIVERED';
    final isFail = o.status == 'CANCELLED' || o.status == 'NO_PROVIDER_AVAILABLE';
    final canCancel = const {'REQUESTED', 'OFFERING_DRIVER', 'DRIVER_ASSIGNED', 'NO_PROVIDER_AVAILABLE'}.contains(o.status);

    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      borderColor: isActive ? ManipurTheme.parcelColor.withValues(alpha: 0.45) : ManipurTheme.border,
      borderWidth: isActive ? 1.3 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${o.orderCode} • ${o.packageSize}',
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                ),
              ),
              StatusChip(
                label: o.status.replaceAll('_', ' '),
                foreground: isDone ? ManipurTheme.okGreen : (isFail ? ManipurTheme.danger : ManipurTheme.parcelColor),
                background: isDone ? ManipurTheme.okBg : (isFail ? ManipurTheme.dangerBg : ManipurTheme.parcelBg),
                dense: true,
              ),
            ],
          ),
          if (isActive) ...[
            const SizedBox(height: 10),
            OrderStepTracker(
              steps: const ['Requested', 'Assigned', 'Picked up', 'Delivered'],
              activeIndex: _stepIndex(o.status),
              activeColor: ManipurTheme.parcelColor,
            ),
          ],
          const SizedBox(height: 10),
          ManipurTheme.routeTimeline(pickup: o.pickupLabel, drop: o.dropLabel),
          const SizedBox(height: 8),
          Text(
            '${o.packageDesc.isNotEmpty ? '${o.packageDesc} • ' : ''}To: ${o.recipientName} (${o.recipientPhone}) • ${formatInrCompact(o.totalPaise)}',
            style: const TextStyle(fontSize: 12, color: ManipurTheme.muted),
          ),
          if (isActive) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: ManipurTheme.parcelBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: ManipurTheme.amberBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Pickup OTP (sender)', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: ManipurTheme.parcelColor)),
                        Text(o.pickupOtp, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 2, color: ManipurTheme.ink)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: ManipurTheme.surfaceSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: ManipurTheme.infoBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Delivery OTP (recipient)', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: ManipurTheme.primaryBlue)),
                        Text(o.deliveryOtp, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 2, color: ManipurTheme.ink)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (o.driver != null) ...[
            const SizedBox(height: 8),
            Text(
              'Courier: ${o.driver!['full_name']} • ${o.driver!['plate_number']}',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ManipurTheme.primaryBlue),
            ),
          ],
          if (canCancel) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: ManipurTheme.danger),
                onPressed: () => _confirmCancel(o),
                child: const Text('Cancel Parcel', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
