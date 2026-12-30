import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/models/departure.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/screens/main_navigation.dart';
import 'package:mobile/services/api/hafas_parser.dart';
import 'package:mobile/services/api_client.dart';
import 'package:mobile/services/mock_data.dart';
import 'package:mobile/state/favorites_store.dart';
import 'package:mobile/state/habits_store.dart';
import 'package:mobile/state/navigation_controller.dart';
import 'package:mobile/state/trip_alerts_store.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/widgets/app_map.dart';
import 'package:mobile/widgets/route_title.dart';
import 'package:mobile/widgets/stop_departures.dart';
import 'package:mobile/widgets/trip_bar.dart';
import 'package:mobile/widgets/trip_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/fixtures.dart';

final _kbh = Station(id: '8600626', name: 'København H', lat: 55.673063, lon: 12.565562);
final _cph = Station(id: '8600858', name: 'CPH Lufthavn', lat: 55.6294, lon: 12.6492);

TripStop _stop(String name, String time, {double? lat, double? lon}) =>
    TripStop(name: name, time: time, date: '2026-12-30', track: '1', rtTime: time, lat: lat, lon: lon);

TripLeg _leg(String type, String name, TripStop from, TripStop to) =>
    TripLeg(type: type, name: name, direction: '', origin: from, destination: to, notes: '');

TripProposal _trip(List<TripLeg> legs) =>
    TripProposal(idx: 'x', durationMin: 30, depTime: '', arrTime: '', changes: 1, legs: legs);

class _BlankTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) => MemoryImage(TileProvider.transparentImage);
}

void main() {
  test('trip bar joins walking and waiting between two rides', () {
    final parts = TripPart.of(
      _trip([
        _leg('WALK', '', _stop('Home', '12:00'), _stop('A', '12:05')),
        _leg('S-TOG', 'B', _stop('A', '12:06'), _stop('B', '12:12')),
        _leg('WALK', '', _stop('B', '12:12'), _stop('C', '12:15')),
        _leg('RE', 'Re 1054', _stop('C', '12:20'), _stop('D', '12:34')),
      ]),
    );
    expect(parts.map((p) => p.minutes), [5, 6, 8, 14]);
    expect(parts.map((p) => p.walk), [true, false, false, false]);
    expect(parts.map((p) => p.ride?.name), [null, 'B', null, 'Re 1054']);
  });

  test('stop positions from the API reach the map', () {
    final trips = HafasParser.parseTrips(fixtureJson('trip_passlist.json'), originId: 'a', destId: 'b');
    final leg = trips.first.legs.firstWhere((l) => !l.isWalk);
    expect(leg.origin.lat, closeTo(55.6, 1.5));
    expect(leg.stops!.every((s) => s.lat != null && s.lon != null), isTrue);
    expect(TripStop.fromJson(leg.origin.toJson()).lon, leg.origin.lon);

    final drawn = TripOnMap(trips.first, origin: _kbh, destination: _cph);
    expect(drawn.lines, isNotEmpty);
    expect(drawn.points.length, greaterThan(2));
  });

  test('a trip without positions falls back to the searched stations', () {
    final trip = _trip([_leg('S-TOG', 'B', _stop('A', '12:06'), _stop('B', '12:12'))]);
    final drawn = TripOnMap(trip, origin: _kbh, destination: _cph);
    expect(drawn.lines, isEmpty);
    expect(drawn.stops.map((s) => s.$2), ['København H', 'CPH Lufthavn']);
  });

  test('departures are grouped by line and direction', () {
    Departure dep(String line, String to, String time, {String status = 'normal'}) => Departure(
      name: line,
      type: 'S-TOG',
      stop: 'X',
      direction: to,
      time: time,
      date: '2026-12-30',
      rtTime: time,
      rtDate: '2026-12-30',
      track: '1',
      delay: 0,
      status: status,
      messages: '',
    );
    final groups = LineDepartures.group([
      dep('B', 'Farum', '12:15'),
      dep('C', 'Klampenborg', '12:08'),
      dep('B', 'Farum', '12:05'),
      dep('B', 'Høje Taastrup', '12:09'),
      dep('A', 'Hundige', '12:03', status: 'cancelled'),
      dep('A', 'Hundige', '13:30'),
    ], DateTime(2026, 12, 30, 12));
    expect(groups.map((g) => (g.first.direction, g.minutes.join(','))), [
      ('Farum', '5,15'),
      ('Klampenborg', '8'),
      ('Høje Taastrup', '9'),
    ]);
  });

  testWidgets('home map, results on the map, and back', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final config = AppConfig(secureStorage: const FlutterSecureStorage());
    await config.loadSettings();
    await config.completeOnboarding(useDemo: true);
    config.setLanguage('en_US');
    AppMap.tileProviderOverride = _BlankTiles.new;
    addTearDown(() => AppMap.tileProviderOverride = null);
    final nav = NavigationController();
    // A small, narrow phone.
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: config),
          ChangeNotifierProvider(create: (_) => FavoritesStore()),
          ChangeNotifierProvider(create: (_) => HabitsStore()),
          ChangeNotifierProvider(create: (_) => TripAlertsStore()),
          ChangeNotifierProvider.value(value: nav),
          Provider(create: (_) => RejseplanenApiClient(config)),
        ],
        child: MaterialApp(
          theme: AppTheme.build(const Color(0xFFC72027), Brightness.light),
          home: const MainNavigation(),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await settle();
    expect(find.text('Where to?'), findsOneWidget);
    expect(find.byType(StopDepartures), findsOneWidget);
    expect(find.text('All departures'), findsOneWidget);

    // However far the panel was pulled, results show half map, half list.
    final sheet = tester.widget<DraggableScrollableSheet>(find.byType(DraggableScrollableSheet)).controller!;
    final rest = sheet.size;
    sheet.jumpTo(0.95);
    await tester.pump();
    nav.openTrip(_kbh, _cph);
    await settle();
    expect(sheet.size, closeTo(rest, .01));
    sheet.jumpTo(0.2);
    await tester.pump();
    expect(find.byType(TripCard), findsNWidgets(MockData.getTrips('a', 'b').length));
    // The test font is too wide for the whole title on this phone.
    final title = tester.widget<RouteTitle>(find.byType(RouteTitle).first);
    expect((title.origin, title.destination), ('København H', 'CPH Lufthavn'));
    // Only the selected trip is drawn: the first one changes at Nørreport.
    expect(find.widgetWithText(MapLabel, 'Nørreport St.'), findsOneWidget);

    // The system back button returns to the home map instead of leaving.
    await tester.binding.handlePopRoute();
    await settle();
    expect(sheet.size, closeTo(rest, .01));
    expect(find.byType(TripCard), findsNothing);
    expect(find.text('Where to?'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
