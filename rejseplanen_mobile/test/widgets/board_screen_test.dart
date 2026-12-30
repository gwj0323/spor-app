import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/models/departure.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/screens/board_screen.dart';
import 'package:mobile/services/api_client.dart';
import 'package:mobile/state/favorites_store.dart';
import 'package:mobile/state/habits_store.dart';
import 'package:mobile/state/navigation_controller.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends Fake implements RejseplanenApiClient {
  int calls = 0;
  final DateTime Function() now;
  _Client(this.now);

  @override
  Future<ApiResult<List<Departure>>> getDepartureBoard(
    String stationId, {
    String? dateStr,
    String? timeStr,
    bool useBus = true,
    bool useTrain = true,
    bool useMetro = true,
  }) async {
    calls++;
    String two(int n) => n.toString().padLeft(2, '0');
    Departure at(String to, int minutes, {int late = 0}) {
      final planned = now().add(Duration(minutes: minutes));
      final actual = planned.add(Duration(minutes: late));
      String date(DateTime t) => '${t.year}-${two(t.month)}-${two(t.day)}';
      String clock(DateTime t) => '${two(t.hour)}:${two(t.minute)}';
      return Departure(
        name: 'A',
        type: 'S-Tog',
        stop: 'X',
        direction: to,
        time: clock(planned),
        date: date(planned),
        rtTime: clock(actual),
        rtDate: date(actual),
        track: '1',
        delay: late,
        status: 'normal',
        messages: '',
        hasRealtime: true,
      );
    }

    return ApiResult([at('Gone', -7), at('Late', -3, late: 6), at('Leaving', 0), at('Ahead', 5)]);
  }
}

void main() {
  late DateTime now;
  late _Client client;
  late NavigationController nav;

  Future<void> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 12, 30, 15, 10, 23);
    client = _Client(() => now);
    nav = NavigationController()..select(AppTab.board);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AppConfig()),
          ChangeNotifierProvider(create: (_) => FavoritesStore()),
          ChangeNotifierProvider(create: (_) => HabitsStore()),
          ChangeNotifierProvider.value(value: nav),
          Provider<RejseplanenApiClient>.value(value: client),
        ],
        child: MaterialApp(
          home: BoardScreen(
            initialStation: Station(id: '1', name: 'X'),
            now: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('what has left is not listed, unless it is late', (tester) async {
    await open(tester);
    expect(find.text('Gone'), findsNothing);
    expect(find.text('Late'), findsOneWidget);
    expect(find.text('Leaving'), findsOneWidget);
    expect(find.text('Ahead'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  // As on the emulator: away at 15:10:23, back at 15:11, too soon to reload.
  testWidgets('coming back drops what left meanwhile, without a reload', (tester) async {
    await open(tester);
    nav.select(AppTab.trip);
    await tester.pump();
    now = DateTime(2026, 12, 30, 15, 11, 2);
    nav.select(AppTab.board);
    await tester.pump();
    expect(find.text('Leaving'), findsNothing);
    expect(find.text('Ahead'), findsOneWidget);
    expect(client.calls, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a board that stays open drops them as the minute changes', (tester) async {
    await open(tester);
    nav.select(AppTab.trip);
    nav.select(AppTab.board);
    await tester.pump();
    expect(find.text('Leaving'), findsOneWidget);
    now = DateTime(2026, 12, 30, 15, 11);
    await tester.pump(const Duration(seconds: 38));
    expect(find.text('Leaving'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
