import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../state/favorites_store.dart';
import '../state/habits_store.dart';
import '../models/station.dart';
import '../models/trip.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../widgets/app_map.dart';
import '../widgets/stop_departures.dart';
import '../widgets/transit_badge.dart';
import '../i18n/translations.dart';
import '../widgets/station_picker.dart';
import '../services/smart/trip_times.dart';
import '../widgets/trip_card.dart';
import '../widgets/data_status_banner.dart';
import '../widgets/suggested_routes.dart';
import '../state/navigation_controller.dart';
import '../widgets/settings_action.dart';
import '../widgets/home_work_bar.dart';
import '../widgets/ios.dart';
import '../widgets/route_title.dart';
import '../widgets/smart_home_section.dart';
import '../widgets/upcoming_reminders.dart';
import '../theme/app_theme.dart';

class TripScreen extends StatefulWidget {
  final Station? initialOrigin;
  final Station? initialDest;

  const TripScreen({super.key, this.initialOrigin, this.initialDest});

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> with SingleTickerProviderStateMixin {
  Station _origin = Station(id: "", name: "");
  Station _destination = Station(id: "", name: "");
  bool _locatingOrigin = false;
  bool _hasSearched = false;
  double? _currentLat;
  double? _currentLon;

  // Map behind everything, and the sheet over it.
  static const _copenhagen = LatLng(55.673063, 12.565562);
  static const double _sheetRest = 0.56;
  static const double _sheetMin = 0.2;
  final MapController _map = MapController();
  final DraggableScrollableController _sheet = DraggableScrollableController();
  late final AnimationController _camera = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );
  bool _mapReady = false;
  Size _area = Size.zero;

  /// Stops on the home map, and the one whose departures the sheet shows.
  List<Station> _stops = [];
  Station? _homeStop;
  List<(String, String)> _homeStopLines = [];

  /// Centre the stops were loaded for; [_moved] once the user pans away.
  LatLng? _loadedFor;
  bool _moved = false;
  Future<void>? _locating;

  /// The trip drawn on the map.
  String? _selectedTrip;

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

  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _nav = context.read<NavigationController>();
    _nav!.addListener(_onNavigationChanged);
    // Keeps the minutes on the trip cards right.
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _hasSearched && _nav?.current == AppTab.trip) setState(() {});
    });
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
    _tick?.cancel();
    _nav?.removeListener(_onNavigationChanged);
    _camera.dispose();
    _sheet.dispose();
    _map.dispose();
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

  /// Opens a route offered on the home sheet; no [origin] means from here.
  Future<void> _openRoute(Station? origin, Station destination, {DateTime? arriveBy}) async {
    setState(() {
      if (origin != null) _origin = origin;
      _destination = destination;
      _resetToNow();
      if (arriveBy != null) {
        _useNow = false;
        _searchForArrival = true;
        _selectedDate = arriveBy;
        _selectedTime = TimeOfDay.fromDateTime(arriveBy);
      }
      _collapsed = true;
    });
    if (origin == null) await _autoLocateOrigin();
    if (mounted) await _searchTrips();
  }

  Future<void> _autoLocateOrigin() => _locating = _locate();

  /// Finds the user and the stops around them; the nearest becomes the origin.
  Future<void> _locate() async {
    setState(() => _locatingOrigin = true);
    final loc = await LocationService.getCurrentPosition();
    if (!mounted) return;
    var at = _copenhagen;
    if (loc.isSuccess && loc.lat != null && loc.lon != null) {
      _currentLat = loc.lat;
      _currentLon = loc.lon;
      at = LatLng(loc.lat!, loc.lon!);
    }
    final stops = await _loadStops(at);
    if (!mounted) return;
    final nearest = stops.firstOrNull ?? Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562);
    setState(() {
      _locatingOrigin = false;
      _origin = nearest;
      _setHomeStop(nearest);
    });
    if (!_hasSearched) _showHomeOnMap();
  }

  Future<List<Station>> _loadStops(LatLng around) async {
    final client = context.read<RejseplanenApiClient>();
    final res = await client.nearbyStops(around.latitude, around.longitude, maxNo: 30);
    if (!mounted) return const [];
    setState(() {
      _loadedFor = around;
      _moved = false;
      if (res.data.isNotEmpty) _stops = res.data.where((s) => s.lat != 0).toList();
    });
    return res.data;
  }

  void _setHomeStop(Station stop) {
    if (_homeStop?.id != stop.id) _homeStopLines = [];
    _homeStop = stop;
  }

  /// A stop tapped on the map: its departures show, and trips start there.
  void _selectStop(Station stop) {
    setState(() {
      _setHomeStop(stop);
      _origin = stop;
    });
    if (_sheet.isAttached && _sheet.size < _sheetRest) _restSheet();
    _showHomeOnMap(keepZoom: true);
  }

  // ---------------------------------------------------------------------------
  // Map camera

  double get _topCover => MediaQuery.of(context).padding.top + 72;

  void _animateTo(LatLng center, double zoom) {
    if (!_mapReady) return;
    final from = _map.camera;
    if (MediaQuery.of(context).disableAnimations) {
      _map.move(center, zoom);
      return;
    }
    _camera.stop();
    final curve = CurvedAnimation(parent: _camera, curve: Curves.easeInOutCubic);
    void step() {
      final t = curve.value;
      _map.move(
        LatLng(
          from.center.latitude + (center.latitude - from.center.latitude) * t,
          from.center.longitude + (center.longitude - from.center.longitude) * t,
        ),
        from.zoom + (zoom - from.zoom) * t,
      );
    }

    curve.addListener(step);
    _camera.forward(from: 0).whenCompleteOrCancel(() {
      curve.removeListener(step);
      curve.dispose();
    });
  }

  /// Centres the home map on the user (or the stop, when they are far apart),
  /// in the part of the map that the sheet leaves free.
  void _showHomeOnMap({bool keepZoom = false}) {
    if (!_mapReady) return;
    final stop = _homeStop;
    LatLng? target = stop == null || stop.lat == 0 ? null : LatLng(stop.lat, stop.lon);
    final user = _currentLat == null ? null : LatLng(_currentLat!, _currentLon!);
    if (!keepZoom && user != null && (target == null || const Distance()(user, target) < 1200)) target = user;
    target ??= _copenhagen;
    final zoom = keepZoom ? _map.camera.zoom : 15.0;
    final free = _area.height * (1 - _sheetRest);
    final shift = _area.height / 2 - (_topCover + free) / 2;
    final p = _map.camera.projectAtZoom(target, zoom) + Offset(0, shift);
    _animateTo(_map.camera.unprojectAtZoom(p, zoom), zoom);
  }

  void _showTripOnMap() {
    if (!_mapReady || _area.isEmpty) return;
    final points = _tripOnMap().points;
    if (points.length < 2) return;
    final target = CameraFit.coordinates(
      coordinates: points,
      padding: EdgeInsets.fromLTRB(56, _topCover + 44, 56, _area.height * _sheetRest + 44),
      maxZoom: 15,
    ).fit(_map.camera);
    _animateTo(target.center, target.zoom);
  }

  TripOnMap _tripOnMap() =>
      TripOnMap(_trips.where((t) => t.idx == _selectedTrip).firstOrNull, origin: _origin, destination: _destination);

  void _onMapMoved(MapCamera camera, bool hasGesture) {
    if (!hasGesture || _hasSearched || _loadedFor == null) return;
    final moved = const Distance()(_loadedFor!, _visibleCenter(camera)) > 700;
    if (moved != _moved) setState(() => _moved = moved);
  }

  /// Middle of the map area above the sheet.
  LatLng _visibleCenter(MapCamera camera) =>
      camera.screenOffsetToLatLng(Offset(_area.width / 2, (_topCover + _area.height * (1 - _sheetRest)) / 2));

  void _restSheet() {
    // After the frame: switching between home and results replaces the
    // panel's scroll view, which ends any animation already running.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_sheet.isAttached) return;
      _sheet.animateTo(_sheetRest, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  // ---------------------------------------------------------------------------

  Future<void> _pickDestination() async {
    final s = await StationPickerModal.show(context, title: I18n.t(context, "trip_dest"));
    if (s == null || !mounted) return;
    setState(() {
      _destination = s;
      _collapsed = true;
    });
    // The starting point may still be on its way.
    if (_origin.id.isEmpty) await _locating;
    if (mounted) await _searchTrips();
  }

  /// Back from the results to the home map.
  void _closeResults() {
    _searchSeq++;
    setState(() {
      _hasSearched = false;
      _collapsed = false;
      _isLoading = false;
      _trips = [];
      _lastResult = null;
      _selectedTrip = null;
      _destination = Station(id: "", name: "");
      _resetToNow();
      if (_homeStop != null) _origin = _homeStop!;
    });
    _restSheet();
    if (_homeStop == null) {
      _autoLocateOrigin();
    } else {
      _showHomeOnMap();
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
    _restSheet();
    _showTripOnMap();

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
      passlist: true,
      useBus: _filterBus,
      useTrain: _filterTrain || _filterStog,
      useMetro: _filterMetro,
    );

    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _trips = res.data;
      _lastResult = res;
      _isLoading = false;
      final shown = res.data.where(_tripMatchesFilters);
      final now = DateTime.now();
      // On the map: the first one that can still be caught.
      _selectedTrip = (shown.where((t) => !TripTimes.of(t, now).missed(now)).firstOrNull ?? shown.firstOrNull)?.idx;
    });
    _showTripOnMap();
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
    final onThisTab = context.watch<NavigationController>().current == AppTab.trip;
    return PopScope(
      canPop: !_hasSearched || !onThisTab,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _hasSearched && _nav?.current == AppTab.trip) _closeResults();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: LayoutBuilder(
          builder: (context, box) {
            _area = box.biggest;
            return Stack(
              children: [
                Positioned.fill(child: _buildMap(context)),
                if (_moved && !_hasSearched) _buildSearchHere(context),
                _buildLocateButton(context),
                _buildSheet(context),
                Positioned(
                  left: 0,
                  right: 0,
                  top: MediaQuery.of(context).padding.top + 8,
                  child: _buildTopBar(context),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildMap(BuildContext context) {
    final stop = _homeStop;
    return AppMap(
      controller: _map,
      bottomInset: _area.height * _sheetRest,
      options: MapOptions(
        initialCenter: _copenhagen,
        initialZoom: 13,
        minZoom: 6,
        maxZoom: 18.5,
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
        onPositionChanged: _onMapMoved,
        onMapReady: () {
          _mapReady = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _hasSearched ? _showTripOnMap() : _showHomeOnMap();
          });
        },
      ),
      children: [
        if (_hasSearched)
          ..._tripOnMap().layers(context)
        else
          MarkerLayer(
            markers: [
              for (final s in _stops)
                if (s.id != stop?.id)
                  Marker(
                    point: LatLng(s.lat, s.lon),
                    width: 44,
                    height: 44,
                    child: Semantics(
                      button: true,
                      label: s.name,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _selectStop(s),
                        child: const _StopDot(size: 14),
                      ),
                    ),
                  ),
              if (_currentLat != null) userMarker(LatLng(_currentLat!, _currentLon!)),
              if (stop != null && stop.lat != 0) ...[
                Marker(point: LatLng(stop.lat, stop.lon), width: 20, height: 20, child: const _StopDot(size: 18)),
                Marker(
                  point: LatLng(stop.lat, stop.lon),
                  width: 240,
                  height: 30,
                  alignment: const Alignment(0, -1.9),
                  child: Center(child: MapLabel(splitStationName(stop.name).$1, lines: _homeStopLines)),
                ),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildSearchHere(BuildContext context) {
    final theme = Theme.of(context);
    return Positioned(
      top: _topCover + 4,
      left: 0,
      right: 0,
      child: Center(
        child: Material(
          color: theme.colorScheme.surface,
          elevation: 3,
          shadowColor: Colors.black38,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () async {
              final stops = await _loadStops(_visibleCenter(_map.camera));
              if (stops.isNotEmpty && mounted) _selectStop(stops.first);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(I18n.t(context, "map_search_here"), style: theme.textTheme.labelLarge),
            ),
          ),
        ),
      ),
    );
  }

  /// Round button just above the sheet; hides when the sheet covers the map.
  Widget _buildLocateButton(BuildContext context) {
    if (_hasSearched) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _sheet,
      builder: (context, child) {
        final size = _sheet.isAttached ? _sheet.size : _sheetRest;
        return Positioned(
          right: 16,
          bottom: _area.height * size + 14,
          child: IgnorePointer(
            ignoring: size > 0.7,
            child: AnimatedOpacity(
              opacity: size > 0.7 ? 0 : 1,
              duration: const Duration(milliseconds: 150),
              child: child,
            ),
          ),
        );
      },
      child: Material(
        color: cs.surface,
        shape: const CircleBorder(),
        elevation: 3,
        shadowColor: Colors.black38,
        child: IconButton(
          tooltip: I18n.t(context, "station_get_current_location"),
          onPressed: _locatingOrigin ? null : _autoLocateOrigin,
          icon: _locatingOrigin
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.my_location_rounded),
        ),
      ),
    );
  }

  Widget _buildSheet(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final max = _area.height <= 0 ? 0.9 : (1 - _topCover / _area.height).clamp(_sheetRest + 0.05, 0.95);
    return DraggableScrollableSheet(
      controller: _sheet,
      initialChildSize: _sheetRest,
      minChildSize: _sheetMin,
      maxChildSize: max,
      snap: true,
      snapSizes: const [_sheetRest],
      builder: (context, scroll) => DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: const [BoxShadow(blurRadius: 14, color: Color(0x2917212B), offset: Offset(0, -2))],
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: FlatLists(
            child: SingleChildScrollView(
              key: ValueKey(_hasSearched),
              controller: scroll,
              physics: const ClampingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(color: cs.outlineVariant, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  ...(_hasSearched ? _resultsContent(context) : _homeContent(context)),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _homeContent(BuildContext context) {
    final stop = _homeStop;
    return [
      HomeWorkBar(onGo: _goFromHere),
      const UpcomingReminders(),
      SmartHomeSection(lat: _currentLat, lon: _currentLon, onOpen: _openRoute),
      if (stop != null)
        StopDepartures(
          stop: stop,
          showDistance: _currentLat != null,
          onLines: (lines) => setState(() => _homeStopLines = lines),
        )
      else
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            I18n.t(context, "station_locating"),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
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
    ];
  }

  List<Widget> _resultsContent(BuildContext context) {
    final theme = Theme.of(context);
    final habits = context.watch<HabitsStore>();
    final displayedTrips = _trips.where(_tripMatchesFilters).toList();
    final scoredTrips = habits.smartService.scoreProposals(displayedTrips);
    if (_sortBySmartRank) {
      scoredTrips.sort((a, b) => b.score.compareTo(a.score));
    }
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    PillButton(label: _whenLabel(context), onPressed: _openWhenSheet),
                    const SizedBox(width: 8),
                    PillButton(label: _modesLabel(context), onPressed: _openModesSheet),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: I18n.t(context, "trip_search_again"),
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _isLoading ? null : _searchTrips,
            ),
            PopupMenuButton<bool>(
              tooltip: I18n.t(context, _sortBySmartRank ? "sort_habit" : "sort_earliest"),
              icon: const Icon(Icons.sort_rounded),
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
            ),
          ],
        ),
      ),
      SizedBox(height: 2, child: _isLoading ? const LinearProgressIndicator(minHeight: 2) : null),
      if (_lastResult != null && !_isLoading && DataStatusBanner.needsBanner(_lastResult!.source, _lastResult!.failure))
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: DataStatusBanner.of(_lastResult!, onRetry: _searchTrips, flat: true),
        ),
      for (final (i, item) in scoredTrips.indexed) ...[
        if (i > 0) const Divider(),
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
            selected: item.trip.idx == _selectedTrip,
            onTap: () {
              setState(() => _selectedTrip = item.trip.idx);
              _showTripOnMap();
            },
            onTripSelected: () {
              habits.recordTripChoice(_origin, _destination, item.trip, displayedTrips);
            },
          ),
        ),
      ],
      if (scoredTrips.isEmpty && !_isLoading && !(_lastResult?.hasFailure ?? false))
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            I18n.t(context, "trip_no_results"),
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      // Also keeps the times of trips with reminders up to date.
      const UpcomingReminders(),
    ];
  }

  // ---------------------------------------------------------------------------
  // Bar over the map

  Widget _floating({required Widget child, double radius = 28}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 4,
      shadowColor: Colors.black38,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );

  Widget _buildTopBar(BuildContext context) {
    final Widget bar;
    if (!_hasSearched) {
      bar = _buildSearchPill(context);
    } else if (_collapsed) {
      bar = _buildSearchSummary(context);
    } else {
      bar = _buildSearchForm(context);
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
      child: KeyedSubtree(key: ValueKey((_hasSearched, _collapsed)), child: bar),
    );
  }

  Widget _buildSearchPill(BuildContext context) {
    final theme = Theme.of(context);
    return _floating(
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: _pickDestination,
                child: Padding(
                  padding: const EdgeInsets.only(left: 20),
                  child: Row(
                    children: [
                      const Icon(Icons.search_rounded),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          I18n.t(context, "trip_dest_placeholder"),
                          style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SettingsAction(),
            const SizedBox(width: 4),
          ],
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

    return _floating(
      radius: 20,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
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
                              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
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
                    text: _destination.name.isNotEmpty ? _destination.name : I18n.t(context, "trip_dest_placeholder"),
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
    );
  }

  /// One line with the route while results show; tap to edit it.
  Widget _buildSearchSummary(BuildContext context) {
    final theme = Theme.of(context);
    return _floating(
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            const SizedBox(width: 4),
            IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: _closeResults,
            ),
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _collapsed = false),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: RouteTitle(
                    _origin.name,
                    _destination.name,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: I18n.t(context, "trip_swap"),
              icon: const Icon(Icons.swap_vert_rounded),
              onPressed: () {
                _swapStations();
                _maybeSearch();
              },
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

/// A stop on the home map: a white dot with a dark rim.
class _StopDot extends StatelessWidget {
  final double size;

  const _StopDot({required this.size});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF17212B), width: size > 15 ? 3.5 : 2.5),
        ),
      ),
    );
  }
}
