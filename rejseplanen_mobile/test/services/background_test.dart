import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/departure.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/background_refresh.dart';
import 'package:mobile/services/home_widget_service.dart';
import 'package:mobile/services/route_alerts.dart';
import 'package:mobile/state/favorites_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Departure _d(String name, String time, {int delay = 0, String status = 'normal'}) => Departure(
  name: name,
  type: 'IC',
  stop: 'København H',
  direction: 'Aarhus H',
  time: time,
  date: '2026-12-15',
  rtTime: time,
  rtDate: '2026-12-15',
  track: '5',
  delay: delay,
  status: status,
  messages: '',
);

void main() {
  test('widget rows show time, line, direction and problems', () {
    final rows = HomeWidgetService.rowsFor([
      _d('IC 845', '16:32'),
      _d('Re 1', '16:40', delay: 3),
      _d('IC 9', '16:50', status: 'cancelled'),
      _d('A', '17:00'),
      _d('B', '17:10'),
    ], 'en_US');
    expect(rows, hasLength(HomeWidgetService.maxRows));
    expect(rows.first, '16:32  IC 845  Aarhus H');
    expect(rows[1], endsWith('· +3'));
    expect(rows[2], contains('Cancelled'));
  });

  test('alert text names the route, line and next departure', () {
    final trip = TripProposal(idx: '1', durationMin: 10, depTime: '08:05', arrTime: '08:15', changes: 0, legs: []);
    final issue = RouteIssue(
      kind: RouteIssueKind.cancelled,
      trip: trip,
      line: 'C',
      plannedTime: '08:05',
      date: '2026-12-15',
      nextOkTime: '08:15',
    );
    final (title, body) = BackgroundRefresh.alertText(issue, 'Home → Work', 'zh_CN');
    expect(title, contains('Home → Work'));
    expect(body, allOf(contains('08:05'), contains('C'), contains('08:15')));
  });

  test('alert routes: home and work both ways first, at most four', () async {
    SharedPreferences.setMockInitialValues({});
    final store = FavoritesStore();
    await store.load();
    store.setHome(Station(id: 'h', name: 'Home'));
    store.setWork(Station(id: 'w', name: 'Work'));
    final routes = BackgroundRefresh.alertRoutes(store);
    expect(routes.first.$1.id, 'h');
    expect(routes[1].$1.id, 'w');
    expect(routes.length, lessThanOrEqualTo(4));
  });
}
