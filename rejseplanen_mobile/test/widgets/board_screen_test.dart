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
  @override
  Future<ApiResult<List<Departure>>> getDepartureBoard(
    String stationId, {
    String? dateStr,
    String? timeStr,
    bool useBus = true,
    bool useTrain = true,
    bool useMetro = true,
  }) async {
    String two(int n) => n.toString().padLeft(2, '0');
    Departure at(String to, int minutes, {int late = 0}) {
      final planned = DateTime.now().add(Duration(minutes: minutes));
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

    return ApiResult([at('Gone', -7), at('Late', -3, late: 6), at('Ahead', 5)]);
  }
}

void main() {
  testWidgets('what has left is not listed, unless it is late', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AppConfig()),
          ChangeNotifierProvider(create: (_) => FavoritesStore()),
          ChangeNotifierProvider(create: (_) => HabitsStore()),
          ChangeNotifierProvider(create: (_) => NavigationController()),
          Provider<RejseplanenApiClient>(create: (_) => _Client()),
        ],
        child: MaterialApp(
          home: BoardScreen(
            initialStation: Station(id: '1', name: 'X'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gone'), findsNothing);
    expect(find.text('Late'), findsOneWidget);
    expect(find.text('Ahead'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
