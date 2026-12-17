import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../state/favorites_store.dart';
import '../state/habits_store.dart';
import '../state/trip_alerts_store.dart';
import '../models/station.dart';
import '../models/trip.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../widgets/transit_badge.dart';
import '../i18n/translations.dart';
import '../widgets/station_picker.dart';
import '../widgets/trip_card.dart';
import '../widgets/data_status_banner.dart';
import '../widgets/suggested_routes.dart';
import '../state/navigation_controller.dart';
import '../widgets/settings_action.dart';
import '../widgets/home_work_bar.dart';
import '../widgets/ios.dart';
import '../widgets/upcoming_reminders.dart';
import '../theme/app_theme.dart';

class TripScreen extends StatefulWidget {
  final Station? initialOrigin;
  final Station? initialDest;

  const TripScreen({super.key, this.initialOrigin, this.initialDest});

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  Station _origin = Station(id: "", name: "");
  Station _destination = Station(id: "", name: "");
  bool _locatingOrigin = false;
  bool _hasSearched = false;
  double? _currentLat;
  double? _currentLon;

  DateTime _selectedDate = DateTime.now();
  TimeOfDay _selectedTime = TimeOfDay.now();
  bool _searchForArrival = false;

  /// True while the time follows the clock ("leave now").
  bool _useNow = true;

  /// True once results show and the search card is folded into one line.
  bool _collapsed = false;

  NavigationController? _nav;

  bool _filterTrain = true;
  bool _filterStog = true;
  bool _filterMetro = true;
  bool _filterBus = true;
  bool _sortBySmartRank = false;

  bool _isLoading = false;
  List<TripProposal> _trips = [];

  /// Source/failure of the shown results, for the status banner.
  ApiResult<List<TripProposal>>? _lastResult;

  /// Increases with every search so an older, slower response can never
  /// replace the results of a newer search.
  int _searchSeq = 0;

  @override
  void initState() {
    super.initState();
    _nav = context.read<NavigationController>();
    _nav!.addListener(_onNavigationChanged);
    final pending = _nav!.takeTripRequest();
    if (pending != null) {
      _origin = pending.origin;
      _destination = pending.destination;
      _collapsed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchTrips();
      });
      return;
    }
    if (widget.initialOrigin != null) {
      _origin = widget.initialOrigin!;
    } else {
      _autoLocateOrigin();
    }
    if (widget.initialDest != null) {
      _destination = widget.initialDest!;
    }
    if (widget.initialOrigin != null && widget.initialDest != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchTrips();
      });
    }
  }

  @override
  void dispose() {
    _nav?.removeListener(_onNavigationChanged);
    super.dispose();
  }

  /// Runs a route that another tab (such as Favourites) asked for.
  void _onNavigationChanged() {
    if (!mounted) return;
    final pending = _nav?.takeTripRequest();
    if (pending == null) return;
    setState(() {
      _origin = pending.origin;
      _destination = pending.destination;
      _resetToNow();
      _collapsed = true;
    });
    _searchTrips();
  }

  /// Searches straight away once both stations are set, so changing any
  /// field refreshes the results without a separate search tap.
  void _maybeSearch() {
    if (_origin.id.isNotEmpty && _destination.id.isNotEmpty) _searchTrips();
  }

  /// "Go home" / "go to work": from the stop nearest to the user, leaving now.
  Future<void> _goFromHere(Station destination) async {
    setState(() {
      _destination = destination;
      _resetToNow();
      _collapsed = true;
    });
    await _autoLocateOrigin();
    if (!mounted) return;
    if (_origin.id == destination.id) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(I18n.t(context, "hw_already_there"))));
      setState(() => _collapsed = false);
      return;
    }
    await _searchTrips();
  }

  Future<void> _autoLocateOrigin() async {
    setState(() => _locatingOrigin = true);
    final loc = await LocationService.getCurrentPosition();
    if (!mounted) return;

    if (loc.isSuccess && loc.lat != null && loc.lon != null) {
      _currentLat = loc.lat;
      _currentLon = loc.lon;
      final client = context.read<RejseplanenApiClient>();
      final res = await client.nearbyStops(loc.lat!, loc.lon!, maxNo: 6);
      if (mounted) {
        setState(() => _locatingOrigin = false);
        if (res.data.isNotEmpty) {
          setState(() {
            _origin = res.data.first;
          });
        } else {
          setState(() {
            _origin = Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562);
          });
        }
      }
    } else {
      if (mounted) {
        setState(() {
          _locatingOrigin = false;
          _origin = Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562);
        });
      }
    }
  }

  void _swapStations() {
    setState(() {
      final tmp = _origin;
      _origin = _destination;
      _destination = tmp;
    });
  }

  void _resetToNow() {
    setState(() {
      _useNow = true;
      _searchForArrival = false;
      _selectedDate = DateTime.now();
      _selectedTime = TimeOfDay.now();
    });
  }

  Future<void> _searchTrips() async {
    if (_origin.name.isEmpty || _destination.name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(I18n.t(context, "trip_select_both_error"))));
      return;
    }

    final seq = ++_searchSeq;
    if (_useNow) {
      _selectedDate = DateTime.now();
      _selectedTime = TimeOfDay.now();
    }
    setState(() {
      _isLoading = true;
      _hasSearched = true;
    });

    final favorites = context.read<FavoritesStore>();
    favorites.addRecentStation(_origin);
    favorites.addRecentStation(_destination);
    context.read<HabitsStore>().recordRouteSearch(_origin, _destination);
    final client = context.read<RejseplanenApiClient>();

    final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
    final timeStr =
        "${_selectedTime.hour.toString().padLeft(2, '0')}:${_selectedTime.minute.toString().padLeft(2, '0')}";

    final res = await client.getTrips(
      _origin.id,
      _destination.id,
      dateStr: dateStr,
      timeStr: timeStr,
      searchForArrival: _searchForArrival,
      useBus: _filterBus,
      useTrain: _filterTrain || _filterStog,
      useMetro: _filterMetro,
    );

    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _trips = res.data;
      _lastResult = res;
      _isLoading = false;
    });
  }

  bool _tripMatchesFilters(TripProposal trip) {
    for (final leg in trip.legs) {
      final t = leg.type.trim().toUpperCase();
      final n = leg.name.trim().toUpperCase();
      final info = TransitBadgeHelper.parse(leg.name, leg.type);
      final cat = info.category.toUpperCase();

      // Walking legs between platforms or stations are always allowed
      if (cat == "WALK" || t == "WALK" || t.contains("GÅ") || n.contains("WALK")) {
        continue;
      }

      if (cat == "METRO" || t.contains("MET") || RegExp(r'\bM[1-4]\b').hasMatch(n)) {
        if (!_filterMetro) return false;
      } else if (cat == "BUS" ||
          t.contains("BUS") ||
          RegExp(r'^\d+[A-Z]?$').hasMatch(n.replaceAll(RegExp(r'^(BUS|BYBUS)\s*', caseSensitive: false), '').trim())) {
        if (!_filterBus) return false;
      } else if (cat == "S-TOG" || t.contains("S-TOG") || t == "S" || RegExp(r'^[A-H](X)?$').hasMatch(info.display)) {
        if (!_filterStog) return false;
      } else {
        // Regionaltog, InterCity, InterCityLyn, Lokaltog, Letbane, etc.
        if (!_filterTrain) return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final habits = context.watch<HabitsStore>();
    final displayedTrips = _trips.where(_tripMatchesFilters).toList();
    final scoredTrips = habits.smartService.scoreProposals(displayedTrips);
    if (_sortBySmartRank) {
      scoredTrips.sort((a, b) => b.score.compareTo(a.score));
    }

    final alerts = context.watch<TripAlertsStore>();
    return Scaffold(
      appBar: LargeTitleAppBar(title: Text(I18n.t(context, "trip_title")), actions: const [SettingsAction()]),
      body: RefreshIndicator(
        onRefresh: _searchTrips,
        // Fold the search card away once the user scrolls into the results.
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) {
            if (!_collapsed && _hasSearched && n.dragDetails != null && n.metrics.pixels > 40) {
              setState(() => _collapsed = true);
            }
            return false;
          },
          child: ListView(
            padding: const EdgeInsets.only(bottom: 100),
            children: [
              // Trips with reminders, and the trip shown live in the notification shade.
              // Only in the list when there is something to show: a zero-height first
              // item would not be built again after scrolling back up.
              if (alerts.trackedTrips.isNotEmpty || alerts.hasActiveOngoingTrip) const UpcomingReminders(),

              // Search card: full form while editing, one summary line once results show.
              AnimatedSize(
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder: (current, previous) =>
                      Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
                  child: KeyedSubtree(
                    key: ValueKey(_collapsed),
                    child: _collapsed ? _buildSearchSummary(context) : _buildSearchForm(context),
                  ),
                ),
              ),

              // Recommendations vs Results
              if (!_hasSearched) ...[
                HomeWorkBar(onGo: _goFromHere),
                SuggestedRoutes(
                  currentLat: _currentLat,
                  currentLon: _currentLon,
                  onSelect: (origin, destination, resetTime) {
                    setState(() {
                      _origin = origin;
                      _destination = destination;
                      if (resetTime) _resetToNow();
                      _collapsed = true;
                    });
                    _searchTrips();
                  },
                ),
              ] else ...[
                // Results Section
                if (_lastResult != null && !_isLoading)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: DataStatusBanner.of(_lastResult!, onRetry: _searchTrips),
                  ),

                if (scoredTrips.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 8, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            I18n.t(context, "trip_results_count", {"count": "${scoredTrips.length}"}),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        PopupMenuButton<bool>(
                          initialValue: _sortBySmartRank,
                          onSelected: (v) => setState(() => _sortBySmartRank = v),
                          itemBuilder: (context) => [
                            CheckedPopupMenuItem(
                              value: false,
                              checked: !_sortBySmartRank,
                              child: Text(I18n.t(context, "sort_earliest")),
                            ),
                            CheckedPopupMenuItem(
                              value: true,
                              checked: _sortBySmartRank,
                              child: Text(I18n.t(context, "sort_habit")),
                            ),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  I18n.t(context, _sortBySmartRank ? "sort_habit" : "sort_earliest"),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Icon(Icons.unfold_more_rounded, size: 16, color: theme.colorScheme.primary),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final (i, item) in scoredTrips.indexed)
                    EntranceTransition(
                      key: ValueKey(item.trip.idx),
                      index: i,
                      child: TripCard(
                        trip: item.trip,
                        origin: _origin,
                        destination: _destination,
                        isSmartPick: item.isSmartPick,
                        smartReasonKey: item.reasonKey,
                        transferRisk: item.transferRisk,
                        onTripSelected: () {
                          habits.recordTripChoice(_origin, _destination, item.trip, displayedTrips);
                        },
                      ),
                    ),
                ] else if (!_isLoading && !(_lastResult?.hasFailure ?? false)) ...[
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32.0),
                      child: Column(
                        children: [
                          Icon(Icons.directions_transit_rounded, size: 40, color: IosColors.of(context).tertiaryLabel),
                          const SizedBox(height: 8),
                          Text(
                            I18n.t(context, "trip_no_results"),
                            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Search card

  /// "Leave now", "Today 14:30 departure", "12.01 09:00 arrival"...
  String _whenLabel(BuildContext context) {
    if (_useNow && !_searchForArrival) return I18n.t(context, "trip_when_now");
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    final diff = day.difference(today).inDays;
    final dayStr = diff == 0
        ? I18n.t(context, "trip_today")
        : diff == 1
        ? I18n.t(context, "trip_tomorrow")
        : DateFormat('dd.MM').format(_selectedDate);
    final time = _useNow ? TimeOfDay.now() : _selectedTime;
    final when = "$dayStr ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}";
    return I18n.t(context, _searchForArrival ? "trip_when_arr" : "trip_when_dep", {"when": when});
  }

  String _modesLabel(BuildContext context) {
    final names = [
      if (_filterTrain) I18n.t(context, "filter_train"),
      if (_filterStog) I18n.t(context, "filter_stog"),
      if (_filterMetro) I18n.t(context, "filter_metro"),
      if (_filterBus) I18n.t(context, "filter_bus"),
    ];
    if (names.length == 4) return I18n.t(context, "trip_modes_all");
    return names.join(", ");
  }

  /// Bottom sheet for departure/arrival, date and time, using the Material
  /// date and time pickers. "Now" goes back to leaving now.
  Future<void> _openWhenSheet() async {
    final now = DateTime.now();
    if (_useNow) {
      _selectedDate = DateTime(now.year, now.month, now.day);
      _selectedTime = TimeOfDay.fromDateTime(now);
    }
    final before = (_useNow, _selectedDate, _selectedTime, _searchForArrival);
    await showModalBottomSheet<void>(
      sheetAnimationStyle: AppTheme.sheetAnimation,
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          void update(VoidCallback fn) {
            setState(fn);
            setSheet(() {});
          }

          final theme = Theme.of(context);
          final today = DateTime(now.year, now.month, now.day);
          final diff = _selectedDate.difference(today).inDays;
          final dayLabel = diff == 0
              ? I18n.t(context, "trip_today")
              : diff == 1
              ? I18n.t(context, "trip_tomorrow")
              : DateFormat('dd.MM.yyyy').format(_selectedDate);
          final timeLabel =
              "${_selectedTime.hour.toString().padLeft(2, '0')}:${_selectedTime.minute.toString().padLeft(2, '0')}";

          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                  child: Text(I18n.t(context, "trip_when_title"), style: theme.textTheme.titleLarge),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Segmented<bool>(
                    value: _searchForArrival,
                    options: [(false, I18n.t(context, "trip_mode_dep")), (true, I18n.t(context, "trip_mode_arr"))],
                    onChanged: (v) => update(() => _searchForArrival = v),
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: Text(I18n.t(context, "trip_date")),
                  subtitle: Text(dayLabel),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: sheetContext,
                      initialDate: _selectedDate,
                      firstDate: today.subtract(const Duration(days: 1)),
                      lastDate: today.add(const Duration(days: 30)),
                    );
                    if (picked != null) {
                      update(() {
                        _useNow = false;
                        _selectedDate = picked;
                      });
                    }
                  },
                ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: const Icon(Icons.schedule_outlined),
                  title: Text(I18n.t(context, "trip_time")),
                  subtitle: Text(timeLabel),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: sheetContext,
                      initialTime: _selectedTime,
                      builder: (ctx, child) =>
                          MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child!),
                    );
                    if (picked != null) {
                      update(() {
                        _useNow = false;
                        _selectedTime = picked;
                      });
                    }
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: () {
                          update(_resetToNow);
                          Navigator.of(sheetContext).pop();
                        },
                        child: Text(I18n.t(context, "trip_now")),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: Text(I18n.t(context, "trip_done")),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (!mounted) return;
    if (before != (_useNow, _selectedDate, _selectedTime, _searchForArrival)) _maybeSearch();
  }

  /// Bottom sheet for the transport mode filter: a checklist, at least one on.
  Future<void> _openModesSheet() async {
    final before = (_filterTrain, _filterStog, _filterMetro, _filterBus);
    await showModalBottomSheet<void>(
      sheetAnimationStyle: AppTheme.sheetAnimation,
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final theme = Theme.of(context);
          final onCount = [_filterTrain, _filterStog, _filterMetro, _filterBus].where((v) => v).length;

          Widget modeRow(String labelKey, IconData icon, bool value, void Function(bool) set) => GroupedRow(
            title: Text(I18n.t(context, labelKey)),
            trailing: value
                ? Icon(Icons.check_rounded, size: 20, color: theme.colorScheme.primary)
                : const SizedBox(width: 20),
            // The last mode left on cannot be switched off.
            onTap: value && onCount == 1
                ? null
                : () {
                    setState(() => set(!value));
                    setSheet(() {});
                  },
          );

          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Row(
                    children: [
                      const SizedBox(width: 64),
                      Expanded(
                        child: Text(
                          I18n.t(context, "trip_filter"),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      SizedBox(
                        width: 64,
                        child: TextButton(
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          child: Text(
                            I18n.t(context, "trip_done"),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SettingsGroup(
                  children: [
                    modeRow("filter_train", Icons.train_rounded, _filterTrain, (v) => _filterTrain = v),
                    modeRow("filter_stog", Icons.directions_transit_rounded, _filterStog, (v) => _filterStog = v),
                    modeRow("filter_metro", Icons.directions_subway_rounded, _filterMetro, (v) => _filterMetro = v),
                    modeRow("filter_bus", Icons.directions_bus_rounded, _filterBus, (v) => _filterBus = v),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    if (!mounted) return;
    if (before != (_filterTrain, _filterStog, _filterMetro, _filterBus)) _maybeSearch();
  }

  /// One stop row of the search card: a marker, the station and an action.
  Widget _stationRow({
    required Widget marker,
    required String text,
    required bool isEmpty,
    required VoidCallback onTap,
    Widget? trailing,
    Widget? content,
  }) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 50,
        child: Row(
          children: [
            SizedBox(width: 44, child: Center(child: marker)),
            Expanded(
              child:
                  content ??
                  Text(
                    text,
                    style: theme.textTheme.bodyLarge?.copyWith(color: isEmpty ? ios.secondaryLabel : ios.label),
                    overflow: TextOverflow.ellipsis,
                  ),
            ),
            ?trailing,
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchForm(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    final tint = theme.colorScheme.primary;

    Widget smallButton(IconData icon, String tooltip, VoidCallback? onPressed) => IconButton(
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      padding: EdgeInsets.zero,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18, color: onPressed == null ? ios.tertiaryLabel : ios.secondaryLabel),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: ios.secondaryGroupedBackground,
              borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _stationRow(
                          marker: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: ios.secondaryLabel, width: 2.5),
                            ),
                          ),
                          text: _origin.name.isNotEmpty ? _origin.name : I18n.t(context, "trip_origin_placeholder"),
                          isEmpty: _origin.name.isEmpty,
                          onTap: () async {
                            final s = await StationPickerModal.show(context, title: I18n.t(context, "trip_origin"));
                            if (s != null) {
                              setState(() => _origin = s);
                              _maybeSearch();
                            }
                          },
                          content: _locatingOrigin
                              ? Row(
                                  children: [
                                    const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        I18n.t(context, "station_locating"),
                                        style: theme.textTheme.bodyLarge?.copyWith(color: ios.secondaryLabel),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                )
                              : null,
                          trailing: smallButton(
                            Icons.near_me_outlined,
                            I18n.t(context, "station_get_current_location"),
                            _locatingOrigin ? null : _autoLocateOrigin,
                          ),
                        ),
                        const Divider(indent: 44, height: 0.5),
                        _stationRow(
                          marker: Icon(Icons.circle, size: 13, color: tint),
                          text: _destination.name.isNotEmpty
                              ? _destination.name
                              : I18n.t(context, "trip_dest_placeholder"),
                          isEmpty: _destination.name.isEmpty,
                          onTap: () async {
                            final s = await StationPickerModal.show(context, title: I18n.t(context, "trip_dest"));
                            if (s != null) {
                              setState(() => _destination = s);
                              _maybeSearch();
                            }
                          },
                          trailing: _destination.name.isEmpty
                              ? null
                              : smallButton(
                                  Icons.cancel_rounded,
                                  I18n.t(context, "a11y_clear_search"),
                                  () => setState(() => _destination = Station(id: "", name: "")),
                                ),
                        ),
                      ],
                    ),
                  ),
                  Container(width: 0.5, height: 60, color: ios.separator),
                  IconButton(
                    onPressed: () {
                      _swapStations();
                      _maybeSearch();
                    },
                    icon: Icon(Icons.swap_vert_rounded, size: 20, color: tint),
                    tooltip: I18n.t(context, "trip_swap"),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 4),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      PillButton(label: _whenLabel(context), onPressed: _openWhenSheet),
                      PillButton(label: _modesLabel(context), onPressed: _openModesSheet),
                    ],
                  ),
                ),
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// One-line summary shown once results are on screen; tap to edit.
  Widget _buildSearchSummary(BuildContext context) {
    final theme = Theme.of(context);
    return GroupedSection(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      children: [
        GroupedRow(
          onTap: () => setState(() => _collapsed = false),
          title: Text("${_origin.name} → ${_destination.name}", style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text("${_whenLabel(context)} · ${_modesLabel(context)}"),
          trailing: _isLoading
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              : Text(
                  I18n.t(context, "trip_edit_search"),
                  style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.primary),
                ),
        ),
      ],
    );
  }
}
