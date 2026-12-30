import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../i18n/translations.dart';
import '../models/station.dart';
import '../models/trip.dart';
import '../services/api/hafas_parser.dart';
import '../services/api_client.dart';
import '../services/device_calendar.dart';
import '../services/notification_service.dart';
import '../services/smart/commute_habits.dart';
import '../services/smart/last_trip.dart';
import '../services/smart_transit_service.dart';
import '../services/trip_reminders.dart';
import '../state/favorites_store.dart';
import '../state/habits_store.dart';
import '../theme/status_palette.dart';
import '../state/navigation_controller.dart';
import 'ios.dart';
import 'route_title.dart';
import 'transit_badge.dart';
import 'trip_bar.dart';

/// Opens a trip search, from where the user is when [origin] is null. With
/// [arriveBy] the trip must arrive by then.
typedef OpenRoute = void Function(Station? origin, Station destination, {DateTime? arriveBy});

/// What the home screen can say without being asked: the next event in the
/// calendar, the last trip home in the evening, and the next departures of
/// the route the user usually takes at this time. Takes no space when there
/// is nothing to say.
class SmartHomeSection extends StatefulWidget {
  /// Where the user is, when known. This section never asks for it.
  final double? lat;
  final double? lon;
  final OpenRoute onOpen;

  /// Replaced in tests.
  final DeviceCalendar? calendar;
  final DateTime Function()? now;

  const SmartHomeSection({super.key, this.lat, this.lon, required this.onOpen, this.calendar, this.now});

  @override
  State<SmartHomeSection> createState() => _SmartHomeSectionState();
}

class _SmartHomeSectionState extends State<SmartHomeSection> with WidgetsBindingObserver {
  static const String _calendarHiddenKey = 'spor_calendar_offer_hidden';
  static const String _notifyAskedKey = 'spor_commute_permission_asked';
  static const Duration _maxAge = Duration(minutes: 2);

  late final DeviceCalendar _calendar = widget.calendar ?? DeviceCalendar();

  RoutePrediction? _route;
  List<TripProposal> _routeTrips = const [];
  LastTrip? _lastTrip;

  /// The last trip hardly changes during an evening and takes a few searches
  /// to find, so it is looked up less often than the rest.
  static const Duration _lastTripMaxAge = Duration(minutes: 15);
  DateTime? _lastTripAt;
  String? _lastTripFor;
  CalendarEvent? _event;
  TripProposal? _eventTrip;
  Station? _eventPlace;
  bool _offerCalendar = false;

  double? get _lat => widget.lat;
  double? get _lon => widget.lon;
  DateTime? _loadedAt;
  bool _loading = false;
  bool _foreground = true;

  /// The position changed while loading.
  bool _again = false;
  Timer? _tick;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    // Keeps the minutes right; new data is only fetched when it is old.
    _tick = Timer.periodic(const Duration(seconds: 20), (_) => _onTick());
  }

  void _onTick() {
    if (!mounted || !_foreground || context.read<NavigationController>().current != AppTab.trip) return;
    setState(() {});
    _refresh();
  }

  @override
  void didUpdateWidget(SmartHomeSection old) {
    super.didUpdateWidget(old);
    // The position arrives a moment after the first build.
    if (old.lat == null && widget.lat != null) _refresh(force: true);
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _onTick();
  }

  Future<void> _refresh({bool force = false}) async {
    if (!mounted) return;
    if (_loading) {
      _again = _again || force;
      return;
    }
    final now = _now();
    if (!force && _loadedAt != null && now.difference(_loadedAt!) < _maxAge) return;
    _loading = true;
    try {
      final client = context.read<RejseplanenApiClient>();
      final favorites = context.read<FavoritesStore>();
      final habits = context.read<HabitsStore>().smartService;
      await Future.wait([
        _loadRoute(client, favorites, habits),
        _loadLastTrip(client, favorites.home, now),
        _loadEvent(client, now),
      ]);
      _loadedAt = now;
      await _askToNotify(habits, now);
    } finally {
      _loading = false;
    }
    if (_again) {
      _again = false;
      await _refresh(force: true);
    }
  }

  Future<void> _loadRoute(RejseplanenApiClient client, FavoritesStore favorites, SmartTransitService habits) async {
    final route = habits.usualRoute(favoriteTrips: favorites.favoriteTrips, currentLat: _lat, currentLon: _lon);
    final res = route == null ? null : await client.getTrips(route.origin.id, route.dest.id);
    if (!mounted) return;
    setState(() {
      // A failed refresh keeps the departures that are already there.
      if (res != null && res.hasFailure && _route?.origin.id == route!.origin.id && _route?.dest.id == route.dest.id) {
        return;
      }
      _route = route;
      _routeTrips = res?.data ?? const [];
    });
  }

  Future<void> _loadLastTrip(RejseplanenApiClient client, Station? home, DateTime now) async {
    final away =
        home != null &&
        _lat != null &&
        ((home.lat == 0 && home.lon == 0) || Geolocator.distanceBetween(_lat!, _lon!, home.lat, home.lon) > 1000);
    if (!away || !isLastTripTime(now)) {
      _lastTripAt = null;
      if (mounted) setState(() => _lastTrip = null);
      return;
    }
    final lat = _lat!;
    final lon = _lon!;
    // About 100 m: moving on means other stops and another last trip.
    final place = '${home.id}|${lat.toStringAsFixed(3)}|${lon.toStringAsFixed(3)}';
    final at = _lastTripAt;
    final known = _lastTrip;
    final gone = known != null && !(_rideStart(known.trip, now)?.isAfter(now) ?? false);
    if (at != null && _lastTripFor == place && !gone && now.difference(at) < _lastTripMaxAge) return;

    var failed = false;
    final found = await searchLastTrip(now, (by) async {
      final res = await client.getTrips(
        '',
        home.id,
        originLat: lat,
        originLon: lon,
        dateStr: _date(by ?? now),
        timeStr: _clock(by ?? now),
        searchForArrival: by != null,
      );
      if (!res.hasFailure && !res.isMock) return res.data;
      failed = true;
      return null;
    });
    if (!mounted) return;
    // A failed search keeps what is known for this place, and tries again.
    if (failed && _lastTripFor == place && !gone) return;
    _lastTripAt = failed ? null : now;
    _lastTripFor = place;
    setState(() => _lastTrip = found);
  }

  Future<void> _loadEvent(RejseplanenApiClient client, DateTime now) async {
    // Routes to events need live data.
    if (!_calendar.isSupported || !context.read<AppConfig>().hasApiKey) return;
    if (!await _calendar.hasPermission()) {
      final prefs = await SharedPreferences.getInstance();
      final hidden = prefs.getBool(_calendarHiddenKey) ?? false;
      if (mounted) {
        setState(() {
          _offerCalendar = !hidden;
          _event = null;
        });
      }
      return;
    }
    final event = await _calendar.nextWithPlace(now);
    TripProposal? trip;
    Station? place;
    if (event != null && _lat != null) {
      if (_event?.place == event.place) place = _eventPlace;
      if (place == null) {
        final found = await client.searchLocations(event.place);
        if (!found.isMock) place = found.data.firstOrNull;
      }
      if (place != null) {
        final by = event.start.subtract(const Duration(minutes: 5));
        final res = await client.getTrips(
          '',
          place.id,
          originLat: _lat,
          originLon: _lon,
          dateStr: _date(by),
          timeStr: _clock(by),
          searchForArrival: true,
        );
        // The latest one that is still on time and can be caught.
        if (!res.hasFailure && !res.isMock) {
          for (final t in res.data) {
            final dep = _start(t, now);
            if (t.hasCancelledLeg || dep == null || dep.isBefore(now)) continue;
            if (trip == null || dep.isAfter(_start(trip, now)!)) trip = t;
          }
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _offerCalendar = false;
      _event = event;
      _eventPlace = place;
      _eventTrip = trip;
    });
  }

  /// Alerts about regular trips need the notification permission. Ask once,
  /// when the first regular trip has been learned.
  Future<void> _askToNotify(SmartTransitService habits, DateTime now) async {
    if (findCommuteHabits(habits.commuteEvents, now).isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_notifyAskedKey) ?? false) return;
    await prefs.setBool(_notifyAskedKey, true);
    final notifications = NotificationService();
    if (!await notifications.areNotificationsEnabled()) await notifications.requestPermission();
  }

  Future<void> _turnOnCalendar() async {
    final granted = await _calendar.requestPermission();
    if (granted) {
      await _refresh(force: true);
    } else {
      await _hideCalendarOffer();
    }
  }

  Future<void> _hideCalendarOffer() async {
    if (mounted) setState(() => _offerCalendar = false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_calendarHiddenKey, true);
  }

  // ---------------------------------------------------------------------------

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';
  static String _date(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

  static DateTime? _start(TripProposal t, DateTime now) =>
      t.legs.isEmpty ? null : NotificationService.stopDateTime(t.legs.first.origin, now);

  static DateTime? _rideStart(TripProposal t, DateTime now) {
    final ride = _ride(t);
    return ride == null ? null : NotificationService.stopDateTime(ride.origin, now);
  }

  static TripLeg? _ride(TripProposal t) => t.legs.where((l) => !l.isWalk).firstOrNull;

  /// Titles here weigh the same as the stop names below them.
  static const TextStyle _strong = TextStyle(fontWeight: FontWeight.w600);

  /// The usual route with its next two departures.
  Widget? _usualRoute(DateTime now) {
    final route = _route;
    if (route == null) return null;
    final theme = Theme.of(context);
    final palette = StatusPalette.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final origin = route.origin;
    final walk = _lat == null || (origin.lat == 0 && origin.lon == 0)
        ? null
        : TripReminders.walkMinutes(Geolocator.distanceBetween(_lat!, _lon!, origin.lat, origin.lon));

    final rows = <Widget>[];
    for (final t in _routeTrips) {
      if (rows.length == 2) break;
      final ride = _ride(t);
      final dep = ride == null ? null : NotificationService.stopDateTime(ride.origin, now);
      if (ride == null || dep == null || dep.isBefore(now)) continue;
      final mins = (dep.difference(now).inSeconds / 60).ceil();
      final delay = HafasParser.delayMinutes(
        time: ride.origin.time,
        date: ride.origin.date,
        rtTime: ride.origin.rtTime,
        rtDate: ride.origin.rtDate,
      );
      final track = ride.origin.track;
      final (String, Color)? note = t.hasCancelledLeg
          ? (I18n.t(context, 'status_cancelled'), palette.bad)
          : walk != null && walk > mins
          ? (I18n.t(context, 'smart_too_late'), palette.warn)
          : delay > 0
          ? (I18n.t(context, 'board_late', {'min': '$delay'}), palette.warn)
          : null;
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              TransitBadge(text: ride.name, typeCode: ride.type, height: 24, width: TransitBadge.column),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: [
                          _clock(dep),
                          if (track.isNotEmpty && track != '-') '${I18n.t(context, 'trip_platform')} $track',
                        ].join(' · '),
                      ),
                      if (note != null)
                        TextSpan(
                          text: ' · ${note.$1}',
                          style: TextStyle(color: note.$2, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ),
              const SizedBox(width: 8),
              if (mins < 1)
                Text(I18n.t(context, 'board_now'), style: theme.textTheme.titleSmall)
              else
                BigMinutes('trip_in_min', mins, size: 20),
            ],
          ),
        ),
      );
    }
    if (rows.isEmpty) return null;
    return InkWell(
      onTap: () => widget.onOpen(route.origin, route.dest),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: RouteTitle(
                    route.origin.name,
                    route.dest.name,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (walk != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    I18n.t(context, 'smart_walk_to_stop', {'min': '$walk'}),
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ],
            ),
            ...rows,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = _now();
    final home = context.watch<FavoritesStore>().home;
    final event = _event;
    final eventTrip = _eventTrip;
    final last = _lastTrip;
    final lastRide = last == null ? null : _ride(last.trip);
    final lastDep = last == null ? null : _rideStart(last.trip, now);
    final later = last?.later;
    final laterDep = later == null ? null : _rideStart(later, now);

    final top = <Widget>[
      ?_usualRoute(now),
      if (event != null && eventTrip != null && _eventPlace != null && event.start.isAfter(now))
        GroupedRow(
          title: Text('${_clock(event.start)} ${event.title}', style: _strong),
          subtitle: Text(
            I18n.t(context, 'smart_event_leave', {
              'time': _clock(_start(eventTrip, now) ?? now),
              'place': _eventPlace!.name,
            }),
          ),
          onTap: () => widget.onOpen(null, _eventPlace!, arriveBy: event.start.subtract(const Duration(minutes: 5))),
        ),
      if (home != null && lastRide != null && lastDep != null && lastDep.isAfter(now))
        GroupedRow(
          // The time to set out, as in the results; the ride's own time
          // follows when there is a walk first.
          title: Text(I18n.t(context, 'smart_last_title', {'time': last!.trip.depTime}), style: _strong),
          subtitle: Text(
            [
              [
                I18n.t(context, last.trip.legs.first.isWalk ? 'smart_last_body_walk' : 'smart_last_body', {
                  'line': lastRide.name,
                  'station': lastRide.origin.name,
                  'time': _clock(lastDep),
                }),
                if (last.trip.changes == 1) I18n.t(context, 'trip_changes_1'),
                if (last.trip.changes > 1) I18n.t(context, 'trip_changes_n', {'n': '${last.trip.changes}'}),
              ].join(' · '),
              if (laterDep != null) I18n.t(context, 'smart_last_later', {'time': _clock(laterDep)}),
            ].join('\n'),
          ),
          // Searching up to its arrival puts this trip among the results.
          onTap: () => widget.onOpen(
            null,
            home,
            arriveBy: NotificationService.stopDateTime(last.trip.legs.last.destination, now) ?? serviceEnd(now),
          ),
        ),
      if (_offerCalendar)
        GroupedRow(
          title: Text(I18n.t(context, 'smart_calendar_title'), style: _strong),
          subtitle: Text(I18n.t(context, 'smart_calendar_body')),
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: I18n.t(context, 'smart_calendar_hide'),
            onPressed: _hideCalendarOffer,
          ),
          onTap: _turnOnCalendar,
        ),
    ];

    if (top.isEmpty) return const SizedBox.shrink();
    return GroupedSection(children: top);
  }
}
