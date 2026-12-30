import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/notification_service.dart';
import 'package:mobile/services/trip_reminders.dart';
import 'package:mobile/state/trip_alerts_store.dart';
import 'package:mobile/widgets/trip_follow.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Notifications implements NotificationService {
  final Map<ReminderKind, DateTime> scheduled = {};

  @override
  Future<void> scheduleReminder(PlannedReminder r, {required String tripKey, required String lang}) async =>
      scheduled[r.kind] = r.at;
  @override
  Future<Set<int>> activeIds() async => const {};
  @override
  Future<bool> canBeExact() async => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  final now = DateTime(2026, 12, 30, 14);
  TripStop stop(String name, String time) =>
      TripStop(name: name, time: time, date: '2026-12-30', track: '1', rtTime: time);
  final trip = TripProposal(
    idx: 'x',
    durationMin: 12,
    depTime: '14:10',
    arrTime: '14:22',
    changes: 0,
    legs: [
      TripLeg(
        type: 'MET',
        name: 'M2',
        direction: 'Lufthavnen',
        notes: '',
        origin: stop('Kongens Nytorv', '14:10'),
        destination: stop('Lufthavnen', '14:22'),
      ),
    ],
  );
  final origin = Station(id: '1', name: 'Kongens Nytorv', lat: 55.6794, lon: 12.5855);
  final dest = Station(id: '2', name: 'Lufthavnen', lat: 55.63, lon: 12.65);

  // As on the emulator: 14 m from the stop, the metro leaves in ten minutes.
  test('the walk found later still gives a reminder to leave', () async {
    SharedPreferences.setMockInitialValues({});
    final notifications = _Notifications();
    final alerts = TripAlertsStore(notifications: notifications, now: () => now);
    final tracked = await alerts.follow(
      trip: trip,
      origin: origin,
      destination: dest,
      prefs: const ReminderPrefs(),
      lang: 'en_US',
    );
    expect(notifications.scheduled[ReminderKind.leave], isNull, reason: 'ten minutes before is now');

    final better = await TripFollow.refine(alerts, tracked, 'en_US', () async => (lat: 55.6795, lon: 12.5856));
    expect(better!.prefs, const ReminderPrefs(lead: 4, walk: 1));
    expect(notifications.scheduled[ReminderKind.leave], DateTime(2026, 12, 30, 14, 6));
  });

  test('a time the user set, or a removed reminder, is left alone', () async {
    SharedPreferences.setMockInitialValues({});
    final alerts = TripAlertsStore(notifications: _Notifications(), now: () => now);
    Future<TrackedTrip> follow() =>
        alerts.follow(trip: trip, origin: origin, destination: dest, prefs: const ReminderPrefs(), lang: 'en_US');
    final tracked = await follow();
    final moved = await TripFollow.refine(alerts, tracked, 'en_US', () async {
      await alerts.setPrefs(tracked.key, const ReminderPrefs(lead: 6, auto: false), 'en_US');
      return (lat: 55.6795, lon: 12.5856);
    });
    expect(moved, isNull);
    expect(alerts.byKey(tracked.key)!.prefs.lead, 6);

    await follow();
    final removed = await TripFollow.refine(alerts, tracked, 'en_US', () async {
      await alerts.unfollow(tracked.key);
      return (lat: 55.6795, lon: 12.5856);
    });
    expect(removed, isNull);
    expect(alerts.trackedTrips, isEmpty);
  });
}
