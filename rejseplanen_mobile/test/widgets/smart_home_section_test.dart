import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/api_client.dart';
import 'package:mobile/services/device_calendar.dart';
import 'package:mobile/services/smart/delay_history.dart';
import 'package:mobile/state/favorites_store.dart';
import 'package:mobile/state/habits_store.dart';
import 'package:mobile/state/navigation_controller.dart';
import 'package:mobile/widgets/leg_notices.dart';
import 'package:mobile/widgets/smart_home_section.dart';
import 'package:mobile/widgets/trip_insights.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _a = Station(id: '1', name: 'Nørreport St.', lat: 55.683, lon: 12.571);
final _home = Station(id: '3', name: 'Valby St.', lat: 55.664, lon: 12.514);

TripProposal _withWalkAndChange() {
  TripStop stop(String name, String time) =>
      TripStop(name: name, time: time, date: '2026-12-31', track: '1', rtTime: time);
  TripLeg leg(String type, String name, TripStop from, TripStop to) =>
      TripLeg(type: type, name: name, direction: '', notes: '', origin: from, destination: to);
  return TripProposal(
    idx: 'w',
    durationMin: 30,
    depTime: '00:34',
    arrTime: '01:04',
    changes: 1,
    legs: [
      leg('WALK', '', stop('Her', '00:34'), stop('Nørreport St.', '00:36')),
      leg('S-Tog', 'B', stop('Nørreport St.', '00:36'), stop('Hovedbanen', '00:41')),
      leg('S-Tog', 'C', stop('Hovedbanen', '00:51'), stop('Valby St.', '01:04')),
    ],
  );
}

TripProposal _trip(String dep, String arr, {String date = '2026-12-30', bool fewerCars = false}) => TripProposal(
  idx: dep,
  durationMin: 20,
  depTime: dep,
  arrTime: arr,
  changes: 0,
  legs: [
    TripLeg(
      type: 'S-Tog',
      name: 'C',
      direction: 'Frederikssund',
      notes: 'Forsinkelser\nCykelreservering kræves',
      notices: const ['Forsinkelser'],
      fewerCars: fewerCars,
      origin: TripStop(name: 'Nørreport St.', time: dep, date: date, track: '2', rtTime: dep),
      destination: TripStop(name: 'Valby St.', time: arr, date: date, track: '1', rtTime: arr),
    ),
  ],
);

class _Client extends Fake implements RejseplanenApiClient {
  int calls = 0;
  TripProposal last = _trip('00:37', '00:57', date: '2026-12-31');
  @override
  Future<ApiResult<List<TripProposal>>> getTrips(
    String originId,
    String destId, {
    double? originLat,
    double? originLon,
    String? dateStr,
    String? timeStr,
    bool searchForArrival = false,
    bool passlist = false,
    bool useBus = true,
    bool useTrain = true,
    bool useMetro = true,
  }) async {
    calls++;
    return ApiResult(
      searchForArrival ? [last] : [_trip('22:03', '22:23'), _trip('22:13', '22:33'), _trip('22:23', '22:43')],
    );
  }
}

class _NoCalendar extends DeviceCalendar {
  @override
  bool get isSupported => false;
}

Widget _app(AppConfig config, Widget child) => ChangeNotifierProvider.value(
  value: config,
  child: MaterialApp(home: Scaffold(body: child)),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('evening: usual route with two departures, and the last trip home', (tester) async {
    final config = AppConfig()..setLanguage('zh_CN');
    final habits = HabitsStore()..recordRouteSearch(_a, _home);
    final favorites = FavoritesStore()..setHome(_home);
    final client = _Client();
    Station? opened;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: habits),
          ChangeNotifierProvider.value(value: favorites),
          ChangeNotifierProvider(create: (_) => NavigationController()),
          Provider<RejseplanenApiClient>.value(value: client),
        ],
        child: _app(
          config,
          SmartHomeSection(
            lat: 55.680,
            lon: 12.571,
            now: () => DateTime(2026, 12, 30, 22),
            calendar: _NoCalendar(),
            onOpen: (o, d, {arriveBy}) => opened = d,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text('Nørreport St. → Valby St.'), findsOneWidget);
    expect(find.textContaining('走过去来不及'), findsOneWidget, reason: '22:03 cannot be reached on foot');
    expect(find.textContaining('22:23'), findsNothing, reason: 'only two departures');
    expect(find.text('末班回家 00:37'), findsOneWidget);
    expect(client.calls, 3, reason: 'the route, trips home now, and the last ones');
    await tester.tap(find.text('末班回家 00:37'));
    expect(opened!.id, '3');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the last trip shows when to set out, the ride and the changes', (tester) async {
    final config = AppConfig()..setLanguage('zh_CN');
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => HabitsStore()),
          ChangeNotifierProvider(create: (_) => FavoritesStore()..setHome(_home)),
          ChangeNotifierProvider(create: (_) => NavigationController()),
          Provider<RejseplanenApiClient>.value(value: _Client()..last = _withWalkAndChange()),
        ],
        child: _app(
          config,
          SmartHomeSection(
            lat: 55.680,
            lon: 12.571,
            now: () => DateTime(2026, 12, 30, 22),
            calendar: _NoCalendar(),
            onOpen: (_, _, {arriveBy}) {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text('末班回家 00:34'), findsOneWidget);
    expect(find.text('步行到 Nørreport St.，坐 00:36 的 B · 换乘 1 次'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing known takes no space', (tester) async {
    final config = AppConfig();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => HabitsStore()),
          ChangeNotifierProvider(create: (_) => FavoritesStore()),
          ChangeNotifierProvider(create: (_) => NavigationController()),
          Provider<RejseplanenApiClient>.value(value: _Client()),
        ],
        child: _app(
          config,
          Column(
            children: [
              SmartHomeSection(calendar: _NoCalendar(), onOpen: (_, _, {arriveBy}) {}),
              TripInsights(trip: _trip('08:00', '08:20'), history: DelayHistory()),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getSize(find.byType(SmartHomeSection)).height, 0);
    expect(tester.getSize(find.byType(TripInsights)).height, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('other notes stay folded, fewer cars are mentioned', (tester) async {
    final config = AppConfig()..setLanguage('zh_CN');
    final trip = _trip('08:00', '08:20', fewerCars: true);
    await tester.pumpWidget(
      _app(
        config,
        Column(
          children: [
            LegNotices(leg: trip.legs.single),
            TripInsights(trip: trip, history: DelayHistory()),
          ],
        ),
      ),
    );
    expect(find.text('Forsinkelser'), findsOneWidget);
    expect(find.text('Cykelreservering kræves'), findsNothing);
    expect(find.text('C 今天车厢较少，可能会挤'), findsOneWidget);
    await tester.tap(find.text('其他说明 1 条'));
    await tester.pump();
    expect(find.text('Cykelreservering kræves'), findsOneWidget);
  });
}
