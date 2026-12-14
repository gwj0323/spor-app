import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/notification_service.dart';
import 'package:mobile/services/trip_reminders.dart';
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

  final List<PlannedReminder> scheduled = [];
  final List<String> shown = [];

  @override
  Future<void> scheduleReminders(List<PlannedReminder> reminders, {String lang = 'en_US'}) async {
    scheduled
      ..clear()
      ..addAll(reminders);
    calls.add('schedule:${reminders.length}');
  }

  @override
  Future<void> showInstantNotification({
    int id = 999,
    required String title,
    required String body,
    String? payload,
  }) async => shown.add(title);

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
    const live = ReminderPrefs(live: true);

    test('persists reminders and the live card across restarts', () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 12, 14, 9, 50);
      final fake = FakeNotifications();
      final store = TripAlertsStore(notifications: fake, now: () => now);
      await store.load();
      final trip = _trip('t1');
      expect(await store.setReminders(trip: trip, origin: _a, destination: _c, prefs: live, lang: 'en_US'), isTrue);
      expect(store.isTripReminderActive('t1'), isTrue);
      expect(store.isOngoingTripActive('t1'), isTrue);

      final fake2 = FakeNotifications();
      final restored = TripAlertsStore(notifications: fake2, now: () => now);
      await restored.load(lang: 'en_US');
      expect(restored.isTripReminderActive('t1'), isTrue);
      expect(restored.reminderPrefs('t1')?.live, isTrue);
      expect(restored.activeOngoingTrip?.idx, 't1');
      expect(fake2.calls, contains('start:t1'));
    });

    test('drops trips that are over when loading', () async {
      SharedPreferences.setMockInitialValues({});
      final fake = FakeNotifications();
      var now = DateTime(2026, 12, 14, 9, 50);
      final store = TripAlertsStore(notifications: fake, now: () => now);
      await store.load();
      await store.setReminders(trip: _trip('t1'), origin: _a, destination: _c, prefs: live, lang: 'en_US');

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
      final now = DateTime(2026, 12, 14, 9, 30);
      final fake = FakeNotifications();
      final store = TripAlertsStore(notifications: fake, now: () => now);
      await store.load();
      final trip = _trip('t1');
      expect(store.reminderPrefs('t1'), isNull);
      await store.setReminders(
        trip: trip,
        origin: _a,
        destination: _c,
        prefs: const ReminderPrefs(leaveMinutes: 0),
        lang: 'en_US',
      );
      expect(store.reminderPrefs('t1')?.leaveMinutes, 0);
      // One reminder at the change and one before the last stop.
      expect(fake.scheduled.map((r) => r.kind), [ReminderKind.change, ReminderKind.arrive]);

      // Saving again first clears what the earlier save scheduled.
      await store.setReminders(trip: trip, origin: _a, destination: _c, prefs: const ReminderPrefs(), lang: 'en_US');
      expect(fake.calls, ['schedule:2', 'cancel:t1', 'schedule:3']);
      expect(fake.scheduled.first.kind, ReminderKind.leave);
      expect(fake.scheduled.first.at, DateTime(2026, 12, 14, 9, 50));

      final restored = TripAlertsStore(notifications: FakeNotifications(), now: () => now);
      await restored.load();
      expect(restored.reminderPrefs('t1'), const ReminderPrefs());
      expect(restored.trackedTrips.single.trip.idx, 't1');
    });

    test('saving with nothing chosen cancels, and stops the live card', () async {
      SharedPreferences.setMockInitialValues({});
      final fake = FakeNotifications();
      final store = TripAlertsStore(notifications: fake, now: () => DateTime(2026, 12, 14, 9, 50));
      await store.load();
      final trip = _trip('t1');
      await store.setReminders(trip: trip, origin: _a, destination: _c, prefs: live, lang: 'en_US');
      await store.setReminders(
        trip: trip,
        origin: _a,
        destination: _c,
        prefs: const ReminderPrefs(leaveMinutes: 0, alight: false),
        lang: 'en_US',
      );
      expect(store.isTripReminderActive('t1'), isFalse);
      expect(store.hasActiveOngoingTrip, isFalse);
      expect(fake.calls, containsAllInOrder(['start:t1', 'cancel:t1', 'stop']));
    });

    test('stopping the live card turns it off in the reminders', () async {
      SharedPreferences.setMockInitialValues({});
      final store = TripAlertsStore(notifications: FakeNotifications(), now: () => DateTime(2026, 12, 14, 9, 50));
      await store.load();
      await store.setReminders(trip: _trip('t1'), origin: _a, destination: _c, prefs: live, lang: 'en_US');
      await store.stopOngoingTrip();
      expect(store.isTripReminderActive('t1'), isTrue);
      expect(store.reminderPrefs('t1')?.live, isFalse);
    });

    test('does not track a live card the service refused', () async {
      SharedPreferences.setMockInitialValues({});
      final fake = FakeNotifications()..startResult = false;
      final store = TripAlertsStore(notifications: fake, now: () => DateTime(2026, 12, 14, 9, 50));
      await store.load();
      expect(
        await store.setReminders(trip: _trip('t1'), origin: _a, destination: _c, prefs: live, lang: 'en_US'),
        isFalse,
      );
      expect(store.hasActiveOngoingTrip, isFalse);
    });

    test('moves reminders when a ride is late and says so once', () async {
      SharedPreferences.setMockInitialValues({});
      final fake = FakeNotifications();
      final now = DateTime(2026, 12, 14, 9, 30);
      final store = TripAlertsStore(notifications: fake, now: () => now);
      await store.load();
      final trip = _trip('t1');
      await store.setReminders(trip: trip, origin: _a, destination: _c, prefs: const ReminderPrefs(), lang: 'en_US');

      // Same rides, first one now leaving 6 minutes late.
      final late = _trip('other');
      final l0 = late.legs[0];
      late.legs[0] = TripLeg(
        type: l0.type,
        name: l0.name,
        direction: l0.direction,
        origin: TripStop(name: 'A', time: '10:00', date: '2026-12-14', track: '1', rtTime: '10:06'),
        destination: TripStop(name: 'B', time: '10:20', date: '2026-12-14', track: '1', rtTime: '10:26'),
        notes: '',
      );
      expect(await store.refresh((_) async => [_trip('x', dep: '10:10'), late], 'en_US'), 1);
      expect(store.trackedTrips.single.trip.idx, 't1');
      expect(store.trackedTrips.single.trip.legs.first.origin.rtTime, '10:06');
      expect(fake.scheduled.first.at, DateTime(2026, 12, 14, 9, 56));
      expect(fake.shown, hasLength(1));

      // Nothing new: no second message.
      expect(await store.refresh((_) async => [late], 'en_US'), 0);
      expect(fake.shown, hasLength(1));
    });
  });

  group('TripReminders.plan', () {
    test('mentions the walk to the first stop and the change', () {
      final trip = _trip('t1');
      final walkFirst = TripProposal(
        idx: 'w',
        durationMin: 50,
        depTime: '09:55',
        arrTime: '10:45',
        changes: 1,
        legs: [
          TripLeg(
            type: 'WALK',
            name: 'Walk',
            direction: '',
            origin: _stop('Home', '2026-12-14', '09:55'),
            destination: _stop('A', '2026-12-14', '10:00'),
            notes: '',
          ),
          ...trip.legs,
        ],
      );
      final plan = TripReminders.plan(
        trip: walkFirst,
        origin: _a,
        destination: _c,
        prefs: const ReminderPrefs(),
        now: DateTime(2026, 12, 14, 9, 0),
        lang: 'en_US',
      );
      expect(plan.map((r) => r.kind), [ReminderKind.leave, ReminderKind.change, ReminderKind.arrive]);
      expect(plan[0].at, DateTime(2026, 12, 14, 9, 45));
      expect(plan[0].body, contains('5 min'));
      expect(plan[1].at, DateTime(2026, 12, 14, 10, 18));
    });

    test('leaves out what has already happened', () {
      final plan = TripReminders.plan(
        trip: _trip('t1'),
        origin: _a,
        destination: _c,
        prefs: const ReminderPrefs(),
        now: DateTime(2026, 12, 14, 10, 30),
        lang: 'en_US',
      );
      expect(plan.map((r) => r.kind), [ReminderKind.arrive]);
    });

    test('reads what older versions saved', () {
      final p = ReminderPrefs.fromJson({'dep': false, 'depMin': 15, 'transfer': true, 'arr': false});
      expect(p, const ReminderPrefs(leaveMinutes: 0, alight: true));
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
