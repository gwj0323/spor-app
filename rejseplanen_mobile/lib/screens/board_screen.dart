import 'dart:io';
import 'dart:async';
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
import '../widgets/route_title.dart';
import '../widgets/trip_bar.dart';

class BoardScreen extends StatefulWidget {
  final Station? initialStation;

  /// Replaced in tests.
  final DateTime Function()? now;

  const BoardScreen({super.key, this.initialStation, this.now});

  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> with WidgetsBindingObserver {
  DateTime _now() => (widget.now ?? DateTime.now)();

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

  /// True until the board has been on screen since it was last hidden.
  bool _wasHidden = true;

  /// Loads an old board again when it comes back on screen, or when most of
  /// what it listed has left while it stayed there.
  void _refreshIfOld() {
    final last = _lastFetch;
    if (!_isVisible || _isLoading || last == null) return;
    final list = _showArrivals ? _arrivals : _departures;
    final left = _ahead(list).length;
    final runningOut = left < 3 && left < list.length;
    final old = _now().difference(last) >= const Duration(minutes: 1);
    if (old && (_wasHidden || runningOut)) _fetchBoard(showIndicator: false);
    _wasHidden = false;
  }

  /// [list] without what has left already. The current minute still counts.
  List<Departure> _ahead(List<Departure> list) {
    final now = _now();
    final minute = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    return list.where((d) => !(_timeOf(d)?.isBefore(minute) ?? false)).toList();
  }

  static DateTime? _timeOf(Departure d) =>
      HafasParser.dateTimeOf(d.rtDate.isNotEmpty ? d.rtDate : d.date, d.rtTime.isNotEmpty ? d.rtTime : d.time);

  /// Repaints when the minute changes: that is when a row leaves the list
  /// and the countdowns move on.
  void _startClock() {
    final now = _now();
    final next = DateTime(now.year, now.month, now.day, now.hour, now.minute + 1);
    _clockTimer = Timer(next.difference(now) + const Duration(milliseconds: 50), () {
      if (!mounted) return;
      setState(() {});
      _startClock();
      _refreshIfOld();
    });
  }

  void _updateRefreshTimer() {
    if (!mounted) return;
    if (_isVisible) {
      if (_clockTimer == null) {
        // Coming back: drop what left while the board was hidden.
        setState(() {});
        _startClock();
      }
    } else {
      _clockTimer?.cancel();
      _clockTimer = null;
      _wasHidden = true;
    }
    _refreshIfOld();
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
    if (last == null || _now().difference(last) >= interval) {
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
      _lastFetch = _now();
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
    final currentList = _ahead(isArrival ? _arrivals : _departures);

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
    final listBackground = theme.colorScheme.surface;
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
        edgeOffset: MediaQuery.of(context).padding.top + 64 + 56,
        onRefresh: () => _fetchBoard(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              floating: true,
              snap: true,
              toolbarHeight: 64,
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
                          child: _nearbyMode
                              ? Text(
                                  I18n.t(context, "board_nearby_title", {"count": "${_nearbyStops.length}"}),
                                  style: theme.textTheme.titleLarge,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : _StationName(_currentStation.name),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.arrow_drop_down, color: ios.secondaryLabel),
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
                        icon: _nearbyMode ? Icons.near_me_rounded : Icons.near_me_outlined,
                        color: _nearbyMode ? theme.colorScheme.primary : null,
                        tooltip: I18n.t(context, "board_nearby"),
                        onPressed: _showNearby,
                      ),
                if (!_nearbyMode) ...[
                  const SizedBox(width: 8),
                  CircleIconButton(
                    icon: isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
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
                        leading: const Icon(Icons.refresh_rounded),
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
                          leading: const Icon(Icons.map_outlined),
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
                        leading: const Icon(Icons.settings_outlined),
                        title: Text(I18n.t(context, "nav_settings")),
                      ),
                    ),
                  ],
                  child: const IgnorePointer(
                    child: CircleIconButton(icon: Icons.more_vert_rounded, onPressed: _noop),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              // Departures/arrivals and the mode filter share one row.
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(56),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Segmented<bool>(
                          value: _showArrivals,
                          options: [
                            (false, I18n.t(context, "board_type_dep")),
                            (true, I18n.t(context, "board_type_arr")),
                          ],
                          onChanged: (val) {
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
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: DataStatusBanner.of(_lastResult!, onRetry: () => _fetchBoard(), flat: true),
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
                padding: const EdgeInsets.only(bottom: 24),
                sliver: SliverList.separated(
                  itemCount: filteredList.length,
                  separatorBuilder: (_, _) => const Divider(indent: 20 + TransitBadge.column + 12, endIndent: 20),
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
    final when = _timeOf(item);
    if (when == null) return null;
    final mins = when.difference(_now()).inSeconds / 60;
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
      statusColor = palette.warn;
      statusText = I18n.t(context, "board_late", {"min": "${item.delay}"});
    } else if (item.delay > 0) {
      statusColor = palette.warn;
      statusText = I18n.t(context, "board_late", {"min": "${item.delay}"});
    }

    final isLate = item.delay > 0 && !item.isCancelled;
    final mins = item.isCancelled ? null : _minutesUntil(item);
    final hasTrack = item.track.isNotEmpty && item.track != "-";
    final clock = isLate ? item.rtTime : item.time;

    // One line under the destination: platform, then whatever changed.
    final details = <InlineSpan>[
      if (hasTrack) TextSpan(text: "${I18n.t(context, "board_col_track")} ${item.track}"),
      if (_nearbyMode && _stopOf[item] != null) TextSpan(text: _stopOf[item]!.name),
      if (statusText != null && item.hasRealtime || item.isCancelled || item.isPartCancelled)
        TextSpan(
          text: statusText ?? "",
          style: TextStyle(color: statusColor, fontWeight: FontWeight.w500),
        ),
      if (item.messages.isNotEmpty) TextSpan(text: item.messages),
    ];
    final detailLine = <InlineSpan>[
      for (var i = 0; i < details.length; i++) ...[if (i > 0) const TextSpan(text: " · "), details[i]],
    ];

    return InkWell(
      onTap: () {
        JourneyDetailSheet.show(context, departure: item, currentStation: _currentStation.name);
      },
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Row(
          children: [
            TransitBadge(text: item.name, typeCode: item.type, height: 28, width: TransitBadge.column),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.direction.isNotEmpty ? item.direction : item.stop,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      decoration: item.isCancelled ? TextDecoration.lineThrough : null,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (detailLine.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text.rich(
                        TextSpan(children: detailLine),
                        style: TextStyle(fontSize: 13, color: muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            // Minutes to go when soon, otherwise the clock time.
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (mins != null && mins > 0)
                  BigMinutes("board_in_min", mins, size: 22)
                else
                  Text(
                    mins == 0 ? I18n.t(context, "board_now") : clock,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: item.isCancelled ? muted : (isLate && mins == null ? statusColor : null),
                      decoration: item.isCancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                if (mins != null)
                  Text(
                    clock,
                    style: TextStyle(
                      fontSize: 13,
                      color: isLate ? statusColor : muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The station at the top, with what stands in brackets on a second line, as
/// stops of one station differ only there.
class _StationName extends StatelessWidget {
  final String name;

  const _StationName(this.name);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (main, detail) = splitStationName(name);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(main, style: theme.textTheme.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (detail != null)
          Text(detail, style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

void _noop() {}
