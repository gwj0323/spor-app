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
import '../theme/status_palette.dart';
import '../state/navigation_controller.dart';
import '../widgets/settings_action.dart';
import '../widgets/home_work_bar.dart';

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

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _useNow = false;
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _selectedTime);
    if (picked != null) {
      setState(() {
        _selectedTime = picked;
        _useNow = false;
      });
    }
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
    final alerts = context.watch<TripAlertsStore>();
    final displayedTrips = _trips.where(_tripMatchesFilters).toList();
    final scoredTrips = habits.smartService.scoreProposals(displayedTrips);
    if (_sortBySmartRank) {
      scoredTrips.sort((a, b) => b.score.compareTo(a.score));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(I18n.t(context, "trip_title"), style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: const [SettingsAction()],
      ),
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
              // Active Ongoing Trip Banner
              if (alerts.hasActiveOngoingTrip && alerts.activeOngoingTrip != null) ...[
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: theme.colorScheme.primary, shape: BoxShape.circle),
                        child: const Icon(Icons.radar, color: Colors.white, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  I18n.t(context, "trip_ongoing_banner_title"),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: StatusPalette.of(context).good,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    "LIVE",
                                    style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              "${alerts.activeOngoingOrigin?.name} ➔ ${alerts.activeOngoingDest?.name} (${alerts.activeOngoingTrip?.depTime} - ${alerts.activeOngoingTrip?.arrTime})",
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 1),
                            Text(
                              I18n.t(context, "trip_ongoing_banner_desc"),
                              style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      IconButton.filledTonal(
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: I18n.t(context, "trip_ongoing_stop"),
                        onPressed: () async {
                          await alerts.stopOngoingTrip();
                          if (context.mounted) {
                            ScaffoldMessenger.of(
                              context,
                            ).showSnackBar(SnackBar(content: Text(I18n.t(context, "trip_ongoing_stopped_snack"))));
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],

              // Search card: full form while editing, one summary line once results show.
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.topCenter,
                child: _collapsed ? _buildSearchSummary(context) : _buildSearchForm(context),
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
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: DataStatusBanner.of(_lastResult!, onRetry: _searchTrips),
                    ),
                  ),

                if (scoredTrips.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(
                      children: [
                        Text(
                          I18n.t(context, "trip_results"),
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          I18n.t(context, "trip_results_count", {"count": "${scoredTrips.length}"}),
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                        ),
                        const Spacer(),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(
                            Icons.bolt,
                            size: 15,
                            color: _sortBySmartRank
                                ? theme.colorScheme.onSecondaryContainer
                                : theme.colorScheme.primary,
                          ),
                          label: Text(
                            I18n.t(context, "smart_sort_toggle"),
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                          selected: _sortBySmartRank,
                          onSelected: (v) => setState(() => _sortBySmartRank = v),
                        ),
                      ],
                    ),
                  ),
                  for (final item in scoredTrips)
                    TripCard(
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
                ] else if (!_isLoading && !(_lastResult?.hasFailure ?? false)) ...[
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32.0),
                      child: Column(
                        children: [
                          Icon(
                            Icons.directions_subway_outlined,
                            size: 48,
                            color: Theme.of(context).colorScheme.outline,
                          ),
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

  /// Bottom sheet for date, time and departure/arrival.
  Future<void> _openWhenSheet() async {
    final before = (_useNow, _selectedDate, _selectedTime, _searchForArrival);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          void update(VoidCallback fn) {
            setState(fn);
            setSheet(() {});
          }

          final dateStr = DateFormat('dd.MM.yyyy').format(_selectedDate);
          final timeStr =
              "${_selectedTime.hour.toString().padLeft(2, '0')}:${_selectedTime.minute.toString().padLeft(2, '0')}";
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    I18n.t(context, "trip_when_title"),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: false, label: Text(I18n.t(context, "trip_mode_dep"))),
                      ButtonSegment(value: true, label: Text(I18n.t(context, "trip_mode_arr"))),
                    ],
                    selected: {_searchForArrival},
                    onSelectionChanged: (val) => update(() => _searchForArrival = val.first),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await _pickDate();
                            setSheet(() {});
                          },
                          icon: const Icon(Icons.calendar_today, size: 16),
                          label: Text(dateStr),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await _pickTime();
                            setSheet(() {});
                          },
                          icon: const Icon(Icons.access_time, size: 16),
                          label: Text(timeStr),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.restore),
                        label: Text(I18n.t(context, "trip_now")),
                        onPressed: () {
                          update(_resetToNow);
                          Navigator.of(sheetContext).pop();
                        },
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: Text(I18n.t(context, "trip_done")),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted) return;
    if (before != (_useNow, _selectedDate, _selectedTime, _searchForArrival)) _maybeSearch();
  }

  /// Bottom sheet for the transport mode filter.
  Future<void> _openModesSheet() async {
    final before = (_filterTrain, _filterStog, _filterMetro, _filterBus);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          void toggle(void Function() fn) {
            setState(fn);
            // Keep at least one mode on, or nothing could ever match.
            if (!_filterTrain && !_filterStog && !_filterMetro && !_filterBus) {
              setState(() {
                _filterTrain = _filterStog = _filterMetro = _filterBus = true;
              });
            }
            setSheet(() {});
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    I18n.t(context, "trip_filter"),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        label: Text(I18n.t(context, "filter_train")),
                        selected: _filterTrain,
                        onSelected: (v) => toggle(() => _filterTrain = v),
                      ),
                      FilterChip(
                        label: Text(I18n.t(context, "filter_stog")),
                        selected: _filterStog,
                        onSelected: (v) => toggle(() => _filterStog = v),
                      ),
                      FilterChip(
                        label: Text(I18n.t(context, "filter_metro")),
                        selected: _filterMetro,
                        onSelected: (v) => toggle(() => _filterMetro = v),
                      ),
                      FilterChip(
                        label: Text(I18n.t(context, "filter_bus")),
                        selected: _filterBus,
                        onSelected: (v) => toggle(() => _filterBus = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: Text(I18n.t(context, "trip_done")),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted) return;
    if (before != (_filterTrain, _filterStog, _filterMetro, _filterBus)) _maybeSearch();
  }

  Widget _stationField({
    required IconData icon,
    required Color iconColor,
    required String text,
    required bool isEmpty,
    required VoidCallback onTap,
    Widget? trailing,
    Widget? content,
  }) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: iconColor),
            const SizedBox(width: 10),
            Expanded(
              child:
                  content ??
                  Text(
                    text,
                    style: TextStyle(
                      fontWeight: isEmpty ? FontWeight.normal : FontWeight.w600,
                      color: isEmpty ? theme.colorScheme.onSurfaceVariant : theme.colorScheme.onSurface,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }

  Widget _buildSearchForm(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Card(
      elevation: 2,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      _stationField(
                        icon: Icons.trip_origin,
                        iconColor: theme.colorScheme.primary,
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
                                      style: TextStyle(fontSize: 13, color: muted),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              )
                            : null,
                        trailing: IconButton(
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          padding: EdgeInsets.zero,
                          tooltip: I18n.t(context, "station_get_current_location"),
                          onPressed: _locatingOrigin ? null : _autoLocateOrigin,
                          icon: Icon(Icons.my_location, size: 18, color: theme.colorScheme.primary),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _stationField(
                        icon: Icons.location_on,
                        iconColor: StatusPalette.of(context).bad,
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
                            : IconButton(
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                                padding: EdgeInsets.zero,
                                tooltip: I18n.t(context, "a11y_clear_search"),
                                onPressed: () => setState(() => _destination = Station(id: "", name: "")),
                                icon: Icon(Icons.clear, size: 18, color: muted),
                              ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: () {
                    _swapStations();
                    _maybeSearch();
                  },
                  icon: const Icon(Icons.swap_vert),
                  tooltip: I18n.t(context, "trip_swap"),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Time and modes as two compact pills; details open in a sheet.
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ActionChip(
                        avatar: Icon(Icons.schedule, size: 16, color: theme.colorScheme.primary),
                        label: Text(_whenLabel(context)),
                        onPressed: _openWhenSheet,
                      ),
                      ActionChip(
                        avatar: Icon(Icons.tune, size: 16, color: theme.colorScheme.primary),
                        label: Text(_modesLabel(context)),
                        onPressed: _openModesSheet,
                      ),
                    ],
                  ),
                ),
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                else
                  IconButton.filled(
                    tooltip: I18n.t(context, "trip_search"),
                    onPressed: _searchTrips,
                    icon: const Icon(Icons.search),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// One-line summary shown once results are on screen; tap to edit.
  Widget _buildSearchSummary(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 1,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _collapsed = false),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "${_origin.name} → ${_destination.name}",
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "${_whenLabel(context)} · ${_modesLabel(context)}",
                      style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else
                IconButton(
                  tooltip: I18n.t(context, "trip_edit_search"),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => setState(() => _collapsed = false),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
