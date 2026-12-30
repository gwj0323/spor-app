import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../state/favorites_store.dart';
import '../models/station.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../i18n/translations.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';
import 'ios.dart';

class StationPickerModal extends StatefulWidget {
  final String title;

  const StationPickerModal({super.key, required this.title});

  static Future<Station?> show(BuildContext context, {required String title}) {
    return showModalBottomSheet<Station>(
      sheetAnimationStyle: AppTheme.sheetAnimation,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StationPickerModal(title: title),
    );
  }

  @override
  State<StationPickerModal> createState() => _StationPickerModalState();
}

class _StationPickerModalState extends State<StationPickerModal> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounceTimer;
  List<Station> _suggestedResults = [];
  List<Station> _searchResults = [];
  bool _loading = false;
  ApiFailure? _searchFailure;
  bool _locatingGps = false;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
    _loadInitialSuggestions();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _loadInitialSuggestions() {
    final client = context.read<RejseplanenApiClient>();
    client.searchLocations("").then((res) {
      if (mounted) {
        setState(() {
          _suggestedResults = res.data;
        });
      }
    });
  }

  void _onSearchChanged() {
    _debounceTimer?.cancel();
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) {
      if (mounted) {
        setState(() {
          _searchResults = [];
          _loading = false;
        });
      }
      return;
    }
    setState(() => _loading = true);
    _debounceTimer = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      final client = context.read<RejseplanenApiClient>();
      client.searchLocations(q).then((res) {
        if (mounted && _searchCtrl.text.trim() == q) {
          setState(() {
            _searchResults = res.data;
            _searchFailure = res.failure;
            _loading = false;
          });
        }
      });
    });
  }

  Future<void> _fetchNearbyByGps() async {
    setState(() => _locatingGps = true);
    final loc = await LocationService.getCurrentPosition();
    if (!mounted) return;

    if (loc.isSuccess && loc.lat != null && loc.lon != null) {
      final client = context.read<RejseplanenApiClient>();
      final res = await client.nearbyStops(loc.lat!, loc.lon!, maxNo: 15);
      if (mounted) {
        setState(() {
          _suggestedResults = res.data;
          _locatingGps = false;
        });
        if (!LocationService.isInDenmark(loc.lat!, loc.lon!)) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text("${I18n.t(context, "station_outside_title")}: ${I18n.t(context, "station_outside_desc")}"),
              duration: const Duration(seconds: 4),
            ),
          );
        }
      }
    } else {
      if (!mounted) return;
      setState(() => _locatingGps = false);
      final errorKey = loc.errorKey ?? "location_error";
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(I18n.t(context, errorKey)), backgroundColor: StatusPalette.of(context).warn),
      );
    }
  }

  void _selectStation(FavoritesStore config, Station station) {
    FocusManager.instance.primaryFocus?.unfocus();
    config.addRecentStation(station);
    Navigator.of(context).pop(station);
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<FavoritesStore>();
    final theme = Theme.of(context);
    final query = _searchCtrl.text.trim();
    final bool isSearching = query.isNotEmpty;

    // Filter matching history when query is non-empty
    final matchingHistory = isSearching
        ? config.recentStations.where((s) => s.name.toLowerCase().contains(query.toLowerCase())).toList()
        : <Station>[];

    // Filter API results so we don't duplicate items already in matchingHistory
    final filteredSearchResults = _searchResults.where((s) {
      return !matchingHistory.any((h) => h.id == s.id || (h.name.toLowerCase() == s.name.toLowerCase() && _near(h, s)));
    }).toList();

    final ios = IosColors.of(context);
    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: FlatLists(
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 6),
                width: 36,
                height: 5,
                decoration: BoxDecoration(color: ios.tertiaryLabel, borderRadius: BorderRadius.circular(3)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    CircleIconButton(
                      icon: Icons.close_rounded,
                      size: 30,
                      tooltip: I18n.t(context, "a11y_close"),
                      onPressed: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        Navigator.of(context).pop();
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: false,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _onSearchChanged(),
                  style: theme.textTheme.bodyLarge,
                  decoration: InputDecoration(
                    hintText: I18n.t(context, "station_search_placeholder"),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            tooltip: I18n.t(context, "a11y_clear_search"),
                            icon: const Icon(Icons.cancel_rounded, size: 18),
                            onPressed: () => _searchCtrl.clear(),
                          )
                        : null,
                  ),
                ),
              ),
              // Current location and favourite stations, one tap each.
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  children: [
                    _QuickChip(
                      icon: Icons.near_me_rounded,
                      iconColor: theme.colorScheme.primary,
                      label: _locatingGps
                          ? I18n.t(context, "station_locating")
                          : I18n.t(context, "station_get_current_location"),
                      onTap: _locatingGps ? null : _fetchNearbyByGps,
                    ),
                    for (var s in config.favoriteStations) ...[
                      const SizedBox(width: 8),
                      _QuickChip(
                        icon: Icons.star_rounded,
                        iconColor: ios.secondaryLabel,
                        label: s.name,
                        onTap: () => _selectStation(config, s),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(
                height: 2,
                child: (_loading || _locatingGps) ? const LinearProgressIndicator(minHeight: 2) : null,
              ),
              Expanded(
                child: isSearching
                    ? _buildSearchResults(context, config, matchingHistory, filteredSearchResults)
                    : _buildIdleStationList(context, config),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Older saved stations have no position; the name has to do for those.
  static bool _near(Station a, Station b) =>
      a.lat == 0 || b.lat == 0 || LocationService.metresBetween(a.lat, a.lon, b.lat, b.lon) <= 1000;

  /// The distance, and for one of several stations with the same name the
  /// lines that stop there.
  String? _detail(Station s) {
    final name = s.name.toLowerCase();
    final shared = _searchResults.where((o) => o.name.toLowerCase() == name).length > 1;
    final parts = [?s.distance, if (shared) ?s.desc];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Widget _stationRow(FavoritesStore config, Station s, IconData icon, {Widget? trailing}) => GroupedRow(
    title: Text(s.name),
    subtitle: _detail(s) == null ? null : Text(_detail(s)!, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: trailing,
    onTap: () => _selectStation(config, s),
  );

  /// View shown when the search box is empty: recent stations, then suggestions.
  Widget _buildIdleStationList(BuildContext context, FavoritesStore config) {
    final ios = IosColors.of(context);
    final recentList = config.recentStations;
    final suggestedList = _suggestedResults;

    return ListView(
      padding: const EdgeInsets.only(top: 6, bottom: 24),
      children: [
        if (recentList.isNotEmpty)
          SettingsGroup(
            header: I18n.t(context, "station_recent_searches"),
            children: [
              for (var s in recentList)
                _stationRow(
                  config,
                  s,
                  Icons.schedule_outlined,
                  trailing: IconButton(
                    icon: Icon(Icons.close_rounded, size: 20, color: ios.secondaryLabel),
                    tooltip: I18n.t(context, "a11y_remove_recent"),
                    onPressed: () => config.removeRecentStation(s.id),
                  ),
                ),
            ],
          ),
        if (suggestedList.isEmpty && !_loading)
          Padding(
            padding: const EdgeInsets.all(24.0),
            child: Center(
              child: Text(I18n.t(context, "station_history_empty"), style: TextStyle(color: ios.secondaryLabel)),
            ),
          )
        else if (suggestedList.isNotEmpty)
          SettingsGroup(
            header: I18n.t(context, "station_nearby_or_common"),
            children: [for (var s in suggestedList) _stationRow(config, s, Icons.directions_transit_rounded)],
          ),
      ],
    );
  }

  /// View shown while searching: matching recent stations first, then results.
  Widget _buildSearchResults(
    BuildContext context,
    FavoritesStore config,
    List<Station> matchingHistory,
    List<Station> apiResults,
  ) {
    final ios = IosColors.of(context);
    if (matchingHistory.isEmpty && apiResults.isEmpty && !_loading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 80),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _searchFailure != null ? Icons.wifi_off_rounded : Icons.search_rounded,
                size: 40,
                color: ios.tertiaryLabel,
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  I18n.t(context, _searchFailure?.messageKey ?? "station_empty_nearby"),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ios.secondaryLabel),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(top: 6, bottom: 24),
      children: [
        if (matchingHistory.isNotEmpty)
          SettingsGroup(
            header: I18n.t(context, "station_recent_searches"),
            children: [for (var s in matchingHistory) _stationRow(config, s, Icons.schedule_outlined)],
          ),
        if (apiResults.isNotEmpty)
          SettingsGroup(children: [for (var s in apiResults) _stationRow(config, s, Icons.directions_transit_rounded)]),
      ],
    );
  }
}

class _QuickChip extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback? onTap;

  const _QuickChip({required this.icon, required this.iconColor, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 6),
              Text(label, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}
