import 'dart:async';
import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

/// Shared destination/landmark search bottom sheet used across Home, Ride Booking, and Transit.
/// Preserves local `manipur_places.db`, OSM Nominatim, and Google Places search logic.
class DestinationSearchSheet extends StatefulWidget {
  final ManipurApiClient api;
  final List<LandmarkModel> landmarks;
  final List<LandmarkModel> recentDestinations;
  final bool isMeitei;
  final bool googlePlacesEnabled;
  final bool osmSearchEnabled;
  final int? placesDbCount;
  final String title;
  final String? initialQuery;
  final VoidCallback onPickOnMap;

  const DestinationSearchSheet({
    super.key,
    required this.api,
    required this.landmarks,
    this.recentDestinations = const [],
    required this.isMeitei,
    this.googlePlacesEnabled = false,
    this.osmSearchEnabled = false,
    this.placesDbCount,
    this.title = 'Search destination',
    this.initialQuery,
    required this.onPickOnMap,
  });

  @override
  State<DestinationSearchSheet> createState() => _DestinationSearchSheetState();
}

class _DestinationSearchSheetState extends State<DestinationSearchSheet> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  late List<LandmarkModel> _results;
  bool _searching = false;
  String? _searchError;

  static const _qualifiers = {
    'village', 'bazar', 'bazaar', 'market', 'leikai', 'colony', 'town',
    'road', 'rd', 'street', 'st', 'lane', 'manipur', 'india', 'near', 'main',
  };

  @override
  void initState() {
    super.initState();
    _results = widget.landmarks;
    final initQ = (widget.initialQuery ?? '').trim();
    if (initQ.isNotEmpty) {
      _searchCtrl.text = initQ;
      _results = _filterLocal(initQ);
      _searching = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_runRemoteSearch(initQ));
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<LandmarkModel> _filterLocal(String query) {
    final norm = query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ').trim();
    if (norm.isEmpty) return widget.landmarks;
    final rawToks = norm.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final coreToks = rawToks.where((t) => !_qualifiers.contains(t)).toList();
    final toks = coreToks.isNotEmpty ? coreToks : rawToks;

    final scored = <(int, LandmarkModel)>[];
    for (final l in widget.landmarks) {
      final pLow = l.primaryName.toLowerCase();
      final locLow = l.locality.toLowerCase();
      final mniLow = l.nameMni.toLowerCase();
      final altsLow = (l.altSpellings ?? const []).join(' ').toLowerCase();
      final hay = '$pLow $altsLow $locLow $mniLow';

      var score = 0;
      if (pLow == norm) {
        score = 100;
      } else if (pLow.startsWith(norm)) {
        score = 80;
      } else if (pLow.contains(norm) || altsLow.contains(norm) || mniLow.contains(norm)) {
        score = 60;
      } else if (toks.every((t) => hay.contains(t))) {
        score = 45;
      }
      if (score > 0) {
        scored.add((score, l));
      }
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return scored.map((e) => e.$2).toList();
  }

  Future<void> _runRemoteSearch(String q) async {
    try {
      final remote = await widget.api.searchLandmarks(q);
      if (!mounted || _searchCtrl.text.trim() != q) return;
      setState(() {
        _results = remote;
        _searching = false;
        _searchError = null;
      });
    } catch (e) {
      if (!mounted || _searchCtrl.text.trim() != q) return;
      setState(() {
        _searching = false;
        _searchError = 'Search failed: $e';
      });
    }
  }

  void _onQueryChanged(String raw) {
    final q = raw.trim();
    if (q.isEmpty) {
      _debounce?.cancel();
      setState(() {
        _results = widget.landmarks;
        _searching = false;
        _searchError = null;
      });
      return;
    }
    setState(() {
      _results = _filterLocal(q);
      _searching = true;
      _searchError = null;
    });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () => _runRemoteSearch(q));
  }

  void _onSubmit(String raw) {
    final q = raw.trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    setState(() {
      _searching = true;
      _searchError = null;
    });
    unawaited(_runRemoteSearch(q));
  }

  IconData _categoryIcon(String? category) {
    switch (category) {
      case 'HOSPITAL':
        return Icons.local_hospital_rounded;
      case 'MARKET':
        return Icons.storefront_rounded;
      case 'AIRPORT':
        return Icons.flight_rounded;
      case 'SCHOOL':
        return Icons.school_rounded;
      case 'GOVT':
        return Icons.account_balance_rounded;
      case 'HOTEL':
        return Icons.hotel_rounded;
      case 'TRANSIT':
        return Icons.directions_bus_rounded;
      case 'JUNCTION':
        return Icons.alt_route_rounded;
      case 'ROAD':
        return Icons.add_road_rounded;
      case 'CITY':
      case 'TOWN':
        return Icons.location_city_rounded;
      case 'LOCALITY':
        return Icons.home_work_rounded;
      case 'VILLAGE':
        return Icons.holiday_village_rounded;
      case 'TEMPLE':
        return Icons.temple_hindu_rounded;
      case 'BANK':
        return Icons.account_balance_wallet_rounded;
      case 'FUEL':
        return Icons.local_gas_station_rounded;
      case 'FOOD':
        return Icons.restaurant_rounded;
      case 'SHOP':
        return Icons.shopping_bag_rounded;
      case 'GOOGLE_PLACE':
        return Icons.place_rounded;
      case 'OSM_PLACE':
        return Icons.map_rounded;
      default:
        return Icons.location_on_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final showRecent = _searchCtrl.text.trim().isEmpty && widget.recentDestinations.isNotEmpty;
    final sourceBadge = widget.googlePlacesEnabled
        ? 'Google + ${(widget.placesDbCount ?? 0) > 0 ? '${widget.placesDbCount} places' : '${widget.landmarks.length}'}'
        : (widget.placesDbCount ?? 0) > 0
            ? '${widget.placesDbCount! + widget.landmarks.length} places'
            : widget.osmSearchEnabled
                ? 'Live + ${widget.landmarks.length}'
                : '${widget.landmarks.length} places';
    final hasRichSearch =
        widget.googlePlacesEnabled || widget.osmSearchEnabled || (widget.placesDbCount ?? 0) > 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 16, bottomInset + 16),
      child: SizedBox(
        height: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                  ),
                ),
                StatusChip(
                  label: sourceBadge,
                  foreground: hasRichSearch ? ManipurTheme.okGreen : ManipurTheme.primaryBlue,
                  background: hasRichSearch ? ManipurTheme.okBg : ManipurTheme.surfaceSoft,
                  dense: true,
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtrl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: _onQueryChanged,
              onSubmitted: _onSubmit,
              decoration: InputDecoration(
                hintText: 'Search landmark, village, or locality…',
                prefixIcon: const Icon(Icons.search_rounded, color: ManipurTheme.primaryBlue),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          _onQueryChanged('');
                        },
                      )
                    : null,
                fillColor: ManipurTheme.surfaceSoft,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: ManipurTheme.primaryBlue, width: 1.2),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: ManipurTheme.primaryBlue, width: 1.8),
                ),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: widget.onPickOnMap,
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('Choose pin on full map'),
            ),
            if (_searching) ...[
              const SizedBox(height: 6),
              const LinearProgressIndicator(minHeight: 2),
            ],
            if (_searchError != null) ...[
              const SizedBox(height: 8),
              AppErrorState(message: _searchError!),
            ],
            const SizedBox(height: 6),
            Expanded(
              child: _results.isEmpty
                  ? Center(
                      child: _searching
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                                SizedBox(width: 10),
                                Text('Searching locations…', style: TextStyle(color: ManipurTheme.muted, fontSize: 13.5)),
                              ],
                            )
                          : const Text(
                              'No matching locations found.\nTry a shorter name or pick on the map.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: ManipurTheme.muted, fontSize: 13.5),
                            ),
                    )
                  : ListView(
                      children: [
                        if (showRecent) ...[
                          const Padding(
                            padding: EdgeInsets.fromLTRB(4, 8, 4, 4),
                            child: Text(
                              'Recent',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: ManipurTheme.muted),
                            ),
                          ),
                          ...widget.recentDestinations.map((lm) => _buildTile(lm, isRecent: true)),
                          const Padding(
                            padding: EdgeInsets.fromLTRB(4, 12, 4, 4),
                            child: Text(
                              'Popular places',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: ManipurTheme.muted),
                            ),
                          ),
                        ],
                        ..._results.map((lm) => _buildTile(lm)),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTile(LandmarkModel lm, {bool isRecent = false}) {
    final isGoogle = lm.source == 'google' || lm.id.startsWith('gplace:');
    final isOsm = lm.source == 'osm' || lm.id.startsWith('osm:');
    final isExternal = isGoogle || isOsm;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: isRecent
                  ? ManipurTheme.moreBg
                  : isGoogle
                      ? ManipurTheme.amberBg
                      : isOsm
                          ? ManipurTheme.okBg
                          : ManipurTheme.surfaceSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isRecent ? Icons.history_rounded : _categoryIcon(lm.category),
              color: isRecent
                  ? ManipurTheme.muted
                  : isGoogle
                      ? ManipurTheme.amber
                      : isOsm
                          ? ManipurTheme.okGreen
                          : ManipurTheme.primaryBlue,
              size: 19,
            ),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  isExternal ? lm.primaryName : lm.displayName(widget.isMeitei),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: ManipurTheme.ink),
                ),
              ),
              if (isGoogle)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: StatusChip(
                    label: 'Google',
                    foreground: ManipurTheme.amber,
                    background: ManipurTheme.amberBg,
                    dense: true,
                  ),
                )
              else if (isOsm)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: StatusChip(
                    label: 'OSM',
                    foreground: ManipurTheme.okGreen,
                    background: ManipurTheme.okBg,
                    dense: true,
                  ),
                ),
            ],
          ),
          subtitle: lm.locality.isNotEmpty
              ? Text(
                  lm.locality,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: ManipurTheme.muted),
                )
              : null,
          onTap: () => Navigator.of(context).pop(lm),
        ),
        const Divider(height: 1),
      ],
    );
  }
}
