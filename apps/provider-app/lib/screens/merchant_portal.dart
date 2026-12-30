import 'dart:async';
import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

/// Complete self-service Restaurant Portal hosted inside the Partner App.
/// Shown automatically when a `MERCHANT_OWNER` or `MERCHANT_STAFF` signs in or registers.
class MerchantPortalShell extends StatefulWidget {
  final ManipurApiClient api;
  final ManipurStrings strings;
  final VoidCallback onToggleLocale;
  final VoidCallback onLogout;

  const MerchantPortalShell({
    super.key,
    required this.api,
    required this.strings,
    required this.onToggleLocale,
    required this.onLogout,
  });

  @override
  State<MerchantPortalShell> createState() => _MerchantPortalShellState();
}

class _MerchantPortalShellState extends State<MerchantPortalShell> {
  int _tabIndex = 0;
  bool _loading = true;
  bool _syncing = false;
  String? _error;
  String? _info;
  Timer? _timer;

  List<Map<String, dynamic>> _outlets = [];
  String? _selectedOutletId;
  List<MenuItemModel> _menuItems = [];
  List<FoodOrderModel> _orders = [];
  String _orderFilter = 'ALL';
  String _menuQuery = '';
  String _menuCategory = 'ALL';
  bool _vegOnly = false;
  final _menuSearchCtrl = TextEditingController();

  final _openTimeCtrl = TextEditingController(text: '09:00');
  final _closeTimeCtrl = TextEditingController(text: '21:30');
  final _prepCtrl = TextEditingController(text: '20');
  final _pkgCtrl = TextEditingController(text: '10');
  bool _savingSettings = false;

  Map<String, dynamic>? get _selectedOutlet {
    if (_outlets.isEmpty) return null;
    for (final o in _outlets) {
      if (o['id'] == _selectedOutletId) return o;
    }
    return _outlets.first;
  }

  @override
  void initState() {
    super.initState();
    _loadAll(initial: true);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _loadOrdersSilent());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _menuSearchCtrl.dispose();
    _openTimeCtrl.dispose();
    _closeTimeCtrl.dispose();
    _prepCtrl.dispose();
    _pkgCtrl.dispose();
    super.dispose();
  }

  void _syncOutletControllers(Map<String, dynamic> o) {
    _openTimeCtrl.text = '${o['openTime'] ?? '09:00'}';
    _closeTimeCtrl.text = '${o['closeTime'] ?? '21:30'}';
    _prepCtrl.text = '${o['defaultPrepMinutes'] ?? 20}';
    final pkgPaise = (o['packagingPaise'] as num?)?.toInt() ?? 0;
    _pkgCtrl.text = (pkgPaise / 100).toStringAsFixed(pkgPaise % 100 == 0 ? 0 : 2);
  }

  Future<void> _loadAll({bool initial = false}) async {
    if (initial) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final outlets = await widget.api.getMerchantOutlets();
      String? oid = _selectedOutletId;
      if (oid == null || !outlets.any((o) => o['id'] == oid)) {
        oid = outlets.isNotEmpty ? '${outlets.first['id']}' : null;
      }
      List<MenuItemModel> items = [];
      List<FoodOrderModel> orders = [];
      if (oid != null) {
        final results = await Future.wait([
          widget.api.getMerchantOutletMenu(oid),
          widget.api.getMerchantOrders(outletId: oid),
        ]);
        items = (results[0] as (Map<String, dynamic>, List<MenuItemModel>)).$2;
        orders = results[1] as List<FoodOrderModel>;
      }
      if (!mounted) return;
      setState(() {
        _outlets = outlets;
        _selectedOutletId = oid;
        _menuItems = items;
        _orders = orders;
        _loading = false;
        _error = null;
        final sel = _selectedOutlet;
        if (sel != null) _syncOutletControllers(sel);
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
    if (_syncing || _selectedOutletId == null) return;
    _syncing = true;
    try {
      final orders = await widget.api.getMerchantOrders(outletId: _selectedOutletId);
      if (mounted) setState(() => _orders = orders);
    } catch (_) {
    } finally {
      _syncing = false;
    }
  }

  Future<void> _acceptOrder(FoodOrderModel o, int prepMin) async {
    try {
      await widget.api.acceptMerchantOrder(o.id, prepMinutes: prepMin);
      if (mounted) {
        setState(() {
          _info = 'Accepted ${o.orderCode} (${prepMin}m prep — driver notified via JIT timing).';
          _error = null;
        });
      }
      await _loadOrdersSilent();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _rejectOrder(FoodOrderModel o) async {
    try {
      await widget.api.rejectMerchantOrder(o.id);
      if (mounted) {
        setState(() {
          _info = 'Rejected ${o.orderCode}.';
          _error = null;
        });
      }
      await _loadOrdersSilent();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _markReady(FoodOrderModel o) async {
    try {
      await widget.api.markMerchantOrderReady(o.id);
      if (mounted) {
        setState(() {
          _info = '${o.orderCode} marked ready — driver dispatch triggered!';
          _error = null;
        });
      }
      await _loadOrdersSilent();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _toggleOutletOpen(bool isOpen) async {
    final oid = _selectedOutletId;
    if (oid == null) return;
    try {
      await widget.api.updateOutletStatus(oid, isOpen: isOpen);
      setState(() => _info = isOpen ? 'Restaurant is now OPEN.' : 'Restaurant is now CLOSED.');
      await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _saveTiming() async {
    final oid = _selectedOutletId;
    if (oid == null) return;
    setState(() => _savingSettings = true);
    try {
      final prep = int.tryParse(_prepCtrl.text.trim()) ?? 20;
      final pkgRs = double.tryParse(_pkgCtrl.text.trim()) ?? 10;
      await widget.api.updateOutletStatus(
        oid,
        openTime: _openTimeCtrl.text.trim(),
        closeTime: _closeTimeCtrl.text.trim(),
        defaultPrepMinutes: prep,
        packagingPaise: (pkgRs * 100).round(),
      );
      if (mounted) {
        setState(() {
          _savingSettings = false;
          _info = 'Operating hours & prep time saved.';
          _error = null;
        });
      }
      await _loadAll();
    } catch (e) {
      if (mounted) {
        setState(() {
          _savingSettings = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _openAddItemDialog() async {
    final oid = _selectedOutletId;
    if (oid == null) return;
    final res = await showDialog<_MenuItemFormResult>(
      context: context,
      builder: (_) => _MenuItemDialog(title: 'Add Menu Item'),
    );
    if (res == null) return;
    try {
      await widget.api.addMerchantMenuItem(
        oid,
        name: res.name,
        category: res.category,
        priceRs: res.priceRs,
        prepMinutes: res.prepMinutes,
        description: res.description,
        isVeg: res.isVeg,
      );
      if (mounted) setState(() => _info = 'Added "${res.name}" to menu.');
      await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _openEditItemDialog(MenuItemModel item) async {
    final oid = _selectedOutletId;
    if (oid == null) return;
    final res = await showDialog<_MenuItemFormResult>(
      context: context,
      builder: (_) => _MenuItemDialog(
        title: 'Edit ${item.name}',
        existing: item,
      ),
    );
    if (res == null) return;
    try {
      await widget.api.updateMerchantMenuItem(
        oid,
        item.id,
        pricePaise: (res.priceRs * 100).round(),
        prepMinutes: res.prepMinutes,
      );
      if (mounted) setState(() => _info = 'Updated "${item.name}".');
      await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _openCsvDialog() async {
    final oid = _selectedOutletId;
    if (oid == null) return;
    final csvText = await showDialog<String>(
      context: context,
      builder: (_) => const _CsvImportDialog(),
    );
    if (csvText == null || csvText.trim().isEmpty) return;
    var payload = csvText.trim();
    if (!payload.toLowerCase().startsWith('name,')) {
      payload = 'name,category,price_rs,prep_minutes,is_veg,description\n$payload';
    }
    try {
      final res = await widget.api.uploadMerchantMenuCsv(oid, payload);
      final count = (res['imported'] as num?)?.toInt() ?? 0;
      if (mounted) setState(() => _info = 'Imported $count menu item(s) from CSV.');
      await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _toggleItemStock(MenuItemModel item, bool inStock) async {
    final oid = _selectedOutletId;
    if (oid == null) return;
    try {
      await widget.api.updateMerchantMenuItem(oid, item.id, inStock: inStock);
      await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _deleteItem(MenuItemModel item) async {
    final oid = _selectedOutletId;
    if (oid == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete menu item?'),
        content: Text('Remove "${item.name}" from your menu? Customers will no longer be able to order it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ManipurTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.deleteMerchantMenuItem(oid, item.id);
      if (mounted) setState(() => _info = 'Deleted "${item.name}".');
      await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 760;
    final newCount = _orders.where((o) => o.status == 'PLACED').length;

    Widget ordersIcon(bool selected) {
      final icon = Icon(
        selected ? Icons.receipt_long_rounded : Icons.receipt_long_outlined,
        color: selected ? ManipurTheme.foodColor : null,
      );
      if (newCount == 0) return icon;
      return Badge(
        label: Text('$newCount'),
        backgroundColor: ManipurTheme.foodColor,
        child: icon,
      );
    }

    final tabs = [
      _buildOrdersTab(),
      _buildMenuTab(),
      _buildSettingsTab(),
    ];

    final content = _loading
        ? const Padding(padding: EdgeInsets.all(16), child: SkeletonCardList(count: 3))
        : IndexedStack(index: _tabIndex, children: tabs);

    if (isWide) {
      return Scaffold(
        backgroundColor: ManipurTheme.surface,
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: _tabIndex,
                onDestinationSelected: (i) => setState(() => _tabIndex = i),
                backgroundColor: Colors.white,
                indicatorColor: ManipurTheme.foodBg,
                labelType: NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 16),
                  child: ManipurTheme.brandLogo(size: 40, padding: 3, shadow: false),
                ),
                destinations: [
                  NavigationRailDestination(
                    icon: ordersIcon(false),
                    selectedIcon: ordersIcon(true),
                    label: const Text('Orders'),
                  ),
                  const NavigationRailDestination(
                    icon: Icon(Icons.restaurant_menu_outlined),
                    selectedIcon: Icon(Icons.restaurant_menu_rounded, color: ManipurTheme.foodColor),
                    label: Text('Menu'),
                  ),
                  const NavigationRailDestination(
                    icon: Icon(Icons.storefront_outlined),
                    selectedIcon: Icon(Icons.storefront_rounded, color: ManipurTheme.foodColor),
                    label: Text('Settings'),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: content),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: ManipurTheme.surface,
      body: SafeArea(bottom: false, child: content),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: ManipurTheme.border)),
        ),
        child: NavigationBar(
          selectedIndex: _tabIndex,
          indicatorColor: ManipurTheme.foodBg,
          onDestinationSelected: (i) => setState(() => _tabIndex = i),
          destinations: [
            NavigationDestination(icon: ordersIcon(false), selectedIcon: ordersIcon(true), label: 'Orders'),
            const NavigationDestination(
              icon: Icon(Icons.restaurant_menu_outlined),
              selectedIcon: Icon(Icons.restaurant_menu_rounded, color: ManipurTheme.foodColor),
              label: 'Menu',
            ),
            const NavigationDestination(
              icon: Icon(Icons.storefront_outlined),
              selectedIcon: Icon(Icons.storefront_rounded, color: ManipurTheme.foodColor),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(String title, String subtitle) {
    final outlet = _selectedOutlet;
    final isOpen = outlet?['isOpen'] == true;
    return Row(
      children: [
        ManipurTheme.brandLogo(size: 40, padding: 3, shadow: false),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
            ],
          ),
        ),
        StatusChip(
          label: isOpen ? 'OPEN' : 'CLOSED',
          foreground: isOpen ? ManipurTheme.okGreen : ManipurTheme.danger,
          background: isOpen ? ManipurTheme.okBg : ManipurTheme.dangerBg,
          dense: true,
        ),
      ],
    );
  }

  Widget _buildAlerts() {
    return Column(
      children: [
        if (_info != null) ...[
          AppBannerNotice.success(
            _info!,
            onDismiss: () => setState(() => _info = null),
          ),
          const SizedBox(height: 10),
        ],
        if (_error != null) ...[
          AppErrorState(message: _error!, onRetry: _loadAll),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  bool _matchesOrderFilter(FoodOrderModel o) {
    switch (_orderFilter) {
      case 'NEW':
        return o.status == 'PLACED';
      case 'ACTIVE':
        return const {
          'ACCEPTED_PREPARING',
          'OFFERING_DRIVER',
          'DRIVER_ASSIGNED',
          'READY_FOR_PICKUP',
          'PICKED_UP',
        }.contains(o.status);
      case 'DONE':
        return const {'DELIVERED', 'REJECTED', 'CANCELLED'}.contains(o.status);
      default:
        return true;
    }
  }

  Widget _buildOrdersTab() {
    final outlet = _selectedOutlet;
    final outletName = '${outlet?['name'] ?? 'Restaurant Portal'}';
    final hours = '${outlet?['openTime'] ?? '09:00'}–${outlet?['closeTime'] ?? '21:30'}';
    final newCount = _orders.where((o) => o.status == 'PLACED').length;
    final activeCount = _orders.where((o) => const {
          'ACCEPTED_PREPARING',
          'OFFERING_DRIVER',
          'DRIVER_ASSIGNED',
          'READY_FOR_PICKUP',
          'PICKED_UP',
        }.contains(o.status)).length;
    final filtered = _orders.where(_matchesOrderFilter).toList();
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          ManipurTheme.pageFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(outletName, 'Kitchen Orders • $hours'),
                const SizedBox(height: 14),
                _buildAlerts(),
                if (_orders.isNotEmpty) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ('ALL', 'All (${_orders.length})'),
                        ('NEW', 'New ($newCount)'),
                        ('ACTIVE', 'Active ($activeCount)'),
                        ('DONE', 'Done'),
                      ].map((entry) {
                        final selected = _orderFilter == entry.$1;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(entry.$2),
                            selected: selected,
                            onSelected: (_) => setState(() => _orderFilter = entry.$1),
                            selectedColor: ManipurTheme.foodColor,
                            backgroundColor: Colors.white,
                            side: BorderSide(color: selected ? ManipurTheme.foodColor : ManipurTheme.border),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: selected ? Colors.white : ManipurTheme.ink,
                            ),
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (filtered.isEmpty)
                  AppEmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: _orders.isEmpty ? 'No orders yet' : 'No orders in this filter',
                    message: _orders.isEmpty
                        ? 'New customer food orders will appear here automatically every few seconds.'
                        : 'Try switching filter tabs to view other orders.',
                    accentColor: ManipurTheme.foodColor,
                    accentBg: ManipurTheme.foodBg,
                  )
                else
                  ...filtered.map((o) => _MerchantOrderCard(
                        order: o,
                        onAccept: (prepMin) => _acceptOrder(o, prepMin),
                        onReject: () => _rejectOrder(o),
                        onMarkReady: () => _markReady(o),
                      )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuTab() {
    final outlet = _selectedOutlet;
    final outletName = '${outlet?['name'] ?? 'Menu'}';
    final categories = <String>{for (final it in _menuItems) it.category}.toList()..sort();
    final q = _menuQuery.trim().toLowerCase();
    final filteredItems = _menuItems.where((it) {
      if (_vegOnly && !it.isVeg) return false;
      if (_menuCategory != 'ALL' && it.category != _menuCategory) return false;
      if (q.isNotEmpty && !it.name.toLowerCase().contains(q) && !it.description.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
    final grouped = <String, List<MenuItemModel>>{};
    for (final it in filteredItems) {
      grouped.putIfAbsent(it.category, () => []).add(it);
    }

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          ManipurTheme.pageFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader('Menu & Prep Times', '$outletName • ${_menuItems.length} items'),
                const SizedBox(height: 14),
                _buildAlerts(),
                Row(
                  children: [
                    Expanded(
                      child: ManipurTheme.gradientButton(
                        label: 'Add Item',
                        icon: Icons.add_rounded,
                        height: 46,
                        gradient: ManipurTheme.foodGradient,
                        onPressed: _openAddItemDialog,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ManipurTheme.foodColor,
                          side: const BorderSide(color: ManipurTheme.foodColor),
                          minimumSize: const Size.fromHeight(46),
                        ),
                        onPressed: _openCsvDialog,
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        label: const Text('Import CSV'),
                      ),
                    ),
                  ],
                ),
                if (_menuItems.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _menuSearchCtrl,
                    onChanged: (v) => setState(() => _menuQuery = v),
                    decoration: InputDecoration(
                      hintText: 'Search dishes or descriptions...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20, color: ManipurTheme.muted),
                      suffixIcon: _menuQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _menuSearchCtrl.clear();
                                setState(() => _menuQuery = '');
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            avatar: const VegDot(isVeg: true, size: 13),
                            label: const Text('Veg only'),
                            selected: _vegOnly,
                            onSelected: (v) => setState(() => _vegOnly = v),
                            selectedColor: ManipurTheme.okBg,
                            checkmarkColor: ManipurTheme.okGreen,
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                        ...['ALL', ...categories].map((cat) {
                          final selected = _menuCategory == cat;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(cat == 'ALL' ? 'All (${_menuItems.length})' : cat),
                              selected: selected,
                              onSelected: (_) => setState(() => _menuCategory = cat),
                              selectedColor: ManipurTheme.foodColor,
                              backgroundColor: Colors.white,
                              side: BorderSide(color: selected ? ManipurTheme.foodColor : ManipurTheme.border),
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: selected ? Colors.white : ManipurTheme.ink,
                              ),
                              showCheckmark: false,
                              visualDensity: VisualDensity.compact,
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (_menuItems.isEmpty)
                  AppEmptyState(
                    icon: Icons.restaurant_menu_outlined,
                    title: 'No menu items yet',
                    message: 'Add dishes with preparation times or paste a CSV menu list.',
                    actionLabel: 'Add first item',
                    onAction: _openAddItemDialog,
                    accentColor: ManipurTheme.foodColor,
                    accentBg: ManipurTheme.foodBg,
                  )
                else if (grouped.isEmpty)
                  AppEmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'No matching dishes',
                    message: 'Try clearing your search or category filter.',
                    actionLabel: 'Reset filters',
                    onAction: () {
                      _menuSearchCtrl.clear();
                      setState(() {
                        _menuQuery = '';
                        _menuCategory = 'ALL';
                        _vegOnly = false;
                      });
                    },
                    accentColor: ManipurTheme.foodColor,
                    accentBg: ManipurTheme.foodBg,
                  )
                else
                  ...grouped.entries.expand((entry) {
                    return [
                      SectionHeader(title: entry.key),
                      const SizedBox(height: 8),
                      ...entry.value.map((it) => SurfaceCard(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            radius: 16,
                            elevated: false,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    VegDot(isVeg: it.isVeg),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        it.name,
                                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                                      ),
                                    ),
                                    Text(formatInrCompact(it.pricePaise),
                                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                                  ],
                                ),
                                if (it.description.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(it.description, style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
                                ],
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    StatusChip(
                                      label: '~${it.prepMinutes} min',
                                      foreground: ManipurTheme.foodColor,
                                      background: ManipurTheme.foodBg,
                                      dense: true,
                                    ),
                                    const SizedBox(width: 6),
                                    if (!it.inStock)
                                      const StatusChip(
                                        label: 'Out of stock',
                                        foreground: ManipurTheme.danger,
                                        background: ManipurTheme.dangerBg,
                                        dense: true,
                                      ),
                                    const Spacer(),
                                    TextButton(
                                      onPressed: () => _openEditItemDialog(it),
                                      child: const Text('Edit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete item',
                                      icon: const Icon(Icons.delete_outline_rounded, size: 19, color: ManipurTheme.danger),
                                      onPressed: () => _deleteItem(it),
                                    ),
                                    Switch(
                                      value: it.inStock,
                                      activeThumbColor: Colors.white,
                                      activeTrackColor: ManipurTheme.okGreen,
                                      onChanged: (v) => _toggleItemStock(it, v),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          )),
                      const SizedBox(height: 10),
                    ];
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsTab() {
    final outlet = _selectedOutlet;
    final isOpen = outlet?['isOpen'] == true;
    final fssaiStatus = '${outlet?['fssaiStatus'] ?? 'PENDING'}';
    final outletStatus = '${outlet?['status'] ?? 'DRAFT'}';
    final fssaiNo = '${outlet?['fssaiNumber'] ?? 'Not added'}';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        ManipurTheme.pageFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader('${outlet?['name'] ?? 'Settings'}', '${outlet?['cuisine'] ?? 'Restaurant'}'),
              const SizedBox(height: 14),
              _buildAlerts(),

              // Compliance & Status Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ManipurTheme.border),
                  boxShadow: ManipurTheme.softShadow(),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Accepting Orders', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                        ),
                        Switch(
                          value: isOpen,
                          activeThumbColor: Colors.white,
                          activeTrackColor: ManipurTheme.okGreen,
                          onChanged: _toggleOutletOpen,
                        ),
                      ],
                    ),
                    const Divider(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        StatusChip(
                          label: 'Outlet: $outletStatus',
                          foreground: outletStatus == 'LIVE' ? ManipurTheme.okGreen : ManipurTheme.amber,
                          background: outletStatus == 'LIVE' ? ManipurTheme.okBg : ManipurTheme.amberBg,
                        ),
                        StatusChip(
                          label: 'FSSAI: $fssaiStatus',
                          foreground: fssaiStatus == 'APPROVED' ? ManipurTheme.okGreen : ManipurTheme.amber,
                          background: fssaiStatus == 'APPROVED' ? ManipurTheme.okBg : ManipurTheme.amberBg,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('FSSAI License: $fssaiNo', style: const TextStyle(fontSize: 12.5, color: ManipurTheme.muted)),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Operating Hours & Default Prep Time
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ManipurTheme.border),
                  boxShadow: ManipurTheme.softShadow(),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Hours & Preparation Timing', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _openTimeCtrl,
                            decoration: const InputDecoration(labelText: 'Opening Time', hintText: '09:00'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _closeTimeCtrl,
                            decoration: const InputDecoration(labelText: 'Closing Time', hintText: '21:30'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _prepCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Default Prep (min)'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _pkgCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Packaging Fee (₹)'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ManipurTheme.gradientButton(
                      label: 'Save Timing & Fees',
                      icon: Icons.save_outlined,
                      loading: _savingSettings,
                      gradient: ManipurTheme.foodGradient,
                      onPressed: _saveTiming,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ManipurTheme.border),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: const Icon(Icons.language_rounded, color: ManipurTheme.foodColor),
                    title: Text(widget.strings.chooseLanguage, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(widget.strings.isMeitei ? 'ꯃꯩꯇꯩꯂꯣꯟ (Meitei Mayek)' : 'English'),
                    trailing: Text(widget.strings.isMeitei ? 'EN' : 'ꯃꯩꯇꯩ',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: ManipurTheme.foodColor)),
                    onTap: widget.onToggleLocale,
                  ),
                ),
              ),
              const SizedBox(height: 14),

              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: ManipurTheme.danger,
                  side: const BorderSide(color: ManipurTheme.dangerBorder),
                ),
                onPressed: widget.onLogout,
                icon: const Icon(Icons.logout_rounded, size: 19),
                label: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MerchantOrderCard extends StatefulWidget {
  final FoodOrderModel order;
  final void Function(int prepMin) onAccept;
  final VoidCallback onReject;
  final VoidCallback onMarkReady;

  const _MerchantOrderCard({
    required this.order,
    required this.onAccept,
    required this.onReject,
    required this.onMarkReady,
  });

  @override
  State<_MerchantOrderCard> createState() => _MerchantOrderCardState();
}

class _MerchantOrderCardState extends State<_MerchantOrderCard> {
  late int _prepMin;

  @override
  void initState() {
    super.initState();
    _prepMin = widget.order.estimatedPrepMin;
  }

  int _orderStepIndex(String status) {
    switch (status) {
      case 'PLACED':
        return 0;
      case 'ACCEPTED_PREPARING':
      case 'OFFERING_DRIVER':
      case 'DRIVER_ASSIGNED':
        return 1;
      case 'READY_FOR_PICKUP':
        return 2;
      case 'PICKED_UP':
      case 'DELIVERED':
        return 3;
      default:
        return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final itemsText = o.items.map((i) => '${i['qty']}× ${i['name']} (${i['prepMinutes']}m)').join(', ');
    final canMarkReady = const {'ACCEPTED_PREPARING', 'OFFERING_DRIVER', 'DRIVER_ASSIGNED'}.contains(o.status);
    final showTracker = o.status != 'REJECTED' && o.status != 'CANCELLED';

    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      borderColor: o.status == 'PLACED' ? ManipurTheme.foodColor : ManipurTheme.border,
      borderWidth: o.status == 'PLACED' ? 1.5 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(o.orderCode, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ManipurTheme.ink)),
              ),
              StatusChip(
                label: o.status.replaceAll('_', ' '),
                foreground: o.status == 'DELIVERED'
                    ? ManipurTheme.okGreen
                    : (o.status == 'REJECTED' || o.status == 'CANCELLED' ? ManipurTheme.danger : ManipurTheme.foodColor),
                background: o.status == 'DELIVERED'
                    ? ManipurTheme.okBg
                    : (o.status == 'REJECTED' || o.status == 'CANCELLED' ? ManipurTheme.dangerBg : ManipurTheme.foodBg),
                dense: true,
              ),
            ],
          ),
          if (showTracker) ...[
            const SizedBox(height: 10),
            OrderStepTracker(
              steps: const ['Placed', 'Preparing', 'Ready', 'Picked up'],
              activeIndex: _orderStepIndex(o.status),
              activeColor: o.status == 'DELIVERED' ? ManipurTheme.okGreen : ManipurTheme.foodColor,
            ),
          ],
          const SizedBox(height: 10),
          Text(itemsText, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ManipurTheme.inkSecondary)),
          const SizedBox(height: 4),
          Text('Deliver to: ${o.deliveryLabel} • ${formatInrCompact(o.totalPaise)}',
              style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
          const SizedBox(height: 6),
          Text('Pickup OTP: ${o.pickupOtp}${o.driver != null ? ' • Driver: ${o.driver!['full_name']} (${o.driver!['plate_number']})' : ''}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ManipurTheme.primaryBlue)),
          if (o.status == 'PLACED') ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('Prep time:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ManipurTheme.muted)),
                const SizedBox(width: 8),
                ...[15, 20, 25, 35].map((m) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('${m}m'),
                        selected: _prepMin == m,
                        onSelected: (_) => setState(() => _prepMin = m),
                        selectedColor: ManipurTheme.foodColor,
                        labelStyle: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _prepMin == m ? Colors.white : ManipurTheme.ink,
                        ),
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                      ),
                    )),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: ManipurTheme.gradientButton(
                    label: 'Accept (${_prepMin}m)',
                    height: 44,
                    gradient: ManipurTheme.successGradient,
                    onPressed: () => widget.onAccept(_prepMin),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ManipurTheme.danger,
                      side: const BorderSide(color: ManipurTheme.dangerBorder),
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: widget.onReject,
                    child: const Text('Reject'),
                  ),
                ),
              ],
            ),
          ] else if (canMarkReady) ...[
            const SizedBox(height: 12),
            ManipurTheme.gradientButton(
              label: 'Mark Ready Now (Dispatch Driver)',
              icon: Icons.delivery_dining_rounded,
              height: 44,
              gradient: ManipurTheme.foodGradient,
              onPressed: widget.onMarkReady,
            ),
          ],
        ],
      ),
    );
  }
}

class _MenuItemFormResult {
  final String name;
  final String category;
  final double priceRs;
  final int prepMinutes;
  final String description;
  final bool isVeg;

  const _MenuItemFormResult({
    required this.name,
    required this.category,
    required this.priceRs,
    required this.prepMinutes,
    required this.description,
    required this.isVeg,
  });
}

class _MenuItemDialog extends StatefulWidget {
  final String title;
  final MenuItemModel? existing;

  const _MenuItemDialog({required this.title, this.existing});

  @override
  State<_MenuItemDialog> createState() => _MenuItemDialogState();
}

class _MenuItemDialogState extends State<_MenuItemDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _catCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _prepCtrl;
  late final TextEditingController _descCtrl;
  late bool _isVeg;
  String? _err;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _catCtrl = TextEditingController(text: e?.category ?? 'Main Course');
    _priceCtrl = TextEditingController(text: e != null ? (e.pricePaise / 100).toStringAsFixed(0) : '');
    _prepCtrl = TextEditingController(text: '${e?.prepMinutes ?? 15}');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _isVeg = e?.isVeg ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _catCtrl.dispose();
    _priceCtrl.dispose();
    _prepCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameCtrl.text.trim();
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0;
    final prep = int.tryParse(_prepCtrl.text.trim()) ?? 15;
    if (name.isEmpty || price <= 0) {
      setState(() => _err = 'Enter item name and valid price in ₹.');
      return;
    }
    Navigator.of(context).pop(_MenuItemFormResult(
      name: name,
      category: _catCtrl.text.trim().isEmpty ? 'Main Course' : _catCtrl.text.trim(),
      priceRs: price,
      prepMinutes: prep.clamp(5, 120),
      description: _descCtrl.text.trim(),
      isVeg: _isVeg,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isEdit) ...[
              TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Item name')),
              const SizedBox(height: 10),
              TextField(controller: _catCtrl, decoration: const InputDecoration(labelText: 'Category')),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _priceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Price (₹)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _prepCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Prep (min)'),
                  ),
                ),
              ],
            ),
            if (!isEdit) ...[
              const SizedBox(height: 10),
              TextField(controller: _descCtrl, decoration: const InputDecoration(labelText: 'Description (optional)')),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Vegetarian', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                value: _isVeg,
                activeTrackColor: ManipurTheme.okGreen,
                onChanged: (v) => setState(() => _isVeg = v),
              ),
            ],
            if (_err != null) ...[
              const SizedBox(height: 8),
              Text(_err!, style: const TextStyle(color: ManipurTheme.danger, fontSize: 12.5, fontWeight: FontWeight.w600)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton(onPressed: _save, child: Text(isEdit ? 'Save' : 'Add')),
      ],
    );
  }
}

class _CsvImportDialog extends StatefulWidget {
  const _CsvImportDialog();

  @override
  State<_CsvImportDialog> createState() => _CsvImportDialogState();
}

class _CsvImportDialogState extends State<_CsvImportDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Import Menu CSV'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Columns: name,category,price_rs,prep_minutes,is_veg,description',
            style: TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
            maxLines: 6,
            decoration: const InputDecoration(
              hintText: 'Eromba Thali,Thali,180,20,false,Traditional Manipur thali',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: const Text('Import'),
        ),
      ],
    );
  }
}
