import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n/translations.dart';
import '../models/station.dart';
import '../models/trip.dart';
import '../services/api/hafas_parser.dart';
import '../services/api_client.dart';
import '../services/device_calendar.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/smart/commute_habits.dart';
import '../services/smart/last_trip.dart';
import '../services/smart_transit_service.dart';
import '../services/trip_reminders.dart';
import '../state/favorites_store.dart';
import '../state/habits_store.dart';
import '../theme/status_palette.dart';
import 'ios.dart';

/// Opens a trip search. With [arriveBy] the trip must arrive by then.
typedef OpenRoute = void Function(Station origin, Station destination, {DateTime? arriveBy});

/// What the home screen can say without being asked: the next event in the
/// calendar, the last trip home in the evening, and the next departures of
/// the routes the user usually takes at this time.
class SmartHomeSection extends StatefulWidget {
  final OpenRoute onOpen;

  /// Replaced in tests.
  final DeviceCalendar? calendar;
  final DateTime Function()? now;
  final Future<(double, double)?> Function()? locate;

  const SmartHomeSection({super.key, required this.onOpen, this.calendar, this.now, this.locate});

  @override
  State<SmartHomeSection> createState() => _SmartHomeSectionState();
}

class _Route {
  final RoutePrediction route;
  final List<TripProposal> trips;
  const _Route(this.route, this.trips);
}

class _SmartHomeSectionState extends State<SmartHomeSection> with WidgetsBindingObserver {
  static const String _calendarHiddenKey = 'spor_calendar_offer_hidden';
  static const String _notifyAskedKey = 'spor_commute_permission_asked';
  static const Duration _maxAge = Duration(minutes: 2);

  late final DeviceCalendar _calendar = widget.calendar ?? DeviceCalendar();

  List<_Route> _routes = const [];
  TripProposal? _lastTrip;
  CalendarEvent? _event;
  TripProposal? _eventTrip;
  Station? _eventPlace;
  bool _offerCalendar = false;

  double? _lat;
  double? _lon;
  DateTime? _loadedAt;
  bool _loading = false;
  Timer? _tick;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    // Keeps "in N min" right; new data is only fetched when it is old.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      final visible =
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused && TickerMode.valuesOf(context).enabled;
      if (!mounted || !visible) return;
      setState(() {});
      _refresh();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  /// Position without asking for permission: this section never prompts.
  Future<(double, double)?> _locate() async {
    if (widget.locate != null) return widget.locate!();
    final loc = await LocationService.getCurrentPosition(requestIfNotGranted: false);
    return loc.isSuccess && loc.lat != null && loc.lon != null ? (loc.lat!, loc.lon!) : null;
  }

  Future<void> _refresh({bool force = false}) async {
    if (!mounted || _loading) return;
    final now = _now();
    if (!force && _loadedAt != null && now.difference(_loadedAt!) < _maxAge) return;
    _loading = true;
    try {
      final at = await _locate();
      if (!mounted) return;
      _lat = at?.$1;
      _lon = at?.$2;
      final client = context.read<RejseplanenApiClient>();
      final favorites = context.read<FavoritesStore>();
      final habits = context.read<HabitsStore>().smartService;
      await Future.wait([
        _loadRoutes(client, favorites, habits),
        _loadLastTrip(client, favorites.home, now),
        _loadEvent(client, now),
      ]);
      _loadedAt = now;
      await _askToNotify(habits, now);
    } finally {
      _loading = false;
    }
  }

  Future<void> _loadRoutes(RejseplanenApiClient client, FavoritesStore favorites, SmartTransitService habits) async {
    final routes = habits
        .predictRoutes(favoriteTrips: favorites.favoriteTrips, currentLat: _lat, currentLon: _lon, limit: 4)
        // Only routes the user really travelled, not mere favourites.
        .where((r) => habits.commuteEvents.any((e) => _same(e.origin, r.origin, e.dest, r.dest)))
        .take(2);
    final loaded = await Future.wait([
      for (final r in routes)
        client.getTrips(r.origin.id, r.dest.id).then((res) => _Route(r, res.hasFailure ? const [] : res.data)),
    ]);
    if (mounted) setState(() => _routes = loaded);
  }

  static bool _same(Station a, Station b, Station c, Station d) =>
      (a.id == b.id && c.id == d.id) || (a.id == d.id && c.id == b.id);

  Future<void> _loadLastTrip(RejseplanenApiClient client, Station? home, DateTime now) async {
    TripProposal? found;
    final away =
        home != null &&
        _lat != null &&
        ((home.lat == 0 && home.lon == 0) || Geolocator.distanceBetween(_lat!, _lon!, home.lat, home.lon) > 1000);
    if (away && isLastTripTime(now)) {
      final end = serviceEnd(now);
      final res = await client.getTrips(
        '',
        home.id,
        originLat: _lat,
        originLon: _lon,
        dateStr: _date(end),
        timeStr: _clock(end),
        searchForArrival: true,
      );
      if (!res.hasFailure && !res.isMock) found = findLastTrip(res.data, now);
    }
    if (mounted) setState(() => _lastTrip = found);
  }

  Future<void> _loadEvent(RejseplanenApiClient client, DateTime now) async {
    if (!_calendar.isSupported) return;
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

  static TripLeg? _ride(TripProposal t) => t.legs.where((l) => !l.isWalk).firstOrNull;

  Station get _here =>
      Station(id: '', name: I18n.t(context, 'smart_here'), lat: _lat ?? 0, lon: _lon ?? 0, types: const ['ADR']);

  /// The next two departures as one line each.
  List<Widget> _departures(_Route r, DateTime now) {
    final theme = Theme.of(context);
    final palette = StatusPalette.of(context);
    final origin = r.route.origin;
    final walk = _lat == null || (origin.lat == 0 && origin.lon == 0)
        ? null
        : TripReminders.walkMinutes(Geolocator.distanceBetween(_lat!, _lon!, origin.lat, origin.lon));

    final rows = <Widget>[];
    for (final t in r.trips) {
      if (rows.length == 2) break;
      final ride = _ride(t);
      final dep = ride == null ? null : NotificationService.stopDateTime(ride.origin, now);
      if (ride == null || dep == null || dep.isBefore(now)) continue;
      final mins = dep.difference(now).inMinutes;
      final delay = HafasParser.delayMinutes(
        time: ride.origin.time,
        date: ride.origin.date,
        rtTime: ride.origin.rtTime,
        rtDate: ride.origin.rtDate,
      );
      final track = ride.origin.track;
      final (String, Color)? note = t.hasCancelledLeg
          ? (I18n.t(context, 'status_cancelled'), theme.colorScheme.error)
          : walk != null && walk > mins
          ? (I18n.t(context, 'smart_too_late'), palette.warn)
          : delay > 0
          ? (I18n.t(context, 'board_late', {'min': '$delay'}), palette.warn)
          : null;
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _clock(dep),
                  style: TextStyle(fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface),
                ),
                TextSpan(
                  text: [
                    '  ${ride.name}',
                    if (track.isNotEmpty && track != '-') '${I18n.t(context, 'trip_platform')} $track',
                    mins < 1 ? I18n.t(context, 'board_now') : I18n.t(context, 'duration_min', {'n': '$mins'}),
                  ].join(' · '),
                ),
                if (note != null)
                  TextSpan(
                    text: ' · ${note.$1}',
                    style: TextStyle(color: note.$2, fontWeight: FontWeight.w500),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (rows.isNotEmpty && walk != null) {
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(I18n.t(context, 'smart_walk_to_stop', {'min': '$walk'})),
        ),
      );
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final now = _now();
    final home = context.watch<FavoritesStore>().home;
    final event = _event;
    final eventTrip = _eventTrip;
    final last = _lastTrip;
    final lastRide = last == null ? null : _ride(last);
    final lastDep = lastRide == null ? null : NotificationService.stopDateTime(lastRide.origin, now);

    final top = <Widget>[
      if (event != null && eventTrip != null && _eventPlace != null && event.start.isAfter(now))
        GroupedRow(
          leading: const RowIcon(Icons.event_rounded),
          title: Text('${_clock(event.start)} ${event.title}'),
          subtitle: Text(
            I18n.t(context, 'smart_event_leave', {
              'time': _clock(_start(eventTrip, now) ?? now),
              'place': _eventPlace!.name,
            }),
          ),
          onTap: () => widget.onOpen(_here, _eventPlace!, arriveBy: event.start.subtract(const Duration(minutes: 5))),
        ),
      if (home != null && lastRide != null && lastDep != null && lastDep.isAfter(now))
        GroupedRow(
          leading: const RowIcon(Icons.nightlight_round),
          title: Text(I18n.t(context, 'smart_last_title', {'time': _clock(lastDep)})),
          subtitle: Text(I18n.t(context, 'smart_last_body', {'line': lastRide.name, 'station': lastRide.origin.name})),
          onTap: () => widget.onOpen(_here, home, arriveBy: serviceEnd(now)),
        ),
      if (_offerCalendar)
        GroupedRow(
          leading: const RowIcon(Icons.event_rounded),
          title: Text(I18n.t(context, 'smart_calendar_title')),
          subtitle: Text(I18n.t(context, 'smart_calendar_body')),
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: I18n.t(context, 'smart_calendar_hide'),
            onPressed: _hideCalendarOffer,
          ),
          onTap: _turnOnCalendar,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (top.isNotEmpty) GroupedSection(separatorIndent: 72, children: top),
        if (_routes.isNotEmpty) ...[
          SectionTitle(I18n.t(context, 'smart_commute_title')),
          GroupedSection(
            children: [
              for (final r in _routes)
                InkWell(
                  onTap: () => widget.onOpen(r.route.origin, r.route.dest),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: DefaultTextStyle.merge(
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${r.route.origin.name} → ${r.route.dest.name}',
                            style: Theme.of(context).textTheme.bodyLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          ..._departures(r, now),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
