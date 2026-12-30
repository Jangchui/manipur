import 'dart:async';
import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

/// End-to-end Food Delivery screen backed by real `/api/v1/food/*` APIs.
class FoodDeliveryScreen extends StatefulWidget {
  final ManipurApiClient api;
  final ManipurStrings strings;
  final bool foodEnabled;
  final double deliveryLat;
  final double deliveryLng;
  final String deliveryLabel;

  const FoodDeliveryScreen({
    super.key,
    required this.api,
    required this.strings,
    required this.foodEnabled,
    this.deliveryLat = 24.8074,
    this.deliveryLng = 93.9410,
    this.deliveryLabel = 'Imphal, Manipur',
  });

  @override
  State<FoodDeliveryScreen> createState() => _FoodDeliveryScreenState();
}

class _FoodDeliveryScreenState extends State<FoodDeliveryScreen> {
  final _searchCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  List<FoodOutletModel> _outlets = [];
  List<FoodOrderModel> _orders = [];
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    if (widget.foodEnabled) {
      _loadAll();
      _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) => _loadOrdersSilent());
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Future.wait([
        widget.api.getFoodOutletModels(),
        widget.api.getFoodOrders(),
      ]);
      if (!mounted) return;
      setState(() {
        _outlets = res[0] as List<FoodOutletModel>;
        _orders = res[1] as List<FoodOrderModel>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _loadOrdersSilent() async {
    try {
      final orders = await widget.api.getFoodOrders();
      if (mounted) setState(() => _orders = orders);
    } catch (_) {}
  }

  Future<void> _openMenu(FoodOutletModel outlet) async {
    final placed = await Navigator.of(context).push<FoodOrderModel>(
      MaterialPageRoute(
        builder: (_) => _OutletMenuScreen(
          api: widget.api,
          outlet: outlet,
          deliveryLat: widget.deliveryLat,
          deliveryLng: widget.deliveryLng,
          deliveryLabel: widget.deliveryLabel,
        ),
      ),
    );
    if (placed != null) {
      await _loadAll();
    }
  }

  (Color, Color, String) _orderBadge(String st) {
    switch (st) {
      case 'DELIVERED':
        return (ManipurTheme.okGreen, ManipurTheme.okBg, 'Delivered');
      case 'REJECTED':
      case 'CANCELLED':
        return (ManipurTheme.danger, ManipurTheme.dangerBg, st == 'REJECTED' ? 'Rejected' : 'Cancelled');
      case 'PICKED_UP':
        return (ManipurTheme.transitColor, ManipurTheme.transitBg, 'On the way');
      case 'READY_FOR_PICKUP':
        return (ManipurTheme.okGreen, ManipurTheme.okBg, 'Ready');
      case 'DRIVER_ASSIGNED':
        return (ManipurTheme.primaryBlue, ManipurTheme.rideBg, 'Driver assigned');
      case 'OFFERING_DRIVER':
        return (ManipurTheme.primaryBlue, ManipurTheme.rideBg, 'Finding driver');
      case 'ACCEPTED_PREPARING':
        return (ManipurTheme.foodColor, ManipurTheme.foodBg, 'Preparing');
      default:
        return (ManipurTheme.amber, ManipurTheme.amberBg, 'Order placed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _outlets.where((o) {
      if (q.isEmpty) return true;
      return o.name.toLowerCase().contains(q) || o.cuisine.toLowerCase().contains(q);
    }).toList();
    final activeOrders = _orders
        .where((o) => !const {'DELIVERED', 'REJECTED', 'CANCELLED'}.contains(o.status))
        .toList();
    final pastOrders = _orders
        .where((o) => const {'DELIVERED', 'REJECTED', 'CANCELLED'}.contains(o.status))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.strings.foodDelivery),
        flexibleSpace: ManipurTheme.gradientAppBarBackground(),
        actions: [
          if (widget.foodEnabled)
            IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _loadAll),
        ],
      ),
      body: ManipurTheme.gradientScaffoldBody(
        child: RefreshIndicator(
          onRefresh: widget.foodEnabled ? _loadAll : () async {},
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              ManipurTheme.pageFrame(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!widget.foodEnabled)
                      const AppEmptyState(
                        icon: Icons.restaurant_outlined,
                        title: 'Food delivery is currently disabled',
                        message: 'This service is turned off on the server right now.',
                        accentColor: ManipurTheme.foodColor,
                        accentBg: ManipurTheme.foodBg,
                      )
                    else ...[
                      if (activeOrders.isNotEmpty) ...[
                        const SectionHeader(title: 'Active food orders'),
                        const SizedBox(height: 8),
                        ...activeOrders.map(_orderCard),
                        const SizedBox(height: 16),
                      ],
                      TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'Search restaurants or cuisines…',
                          prefixIcon: Icon(Icons.search_rounded, color: ManipurTheme.foodColor),
                          fillColor: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const SectionHeader(title: 'Restaurants'),
                      const SizedBox(height: 10),
                      if (_loading)
                        const SkeletonCardList(count: 3)
                      else if (_error != null)
                        AppErrorState(message: _error!, onRetry: _loadAll)
                      else if (filtered.isEmpty)
                        AppEmptyState(
                          icon: Icons.storefront_outlined,
                          title: 'No restaurants available right now',
                          message: 'Verified FSSAI-approved restaurants will appear here once added.',
                          actionLabel: 'Refresh',
                          onAction: _loadAll,
                          accentColor: ManipurTheme.foodColor,
                          accentBg: ManipurTheme.foodBg,
                        )
                      else
                        ...filtered.map(_outletCard),
                      if (pastOrders.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        const SectionHeader(title: 'Past food orders'),
                        const SizedBox(height: 8),
                        ...pastOrders.take(5).map(_orderCard),
                      ],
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

  int _stepIndex(String status) {
    switch (status) {
      case 'PLACED':
        return 0;
      case 'ACCEPTED_PREPARING':
        return 1;
      case 'OFFERING_DRIVER':
      case 'DRIVER_ASSIGNED':
      case 'READY_FOR_PICKUP':
        return 2;
      case 'PICKED_UP':
        return 3;
      case 'DELIVERED':
        return 4;
      default:
        return 0;
    }
  }

  Future<void> _confirmCancel(FoodOrderModel o) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel food order?'),
        content: Text('Cancel ${o.orderCode} from ${o.outletName}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep order')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ManipurTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel order'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await widget.api.cancelFoodOrder(o.id);
      await _loadOrdersSilent();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Widget _orderCard(FoodOrderModel o) {
    final (fg, bg, label) = _orderBadge(o.status);
    final itemsText = o.items.map((i) => '${i['qty']}× ${i['name']}').join(', ');
    final isActive = !const {'DELIVERED', 'REJECTED', 'CANCELLED'}.contains(o.status);
    final canCancel = !const {'PICKED_UP', 'DELIVERED', 'REJECTED', 'CANCELLED'}.contains(o.status);
    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      borderColor: isActive ? ManipurTheme.foodColor.withValues(alpha: 0.35) : ManipurTheme.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${o.outletName} • ${o.orderCode}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                ),
              ),
              StatusChip(label: label, foreground: fg, background: bg, dense: true),
            ],
          ),
          if (isActive) ...[
            const SizedBox(height: 12),
            OrderStepTracker(
              steps: const ['Placed', 'Prep', 'Driver', 'On way', 'Done'],
              activeIndex: _stepIndex(o.status),
              activeColor: ManipurTheme.foodColor,
            ),
          ],
          const SizedBox(height: 10),
          Text(itemsText, style: const TextStyle(fontSize: 12.5, color: ManipurTheme.inkSecondary)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Prep ~${o.confirmedPrepMin ?? o.estimatedPrepMin} min • OTP: ${o.pickupOtp}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ManipurTheme.muted),
              ),
              Text(formatInrCompact(o.totalPaise), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ],
          ),
          if (o.driver != null) ...[
            const SizedBox(height: 6),
            Text(
              'Driver: ${o.driver!['full_name']} (${o.driver!['plate_number']})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ManipurTheme.primaryBlue),
            ),
          ],
          if (canCancel) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _confirmCancel(o),
                style: TextButton.styleFrom(foregroundColor: ManipurTheme.danger),
                child: const Text('Cancel order', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _outletCard(FoodOutletModel o) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _openMenu(o),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ManipurTheme.border),
              boxShadow: ManipurTheme.softShadow(),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: ManipurTheme.foodBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.restaurant_menu_rounded, color: ManipurTheme.foodColor, size: 26),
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
                              o.name,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                            ),
                          ),
                          StatusChip(
                            label: o.isOpen ? 'OPEN' : 'CLOSED',
                            foreground: o.isOpen ? ManipurTheme.okGreen : ManipurTheme.danger,
                            background: o.isOpen ? ManipurTheme.okBg : ManipurTheme.dangerBg,
                            dense: true,
                          ),
                        ],
                      ),
                      if (o.cuisine.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(o.cuisine, style: const TextStyle(fontSize: 12.5, color: ManipurTheme.muted)),
                      ],
                      const SizedBox(height: 5),
                      Text(
                        '${o.openTime}–${o.closeTime} • ~${o.defaultPrepMinutes} min prep • ${o.inStockItemCount} items',
                        style: const TextStyle(fontSize: 11.5, color: ManipurTheme.inkSecondary, fontWeight: FontWeight.w600),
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
  }
}

class _OutletMenuScreen extends StatefulWidget {
  final ManipurApiClient api;
  final FoodOutletModel outlet;
  final double deliveryLat;
  final double deliveryLng;
  final String deliveryLabel;

  const _OutletMenuScreen({
    required this.api,
    required this.outlet,
    required this.deliveryLat,
    required this.deliveryLng,
    required this.deliveryLabel,
  });

  @override
  State<_OutletMenuScreen> createState() => _OutletMenuScreenState();
}

class _OutletMenuScreenState extends State<_OutletMenuScreen> {
  bool _loading = true;
  bool _ordering = false;
  String? _error;
  List<MenuItemModel> _items = [];
  final Map<String, int> _qty = {};
  bool _vegOnly = false;
  String _selectedCategory = 'All';

  @override
  void initState() {
    super.initState();
    _loadMenu();
  }

  Future<void> _loadMenu() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (_, items) = await widget.api.getFoodOutletMenu(widget.outlet.id);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> get _cartPayload => _qty.entries
      .where((e) => e.value > 0)
      .map((e) => {'menuItemId': e.key, 'qty': e.value})
      .toList();

  int get _cartCount => _qty.values.fold(0, (a, b) => a + b);

  int get _cartSubtotal {
    var total = 0;
    for (final it in _items) {
      total += it.pricePaise * (_qty[it.id] ?? 0);
    }
    return total;
  }

  void _changeQty(MenuItemModel it, int delta) {
    final next = ((_qty[it.id] ?? 0) + delta).clamp(0, 20);
    setState(() {
      if (next == 0) {
        _qty.remove(it.id);
      } else {
        _qty[it.id] = next;
      }
    });
  }

  Future<void> _openCheckout() async {
    if (_cartPayload.isEmpty) return;
    try {
      final q = await widget.api.getFoodQuote(
        outletId: widget.outlet.id,
        items: _cartPayload,
        deliveryLat: widget.deliveryLat,
        deliveryLng: widget.deliveryLng,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Checkout • ${widget.outlet.name}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('Deliver to: ${widget.deliveryLabel}', style: const TextStyle(fontSize: 12.5, color: ManipurTheme.muted)),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: ManipurTheme.foodBg, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    'Est. kitchen prep: ~${q['estimatedPrepMin']} min • Total ETA: ~${q['estimatedDeliveryMin']} min',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ManipurTheme.foodColor),
                  ),
                ),
                const SizedBox(height: 12),
                _line('Items subtotal', formatInr((q['subtotalPaise'] as num).toInt())),
                _line('Packaging', formatInr((q['packagingPaise'] as num).toInt())),
                _line('Delivery fee', formatInr((q['deliveryFeePaise'] as num).toInt())),
                _line('GST (5% Sec 9(5))', formatInr((q['gstPaise'] as num).toInt())),
                const Divider(height: 18),
                _line('Total (Cash)', formatInr((q['totalPaise'] as num).toInt()), bold: true),
                const SizedBox(height: 16),
                ManipurTheme.gradientButton(
                  label: 'Place Order (Cash)',
                  icon: Icons.check_circle_rounded,
                  loading: _ordering,
                  gradient: ManipurTheme.foodGradient,
                  onPressed: _ordering
                      ? null
                      : () async {
                          setState(() => _ordering = true);
                          try {
                            final order = await widget.api.placeFoodOrder(
                              outletId: widget.outlet.id,
                              items: _cartPayload,
                              deliveryLabel: widget.deliveryLabel,
                              deliveryLat: widget.deliveryLat,
                              deliveryLng: widget.deliveryLng,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) Navigator.of(context).pop(order);
                          } catch (e) {
                            setState(() => _ordering = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                            }
                          }
                        },
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Widget _line(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: TextStyle(fontSize: bold ? 15 : 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: bold ? ManipurTheme.ink : ManipurTheme.muted)),
            Text(v, style: TextStyle(fontSize: bold ? 16 : 13.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: ManipurTheme.ink)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final allCategories = ['All', ...{for (final it in _items) it.category}];
    final filteredItems = _items.where((it) {
      if (_vegOnly && !it.isVeg) return false;
      if (_selectedCategory != 'All' && it.category != _selectedCategory) return false;
      return true;
    }).toList();
    final grouped = <String, List<MenuItemModel>>{};
    for (final it in filteredItems) {
      grouped.putIfAbsent(it.category, () => []).add(it);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.outlet.name),
        flexibleSpace: ManipurTheme.gradientAppBarBackground(),
      ),
      body: ManipurTheme.gradientScaffoldBody(
        child: _loading
            ? const Padding(padding: EdgeInsets.all(16), child: SkeletonCardList(count: 4))
            : _error != null
                ? Padding(padding: const EdgeInsets.all(16), child: AppErrorState(message: _error!, onRetry: _loadMenu))
                : _items.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: AppEmptyState(
                          icon: Icons.restaurant_menu_outlined,
                          title: 'Menu is empty',
                          message: 'This restaurant has not uploaded menu items yet.',
                          accentColor: ManipurTheme.foodColor,
                          accentBg: ManipurTheme.foodBg,
                        ),
                      )
                    : ListView(
                        padding: EdgeInsets.fromLTRB(16, 16, 16, _cartCount > 0 ? 96 : 28),
                        children: [
                          ManipurTheme.pageFrame(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      FilterChip(
                                        selected: _vegOnly,
                                        onSelected: (v) => setState(() => _vegOnly = v),
                                        avatar: const VegDot(isVeg: true, size: 13),
                                        label: const Text('Veg only'),
                                        labelStyle: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: _vegOnly ? ManipurTheme.okGreen : ManipurTheme.ink,
                                        ),
                                        selectedColor: ManipurTheme.okBg,
                                        backgroundColor: Colors.white,
                                        side: BorderSide(color: _vegOnly ? ManipurTheme.okGreen : ManipurTheme.border),
                                        showCheckmark: false,
                                      ),
                                      const SizedBox(width: 8),
                                      ...allCategories.map((cat) {
                                        final selected = _selectedCategory == cat;
                                        return Padding(
                                          padding: const EdgeInsets.only(right: 8),
                                          child: ChoiceChip(
                                            selected: selected,
                                            onSelected: (_) => setState(() => _selectedCategory = cat),
                                            label: Text(cat),
                                            labelStyle: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: selected ? Colors.white : ManipurTheme.ink,
                                            ),
                                            selectedColor: ManipurTheme.foodColor,
                                            backgroundColor: Colors.white,
                                            side: BorderSide(color: selected ? ManipurTheme.foodColor : ManipurTheme.border),
                                            showCheckmark: false,
                                          ),
                                        );
                                      }),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                if (filteredItems.isEmpty)
                                  const AppEmptyState(
                                    icon: Icons.filter_list_off_rounded,
                                    title: 'No matching items',
                                    message: 'Try clearing the Veg-only or category filter.',
                                    accentColor: ManipurTheme.foodColor,
                                    accentBg: ManipurTheme.foodBg,
                                  )
                                else
                                  ...grouped.entries.expand((entry) {
                                    return [
                                      SectionHeader(title: entry.key),
                                      const SizedBox(height: 8),
                                      ...entry.value.map(_menuCard),
                                      const SizedBox(height: 12),
                                    ];
                                  }),
                              ],
                            ),
                          ),
                        ],
                      ),
      ),
      bottomNavigationBar: _cartCount > 0
          ? Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: ManipurTheme.border)),
              ),
              child: SafeArea(
                top: false,
                child: ManipurTheme.gradientButton(
                  label: '$_cartCount item${_cartCount == 1 ? '' : 's'} • ${formatInrCompact(_cartSubtotal)} — Checkout',
                  icon: Icons.shopping_bag_outlined,
                  gradient: ManipurTheme.foodGradient,
                  onPressed: widget.outlet.isOpen ? _openCheckout : null,
                ),
              ),
            )
          : null,
    );
  }

  Widget _menuCard(MenuItemModel it) {
    final q = _qty[it.id] ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ManipurTheme.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    VegDot(isVeg: it.isVeg),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        it.name,
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                      ),
                    ),
                  ],
                ),
                if (it.description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(it.description, style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(formatInrCompact(it.pricePaise), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                    const SizedBox(width: 10),
                    StatusChip(
                      label: '~${it.prepMinutes} min',
                      foreground: ManipurTheme.foodColor,
                      background: ManipurTheme.foodBg,
                      dense: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (!it.inStock)
            const StatusChip(label: 'Sold out', foreground: ManipurTheme.muted, background: ManipurTheme.moreBg, dense: true)
          else if (q == 0)
            OutlinedButton(
              onPressed: widget.outlet.isOpen ? () => _changeQty(it, 1) : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: ManipurTheme.foodColor,
                side: const BorderSide(color: ManipurTheme.foodColor),
                minimumSize: const Size(64, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: const Text('Add', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () => _changeQty(it, -1),
                  icon: const Icon(Icons.remove_circle_outline, color: ManipurTheme.foodColor),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  padding: EdgeInsets.zero,
                ),
                Text('$q', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                IconButton(
                  onPressed: () => _changeQty(it, 1),
                  icon: const Icon(Icons.add_circle_outline, color: ManipurTheme.foodColor),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
