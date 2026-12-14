import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/notification_service.dart';
import 'package:mobile/state/favorites_store.dart';
import 'package:mobile/state/trip_alerts_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeNotifications implements NotificationService {
  final List<String> calls = [];
  bool startResult = true;

  @override
  Future<bool> startOngoingTrip({
    required TripProposal trip,
    required Station origin,
    required Station destination,
    required String lang,
  }) async {
    calls.add('start:${trip.idx}');
    return startResult;
  }

  @override
  Future<void> stopOngoingTrip() async => calls.add('stop');

  @override
  Future<List<Map<String, dynamic>>> scheduleTripReminders({
    required TripProposal trip,
    required Station origin,
    required Station destination,
    bool enableDeparture = true,
    int depAdvanceMinutes = 10,
    bool enableTransfer = true,
    bool enableArrival = true,
    int arrAdvanceMinutes = 5,
    String lang = 'en_US',
  }) async {
    calls.add('schedule:${trip.idx}');
    return const [];
  }

  @override
  Future<void> cancelTripReminders(TripProposal trip, {Station? origin, Station? destination}) async =>
      calls.add('cancel:${trip.idx}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

TripStop _stop(String name, String date, String time) =>
    TripStop(name: name, time: time, date: date, track: '1', rtTime: '');

TripLeg _ride(String from, String to, String date, String dep, String arr) => TripLeg(
  type: 'S',
  name: 'Bx',
  direction: to,
  origin: _stop(from, date, dep),
  destination: _stop(to, date, arr),
  notes: '',
);

TripProposal _trip(
  String idx, {
  String date = '2026-12-14',
  String dep = '10:00',
  String mid = '10:20',
  String arr = '10:45',
}) => TripProposal(
  idx: idx,
  durationMin: 45,
  depTime: dep,
  arrTime: arr,
  changes: 1,
  legs: [
    _ride('A', 'B', date, dep, mid),
    TripLeg(
      type: 'WALK',
      name: '',
      direction: '',
      origin: _stop('B', date, mid),
      destination: _stop('B', date, '10:25'),
      notes: '',
    ),
    _ride('B', 'C', date, '10:25', arr),
  ],
);

final _a = Station(id: '1', name: 'A');
final _c = Station(id: '3', name: 'C');

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('AppConfig', () {
    test('moves a plain-text API key into secure storage', () async {
      SharedPreferences.setMockInitialValues({
        AppConfig.keySettings: jsonEncode({'api_key': 'secret-1', 'language': 'da_DK'}),
      });
      const storage = FlutterSecureStorage();
      final config = AppConfig(secureStorage: storage);
      await config.loadSettings();

      expect(config.apiKey, 'secret-1');
      expect(config.language, 'da_DK');
      expect(await storage.read(key: AppConfig.keyApiKey), 'secret-1');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConfig.keySettings), isNot(contains('secret-1')));
      expect(prefs.getString(AppConfig.keyApiKey), isNull);
    });

    test('new users need onboarding, existing users do not', () async {
      SharedPreferences.setMockInitialValues({});
      final fresh = AppConfig(secureStorage: const FlutterSecureStorage());
      await fresh.loadSettings();
      expect(fresh.needsOnboarding, isTrue);
      await fresh.completeOnboarding(useDemo: true);
      expect(fresh.needsOnboarding, isFalse);

      SharedPreferences.setMockInitialValues({
        AppConfig.keySettings: jsonEncode({'language': 'en_US'}),
      });
      final existing = AppConfig(secureStorage: const FlutterSecureStorage());
      await existing.loadSettings();
      expect(existing.needsOnboarding, isFalse);
    });

    test('saving settings never writes the key in plain text', () async {
      SharedPreferences.setMockInitialValues({});
      final config = AppConfig(secureStorage: const FlutterSecureStorage());
      await config.loadSettings();
      await config.setApiKey('secret-2');
      config.setLanguage('zh_CN');
      await config.saveSettings();
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys()) {
        expect('${prefs.get(k)}', isNot(contains('secret-2')), reason: k);
      }
    });
  });

  group('FavoritesStore', () {
    test('migrates favorites from the legacy settings blob', () async {
      SharedPreferences.setMockInitialValues({
        AppConfig.keySettings: jsonEncode({
          'favorite_stations': [
            {'id': '8600626', 'name': 'København H'},
          ],
          'favorite_trips': [
            {
              'origin': {'id': '1', 'name': 'A'},
              'dest': {'id': '3', 'name': 'C'},
            },
          ],
        }),
      });
      final store = FavoritesStore();
      await store.load();
      expect(store.isFavoriteStation('8600626'), isTrue);
      expect(store.favoriteTrips, hasLength(1));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(FavoritesStore.storageKey), isNotNull);
    });

    test('recent stations are unique, newest first', () async {
      SharedPreferences.setMockInitialValues({});
      final store = FavoritesStore();
      await store.load();
      store.addRecentStation(_a);
      store.addRecentStation(_c);
      store.addRecentStation(_a);
      expect(store.recentStations.map((s) => s.name), ['A', 'C']);
      store.removeRecentStation('A');
      expect(store.recentStations.map((s) => s.name), ['C']);
    });

    test('home and work are saved and restored', () async {
      SharedPreferences.setMockInitialValues({});
      final store = FavoritesStore();
      await store.load();
      expect(store.home, isNull);
      store.setHome(_a);
      store.setWork(_c);
      await Future<void>.delayed(Duration.zero);
      final reloaded = FavoritesStore();
      await reloaded.load();
      expect(reloaded.home?.name, 'A');
      expect(reloaded.work?.name, 'C');
      reloaded.setHome(null);
      expect(reloaded.toJson().containsKey('home'), isFalse);
    });
  });

  group('TripAlertsStore', () {
    test('persists reminders and the live card across restarts', () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 12, 14, 9, 50);
      final fake = FakeNotifications();
      final store = TripAlertsStore(notifications: fake, now: () => now);
      await store.load();
      final trip = _trip('t1');
      await store.enableReminders(trip: trip, origin: _a, destination: _c, lang: 'en_US');
      expect(await store.startOngoingTrip(trip, _a, _c, 'en_US'), isTrue);
      expect(store.isTripReminderActive('t1'), isTrue);
      expect(store.isOngoingTripActive('t1'), isTrue);

      final fake2 = FakeNotifications();
      final restored = TripAlertsStore(notifications: fake2, now: () => now);
      await restored.load(lang: 'en_US');
      expect(restored.isTripReminderActive('t1'), isTrue);
      expect(restored.activeOngoingTrip?.idx, 't1');
      expect(fake2.calls, contains('start:t1'));
    });

    test('drops trips that are over when loading', () async {
      SharedPreferences.setMockInitialValues({});
      final fake = FakeNotifications();
      var now = DateTime(2026, 12, 14, 9, 50);
      final store = TripAlertsStore(notifications: fake, now: () => now);
      await store.load();
      final trip = _trip('t1');
      await store.enableReminders(trip: trip, origin: _a, destination: _c, lang: 'en_US');
      await store.startOngoingTrip(trip, _a, _c, 'en_US');

      now = DateTime(2026, 12, 14, 12, 0);
      final fake2 = FakeNotifications();
      final later = TripAlertsStore(notifications: fake2, now: () => now);
      await later.load(lang: 'en_US');
      expect(later.isTripReminderActive('t1'), isFalse);
      expect(later.hasActiveOngoingTrip, isFalse);
      expect(fake2.calls, ['stop']);
    });

    test('remembers the chosen reminders and replaces them on a new save', () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 12, 14, 9, 50);
      final fake = FakeNotifications();
      final store = TripAlertsStore(notifications: fake, now: () => now);
      await store.load();
      final trip = _trip('t1');
      expect(store.reminderPrefs('t1'), isNull);
      await store.enableReminders(
        trip: trip,
        origin: _a,
        destination: _c,
        lang: 'en_US',
        departure: false,
        arrivalAdvanceMinutes: 3,
      );
      expect(store.reminderPrefs('t1')?.departure, isFalse);
      expect(store.reminderPrefs('t1')?.arrivalMinutes, 3);

      // Saving again first clears what the earlier save scheduled.
      await store.enableReminders(trip: trip, origin: _a, destination: _c, lang: 'en_US');
      expect(fake.calls, ['schedule:t1', 'cancel:t1', 'schedule:t1']);
      expect(store.reminderPrefs('t1')?.departure, isTrue);

      final restored = TripAlertsStore(notifications: FakeNotifications(), now: () => now);
      await restored.load();
      expect(restored.reminderPrefs('t1')?.departure, isTrue);
      expect(restored.reminderPrefs('t1')?.departureMinutes, 10);
    });

    test('cancelling reminders also stops the live card', () async {
      SharedPreferences.setMockInitialValues({});
      final fake = FakeNotifications();
      final store = TripAlertsStore(notifications: fake, now: () => DateTime(2026, 12, 14, 9, 50));
      await store.load();
      final trip = _trip('t1');
      await store.enableReminders(trip: trip, origin: _a, destination: _c, lang: 'en_US');
      await store.startOngoingTrip(trip, _a, _c, 'en_US');
      await store.cancelReminders(trip, origin: _a, destination: _c);
      expect(store.isTripReminderActive('t1'), isFalse);
      expect(store.hasActiveOngoingTrip, isFalse);
      expect(fake.calls, containsAllInOrder(['schedule:t1', 'start:t1', 'cancel:t1', 'stop']));
    });

    test('does not track a live card the service refused', () async {
      SharedPreferences.setMockInitialValues({});
      final fake = FakeNotifications()..startResult = false;
      final store = TripAlertsStore(notifications: fake, now: () => DateTime(2026, 12, 14, 9, 50));
      await store.load();
      expect(await store.startOngoingTrip(_trip('t1'), _a, _c, 'en_US'), isFalse);
      expect(store.hasActiveOngoingTrip, isFalse);
    });
  });

  group('NotificationService.ongoingStages', () {
    test('one stage per ride, switching at each arrival', () {
      final trip = _trip('t1');
      final stages = NotificationService.ongoingStages(trip, DateTime(2026, 12, 14, 9, 50));
      expect(stages, hasLength(2));
      expect(stages[0].leg?.destination.name, 'B');
      expect(stages[0].end, DateTime(2026, 12, 14, 10, 20));
      expect(stages[1].start, DateTime(2026, 12, 14, 10, 20));
      expect(stages[1].end, DateTime(2026, 12, 14, 10, 45).add(NotificationService.ongoingGrace));
    });

    test('skips rides that are already over', () {
      final stages = NotificationService.ongoingStages(_trip('t1'), DateTime(2026, 12, 14, 10, 30));
      expect(stages, hasLength(1));
      expect(stages.single.leg?.destination.name, 'C');
      expect(stages.single.start, DateTime(2026, 12, 14, 10, 30));
    });

    test('nothing once the trip is over', () {
      expect(NotificationService.ongoingStages(_trip('t1'), DateTime(2026, 12, 14, 13)), isEmpty);
    });

    test('stopDateTime rolls times after midnight to the next day', () {
      final stop = TripStop(name: 'X', time: '00:15', date: '', track: '', rtTime: '');
      expect(NotificationService.stopDateTime(stop, DateTime(2026, 12, 14, 23, 50)), DateTime(2026, 12, 15, 0, 15));
    });
  });
}
