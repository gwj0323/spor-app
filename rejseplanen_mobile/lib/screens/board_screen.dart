import 'dart:io';
import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons, CupertinoSlidingSegmentedControl;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../state/favorites_store.dart';
import '../state/habits_store.dart';
import '../models/station.dart';
import '../models/departure.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../state/navigation_controller.dart';
import '../widgets/data_status_banner.dart';
import '../widgets/settings_action.dart';
import '../services/api/hafas_parser.dart';
import '../services/nearby_board.dart';
import '../services/home_widget_service.dart';
import 'station_map_screen.dart';
import '../i18n/translations.dart';
import '../widgets/station_picker.dart';
import '../widgets/transit_badge.dart';
import '../widgets/journey_detail_sheet.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';
import '../widgets/ios.dart';

class BoardScreen extends StatefulWidget {
  final Station? initialStation;

  const BoardScreen({super.key, this.initialStation});

  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> with WidgetsBindingObserver {
  /// False shows departures, true shows arrivals.
  bool _showArrivals = false;

  /// "Nearby" mode merges the boards of the closest stops into one list.
  bool _nearbyMode = false;
  List<Station> _nearbyStops = [];

  /// Which nearby stop each row in nearby mode comes from.
  Map<Departure, Station> _stopOf = {};
  Station _currentStation = Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562);

  List<Departure> _departures = [];
  List<Departure> _arrivals = [];
  bool _isLoading = false;

  /// Source/failure of the list currently shown, for the status banner.
  ApiResult<List<Departure>>? _lastResult;
  String _selectedMode = "ALL";

  bool _autoRefresh = false;
  Timer? _refreshTimer;
  DateTime? _lastFetch;

  /// Increases with every request so a slow, older response never
  /// overwrites a newer one (e.g. after switching station).
  int _requestSeq = 0;

  NavigationController? _nav;
  bool _appInForeground = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialStation != null) {
      _currentStation = widget.initialStation!;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final favorites = context.read<FavoritesStore>();
        final preds = context.read<HabitsStore>().smartService.predictBoardStations(
          favoriteStations: favorites.favoriteStations,
          recentStations: favorites.recentStations,
          limit: 1,
        );
        if (preds.isNotEmpty && preds.first.station.name != _currentStation.name) {
          setState(() => _currentStation = preds.first.station);
          _fetchBoard();
        }
      });
    }
    WidgetsBinding.instance.addObserver(this);
    _nav = context.read<NavigationController>();
    _nav!.addListener(_onNavigationChanged);
    final pending = _nav!.takeBoardStation();
    if (pending != null) _currentStation = pending;
    _fetchBoard();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nav?.removeListener(_onNavigationChanged);
    _refreshTimer?.cancel();
    _clockTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appInForeground = state == AppLifecycleState.resumed;
    _updateRefreshTimer();
  }

  /// Auto-refresh only runs while the board tab is on screen and the app is
  /// in the foreground, so a board left open never spends API quota unseen.
  bool get _isVisible => _appInForeground && _nav?.current == AppTab.board;

  /// Opens a station another tab asked for, and pauses work while hidden.
  void _onNavigationChanged() {
    if (!mounted) return;
    final pending = _nav?.takeBoardStation();
    if (pending != null) {
      _selectStation(pending);
    }
    _updateRefreshTimer();
  }

  void _selectStation(Station s) {
    context.read<HabitsStore>().recordBoardStationView(s);
    setState(() {
      _currentStation = s;
      _nearbyMode = false;
    });
    unawaited(_fetchBoard());
  }

  /// Sends fresh departures to the home-screen widget when this board is
  /// the widget's station, so the widget is current after each visit.
  void _pushWidget() {
    final res = _lastResult;
    if (_nearbyMode || _showArrivals || res == null || res.hasFailure || res.isMock) return;
    if (!context.read<FavoritesStore>().isWidgetStation(_currentStation.id)) return;
    unawaited(HomeWidgetService.update(_currentStation, _departures, context.read<AppConfig>().effectiveLanguage));
  }

  /// Repaints the "in N min" countdowns while the board is on screen.
  Timer? _clockTimer;

  void _updateRefreshTimer() {
    if (!mounted) return;
    if (_isVisible) {
      _clockTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _clockTimer?.cancel();
      _clockTimer = null;
    }
    final shouldRun = _autoRefresh && _isVisible;
    if (!shouldRun) {
      _refreshTimer?.cancel();
      _refreshTimer = null;
      return;
    }
    if (_refreshTimer != null) return;
    final interval = Duration(seconds: context.read<AppConfig>().autoRefreshInterval);
    _refreshTimer = Timer.periodic(interval, (_) => _fetchBoard(showIndicator: false));
    // Catch up straight away when coming back to a stale board.
    final last = _lastFetch;
    if (last == null || DateTime.now().difference(last) >= interval) {
      _fetchBoard(showIndicator: false);
    }
  }

  void _toggleAutoRefresh(bool val) {
    setState(() => _autoRefresh = val);
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _updateRefreshTimer();
  }

  bool _locatingGps = false;

  /// Finds the closest stops and shows their departures together.
  Future<void> _showNearby() async {
    setState(() => _locatingGps = true);
    final loc = await LocationService.getCurrentPosition();
    if (!mounted) return;
    if (!loc.isSuccess || loc.lat == null || loc.lon == null) {
      setState(() => _locatingGps = false);
      final errKey = loc.errorKey ?? "location_error";
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(I18n.t(context, errKey))));
      return;
    }
    final client = context.read<RejseplanenApiClient>();
    final res = await client.nearbyStops(loc.lat!, loc.lon!, maxNo: 6, radiusMeters: 1000);
    if (!mounted) return;
    setState(() => _locatingGps = false);
    if (res.data.isEmpty) {
      final key = res.failure?.messageKey ?? "station_empty_nearby";
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(I18n.t(context, key))));
      return;
    }
    setState(() {
      _nearbyMode = true;
      // A few stops keep the list readable and the API calls modest.
      _nearbyStops = res.data.take(4).toList();
    });
    unawaited(_fetchBoard());
  }

  /// Fetches every nearby stop's board in parallel and merges them.
  Future<ApiResult<List<Departure>>> _fetchNearby(RejseplanenApiClient client, bool isArrival) async {
    final stops = _nearbyStops;
    final results = await Future.wait(
      stops.map((s) => isArrival ? client.getArrivalBoard(s.id) : client.getDepartureBoard(s.id)),
    );
    final merged = mergeNearbyBoards([for (var i = 0; i < stops.length; i++) (stops[i], results[i].data)]);
    _stopOf = {for (final r in merged) r.departure: r.stop};
    final data = merged.map((r) => r.departure).toList();
    // Report a failure only if it left the list empty; otherwise show what came back.
    final failed = results.where((r) => r.hasFailure).firstOrNull;
    final source = results.any((r) => r.isMock) ? DataSource.demo : DataSource.live;
    if (data.isEmpty && failed != null) return ApiResult.failed(data, failed.failure!);
    return ApiResult(data, source: source);
  }

  Future<void> _fetchBoard({bool showIndicator = true}) async {
    final seq = ++_requestSeq;
    if (showIndicator) {
      setState(() => _isLoading = true);
    }

    final client = context.read<RejseplanenApiClient>();
    final isArrival = _showArrivals;

    // Always fetch all transit modes so the filter chips switch instantly.
    final res = _nearbyMode
        ? await _fetchNearby(client, isArrival)
        : isArrival
        ? await client.getArrivalBoard(_currentStation.id)
        : await client.getDepartureBoard(_currentStation.id);

    if (!mounted || seq != _requestSeq) return;
    setState(() {
      // On a failed refresh keep showing the previous list, but surface the failure.
      final keepOld = res.hasFailure && res.data.isEmpty && !showIndicator;
      if (!keepOld) {
        if (isArrival) {
          _arrivals = res.data;
        } else {
          _departures = res.data;
        }
      }
      _lastResult = res;
      _lastFetch = DateTime.now();
      _isLoading = false;
    });
    _pushWidget();
  }

  bool _matchesMode(Departure item, String mode) {
    if (mode == "ALL") return true;
    final info = TransitBadgeHelper.parse(item.name, item.type);
    final cat = info.category.toUpperCase();
    final type = item.type.toUpperCase();
    final name = item.name.toUpperCase();

    if (mode == "METRO") {
      return cat == "METRO" || type.contains("MET") || RegExp(r'\bM[1-4]\b').hasMatch(name);
    }
    if (mode == "BUS") {
      return cat == "BUS" ||
          type.contains("BUS") ||
          RegExp(r'^\d+[A-Z]?$').hasMatch(name.replaceAll(RegExp(r'^(BUS|BYBUS)\s*', caseSensitive: false), '').trim());
    }
    if (mode == "TRAIN") {
      if (cat == "METRO" || cat == "BUS") return false;
      if (type.contains("MET") || type.contains("BUS")) return false;
      return true;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final config = context.watch<FavoritesStore>();
    final isArrival = _showArrivals;
    final currentList = isArrival ? _arrivals : _departures;

    final int countAll = currentList.length;
    int countTrain = 0;
    int countMetro = 0;
    int countBus = 0;

    for (final d in currentList) {
      if (_matchesMode(d, "METRO")) {
        countMetro++;
      } else if (_matchesMode(d, "BUS")) {
        countBus++;
      } else {
        countTrain++;
      }
    }

    final filteredList = _selectedMode == "ALL"
        ? currentList
        : currentList.where((d) => _matchesMode(d, _selectedMode)).toList();

    final isFavorite = config.isFavoriteStation(_currentStation.id);

    final ios = IosColors.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // White in light mode and black in dark mode, as iOS plain lists.
    final listBackground = isDark ? ios.groupedBackground : ios.secondaryGroupedBackground;
    final modes = [
      ("ALL", I18n.t(context, "board_filter_all"), countAll),
      ("TRAIN", I18n.t(context, "board_filter_train"), countTrain),
      ("METRO", I18n.t(context, "board_filter_metro"), countMetro),
      ("BUS", I18n.t(context, "board_filter_bus"), countBus),
    ];
    final modeLabel = modes.firstWhere((m) => m.$1 == _selectedMode, orElse: () => modes.first).$2;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      // A plain list, like a station display, rather than grouped cards.
      backgroundColor: listBackground,
      body: RefreshIndicator(
        // The app bar floats over the list, so start the spinner below it.
        edgeOffset: MediaQuery.of(context).padding.top + 60 + 52,
        onRefresh: () => _fetchBoard(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              floating: true,
              snap: true,
              toolbarHeight: 60,
              titleSpacing: 12,
              backgroundColor: listBackground,
              // Tapping the station name changes station.
              title: Semantics(
                button: true,
                label: I18n.t(context, "board_station"),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final s = await StationPickerModal.show(context, title: I18n.t(context, "board_station"));
                    if (s != null && context.mounted) {
                      context.read<FavoritesStore>().addRecentStation(s);
                      _selectStation(s);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _nearbyMode
                                ? I18n.t(context, "board_nearby_title", {"count": "${_nearbyStops.length}"})
                                : _currentStation.name,
                            style: theme.textTheme.headlineMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(CupertinoIcons.chevron_down, size: 16, color: ios.secondaryLabel),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                _locatingGps
                    ? const SizedBox(
                        width: 36,
                        child: Center(
                          child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                      )
                    : CircleIconButton(
                        icon: _nearbyMode ? CupertinoIcons.location_fill : CupertinoIcons.location,
                        color: _nearbyMode ? theme.colorScheme.primary : null,
                        tooltip: I18n.t(context, "board_nearby"),
                        onPressed: _showNearby,
                      ),
                if (!_nearbyMode) ...[
                  const SizedBox(width: 8),
                  CircleIconButton(
                    icon: isFavorite ? CupertinoIcons.star_fill : CupertinoIcons.star,
                    color: isFavorite ? theme.colorScheme.primary : null,
                    tooltip: I18n.t(context, isFavorite ? "a11y_remove_favorite" : "board_add_fav"),
                    onPressed: () {
                      if (isFavorite) {
                        config.removeFavoriteStation(_currentStation.id);
                      } else {
                        config.addFavoriteStation(_currentStation);
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(I18n.t(context, "saved_to_fav"))));
                      }
                    },
                  ),
                ],
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  tooltip: I18n.t(context, "a11y_more"),
                  padding: EdgeInsets.zero,
                  onSelected: (value) {
                    switch (value) {
                      case "refresh":
                        _fetchBoard();
                      case "auto":
                        _toggleAutoRefresh(!_autoRefresh);
                      case "map":
                        StationMapScreen.show(context, center: _nearbyMode ? null : _currentStation);
                      case "widget":
                        config.setWidgetStation(_currentStation);
                        _pushWidget();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(I18n.t(context, "board_widget_set_snack", {"station": _currentStation.name})),
                          ),
                        );
                      case "settings":
                        openSettings(context);
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: "refresh",
                      child: ListTile(
                        leading: const Icon(CupertinoIcons.arrow_clockwise),
                        title: Text(I18n.t(context, "a11y_refresh")),
                      ),
                    ),
                    CheckedPopupMenuItem(
                      value: "auto",
                      checked: _autoRefresh,
                      child: Text(I18n.t(context, "board_auto_refresh")),
                    ),
                    if (!_nearbyMode)
                      PopupMenuItem(
                        value: "map",
                        child: ListTile(
                          leading: const Icon(CupertinoIcons.map),
                          title: Text(I18n.t(context, "map_title")),
                        ),
                      ),
                    if (!_nearbyMode && Platform.isAndroid)
                      CheckedPopupMenuItem(
                        value: "widget",
                        checked: config.isWidgetStation(_currentStation.id),
                        child: Text(I18n.t(context, "board_set_widget")),
                      ),
                    PopupMenuItem(
                      value: "settings",
                      child: ListTile(
                        leading: const Icon(CupertinoIcons.gear_alt),
                        title: Text(I18n.t(context, "nav_settings")),
                      ),
                    ),
                  ],
                  child: const IgnorePointer(
                    child: CircleIconButton(icon: CupertinoIcons.ellipsis, onPressed: _noop),
                  ),
                ),
                const SizedBox(width: 16),
              ],
              // Departures/arrivals and the mode filter share one row.
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(52),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: CupertinoSlidingSegmentedControl<bool>(
                          groupValue: _showArrivals,
                          children: {
                            false: Text(I18n.t(context, "board_type_dep")),
                            true: Text(I18n.t(context, "board_type_arr")),
                          },
                          onValueChanged: (val) {
                            if (val == null) return;
                            setState(() => _showArrivals = val);
                            _fetchBoard();
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      PopupMenuButton<String>(
                        initialValue: _selectedMode,
                        onSelected: (m) => setState(() => _selectedMode = m),
                        itemBuilder: (ctx) => [
                          for (final m in modes)
                            CheckedPopupMenuItem(
                              value: m.$1,
                              checked: _selectedMode == m.$1,
                              child: Text(m.$3 > 0 ? "${m.$2}  ${m.$3}" : m.$2),
                            ),
                        ],
                        child: IgnorePointer(
                          child: PillButton(label: modeLabel, onPressed: _noop),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            if (_isLoading) const SliverToBoxAdapter(child: LinearProgressIndicator(minHeight: 2)),

            if (_lastResult != null)
              SliverToBoxAdapter(
                child: DataStatusBanner.needsBanner(_lastResult!.source, _lastResult!.failure)
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                        child: DataStatusBanner.of(
                          _lastResult!,
                          onRetry: () => _fetchBoard(),
                          background: isDark ? ios.secondaryGroupedBackground : ios.groupedBackground,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),

            if (filteredList.isEmpty && !_isLoading)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: 120),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Text(
                      I18n.t(
                        context,
                        _lastResult?.hasFailure == true ? "board_no_departures" : "board_no_departures_live",
                      ),
                      style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 100),
                sliver: SliverList.separated(
                  itemCount: filteredList.length,
                  separatorBuilder: (_, _) => const Divider(height: 0.5, indent: 86),
                  // The first rows arrive one after another when the list changes
                  // (station, departures/arrivals or mode), not on every refresh.
                  itemBuilder: (ctx, i) => i < 12
                      ? EntranceTransition(
                          key: ValueKey("${_currentStation.id}|$_showArrivals|$_selectedMode|$i"),
                          index: i,
                          child: _buildBoardTile(context, filteredList[i]),
                        )
                      : _buildBoardTile(context, filteredList[i]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Minutes until [item] leaves (or arrives), using real-time data when
  /// present. Null when it is more than an hour away or the time is unknown.
  int? _minutesUntil(Departure item) {
    final when = HafasParser.dateTimeOf(
      item.rtDate.isNotEmpty ? item.rtDate : item.date,
      item.rtTime.isNotEmpty ? item.rtTime : item.time,
    );
    if (when == null) return null;
    final mins = when.difference(DateTime.now()).inSeconds / 60;
    if (mins < -1 || mins > 59) return null;
    return mins.ceil().clamp(0, 59);
  }

  Widget _buildBoardTile(BuildContext context, Departure item) {
    final theme = Theme.of(context);
    final palette = StatusPalette.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Color statusColor = palette.good;
    String? statusText;

    if (item.isCancelled) {
      statusColor = palette.bad;
      statusText = I18n.t(context, "status_cancelled");
    } else if (item.isPartCancelled) {
      statusColor = palette.bad;
      statusText = I18n.t(context, "status_part_cancelled");
    } else if (!item.hasRealtime) {
      // No prognosis from the API: we do not know whether it is on time.
      statusColor = muted;
      statusText = I18n.t(context, "status_scheduled");
    } else if (item.isDelayed) {
      statusColor = palette.bad;
      statusText = "+${item.delay} min";
    } else if (item.delay > 0) {
      statusColor = palette.warn;
      statusText = "+${item.delay} min";
    }

    final isLate = item.delay > 0 && !item.isCancelled;
    final mins = item.isCancelled ? null : _minutesUntil(item);
    final countdown = mins == null
        ? null
        : mins == 0
        ? I18n.t(context, "board_now")
        : I18n.t(context, "board_in_min", {"min": "$mins"});
    final hasTrack = item.track.isNotEmpty && item.track != "-";

    return InkWell(
      onTap: () {
        JourneyDetailSheet.show(context, departure: item, currentStation: _currentStation.name);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Time column: the expected time big, the planned time or countdown below.
            SizedBox(
              width: 62,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isLate ? item.rtTime : item.time,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isLate ? statusColor : null,
                      decoration: item.isCancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (isLate)
                    Text(
                      item.time,
                      style: TextStyle(fontSize: 12, color: muted, decoration: TextDecoration.lineThrough),
                    )
                  else if (countdown != null)
                    Text(countdown, style: TextStyle(fontSize: 13, color: muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 84),
                        child: TransitBadge(text: item.name, typeCode: item.type),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.direction.isNotEmpty ? item.direction : item.stop,
                          style: theme.textTheme.bodyLarge,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  // In nearby mode, say which stop to walk to.
                  if (_nearbyMode && _stopOf[item] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        children: [
                          Icon(CupertinoIcons.location, size: 13, color: muted),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              [_stopOf[item]!.name, ?_stopOf[item]!.distance].join(" · "),
                              style: TextStyle(fontSize: 12, color: muted),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (statusText != null || (isLate && countdown != null) || item.messages.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          if (statusText != null)
                            Text(
                              statusText,
                              style: TextStyle(fontSize: 13, color: statusColor, fontWeight: FontWeight.w500),
                            ),
                          if (isLate && countdown != null) ...[
                            const SizedBox(width: 6),
                            Text(countdown, style: TextStyle(fontSize: 13, color: muted)),
                          ],
                          if (item.messages.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Icon(CupertinoIcons.exclamationmark_circle, size: 14, color: palette.warn),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                item.messages,
                                style: TextStyle(fontSize: 12, color: palette.warn),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
            // Platform on the right, like a station display.
            if (hasTrack)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(I18n.t(context, "board_col_track"), style: TextStyle(fontSize: 11, color: muted)),
                    Text(item.track, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

void _noop() {}
