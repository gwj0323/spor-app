import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/notification_service.dart';
import 'package:mobile/services/trip_reminders.dart';
import 'package:mobile/services/trip_updates.dart';
import 'package:mobile/state/trip_alerts_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Behaves like the phone: keeps what is scheduled and what is in the shade.
class FakeNotifications implements NotificationService {
  final Map<int, PlannedReminder> scheduled = {};
  final Map<int, CardStage> cards = {};
  final Set<int> active = {};

  /// Titles that made a sound, silent updates, and trip updates.
  final List<String> rang = [];
  final List<String> silent = [];
  final List<(String, String, String?)> updates = [];
  final List<int> cancelled = [];

  /// Lets time pass: what is due appears.
  void fire(DateTime now) {
    for (final r in scheduled.values.where((r) => !r.at.isAfter(now)).toList()) {
      scheduled.remove(r.id);
      active.add(r.id);
      rang.add(r.title);
    }
    for (final c in cards.values) {
      if (!c.start.isAfter(now) && c.end.isAfter(now)) active.add(c.id);
    }
  }

  @override
  Future<void> scheduleReminder(PlannedReminder r, {required String tripKey, required String lang}) async =>
      scheduled[r.id] = r;

  @override
  Future<void> showReminder(
    PlannedReminder r, {
    required String tripKey,
    required String lang,
    bool silent = false,
  }) async {
    active.add(r.id);
    (silent ? this.silent : rang).add(r.title);
  }

  @override
  Future<void> showCard(CardStage s, {required String tripKey, required String lang}) async => cards[s.id] = s;

  @override
  Future<void> showTripUpdate({
    required int id,
    required String title,
    required String body,
    required String tripKey,
    required String lang,
    String? action,
  }) async => updates.add((title, body, action));

  @override
  Future<Set<int>> activeIds() async => {...active};

  @override
  Future<bool> canBeExact() async => true;

  @override
  Future<void> cancelIds(Iterable<int> ids) async {
    for (final id in ids) {
      cancelled.add(id);
      scheduled.remove(id);
      cards.remove(id);
      active.remove(id);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeUpdates implements TripUpdates {
  TripProposal? fresh;
  TripProposal? other;
  int? askedForRide;

  @override
  Future<TripProposal?> latest(TripProposal trip, Station origin, Station destination, DateTime now) async => fresh;

  @override
  Future<TripProposal?> alternative(TripProposal trip, int ride, Station o, Station d, DateTime now) async {
    askedForRide = ride;
    return other;
  }
}

const _date = '2026-12-14';
DateTime _t(int h, int m) => DateTime(2026, 12, 14, h, m);

TripStop _stop(String name, String time, {String rt = '', String track = '1'}) =>
    TripStop(name: name, time: time, date: _date, track: track, rtTime: rt);

TripLeg _ride(String line, TripStop from, TripStop to, {bool cancelled = false}) =>
    TripLeg(type: 'S', name: line, direction: to.name, origin: from, destination: to, notes: '', cancelled: cancelled);

TripLeg _walk(TripStop from, TripStop to) =>
    TripLeg(type: 'WALK', name: 'Walk', direction: '', origin: from, destination: to, notes: '');

TripProposal _of(List<TripLeg> legs, {String idx = 'x'}) => TripProposal(
  idx: idx,
  durationMin: 45,
  depTime: legs.first.origin.time,
  arrTime: legs.last.destination.time,
  changes: legs.where((l) => !l.isWalk).length - 1,
  legs: legs,
);

/// A 10:00–10:20 B (6 minutes to change) 10:26–11:00 C.
TripProposal _trip({
  String idx = 'x',
  String depRt = '',
  String midRt = '',
  String nextRt = '',
  String nextTrack = '5',
  bool firstCancelled = false,
  bool nextCancelled = false,
}) => _of([
  _ride(
    'A',
    _stop('A', '10:00', rt: depRt),
    _stop('B', '10:20', rt: midRt),
    cancelled: firstCancelled,
  ),
  _ride(
    'IC',
    _stop('B', '10:26', rt: nextRt, track: nextTrack),
    _stop('C', '11:00'),
    cancelled: nextCancelled,
  ),
], idx: idx);

/// The same first ride, then a later one from B.
TripProposal _later() => _of([
  _ride('A', _stop('A', '10:00'), _stop('B', '10:20')),
  _ride('IC2', _stop('B', '10:56', track: '3'), _stop('C', '11:30')),
]);

final _a = Station(id: '1', name: 'A');
final _c = Station(id: '3', name: 'C');

List<PlannedReminder> _plan(TripProposal t, {ReminderPrefs prefs = const ReminderPrefs(), TripProposal? alt}) =>
    TripReminders.plan(trip: t, destination: _c, prefs: prefs, now: _t(9, 0), lang: 'en_US', alternative: alt);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('time to leave', () {
    test('uses the walk in the trip, else the distance, else ten minutes', () {
      final withWalk = _of([_walk(_stop('Home', '09:52'), _stop('A', '10:00')), ..._trip().legs]);
      expect(TripReminders.autoPrefs(withWalk), const ReminderPrefs(lead: 11, walk: 8));
      // 400 m in a straight line is about 520 m on foot: 7 minutes.
      expect(TripReminders.autoPrefs(_trip(), metresToStop: 400), const ReminderPrefs(lead: 10, walk: 7));
      expect(TripReminders.autoPrefs(_trip(), metresToStop: 5000), const ReminderPrefs());
      expect(TripReminders.autoPrefs(_trip()), const ReminderPrefs());
    });
  });

  group('plan', () {
    test('leave, change and get off, with the platform first', () {
      final p = _plan(_trip(), prefs: const ReminderPrefs(lead: 10, walk: 7));
      expect(p.map((r) => (r.kind, r.at)), [
        (ReminderKind.leave, _t(9, 50)),
        (ReminderKind.change, _t(10, 17)),
        (ReminderKind.arrive, _t(10, 57)),
      ]);
      expect(p[0].body, contains('7 min walk to A'));
      expect(p[1].body, 'Go to track 5: IC at 10:26, 6 min to change');
    });

    test('announces a very short ride with the change before it', () {
      final p = _plan(
        _of([
          _ride('A', _stop('A', '10:00'), _stop('B', '10:20')),
          _ride('M1', _stop('B', '10:23'), _stop('D', '10:26')),
          _ride('IC', _stop('D', '10:35', track: '7'), _stop('C', '11:00')),
        ]),
      );
      expect(p.map((r) => r.event), [_t(10, 0), _t(10, 20), _t(11, 0)]);
      expect(p[1].body.split('\n'), hasLength(3));
      expect(p[1].body, contains('get off at D'));
      expect(p[1].body, contains('track 7'));
    });

    test('a first ride shorter than the notice reminds at departure', () {
      final p = _plan(_of([_ride('M', _stop('A', '10:00'), _stop('C', '10:02'))]));
      expect(p.last.at, _t(10, 0));
    });

    test('stops at a ride that cannot be caught and points to the alternative', () {
      final p = _plan(_trip(midRt: '10:30'), alt: _later());
      expect(p.map((r) => r.kind), [ReminderKind.leave, ReminderKind.change]);
      expect(p.last.body, contains('IC2'));
      expect(p.last.body, contains('10:56'));
      expect(_plan(_trip(midRt: '10:30')).last.body, contains("won't catch IC"));
      expect(_plan(_trip(firstCancelled: true)), isEmpty);
    });

    test('ids of a trip do not clash and fit in 32 bits', () {
      final ids = [...TripReminders.alertIds(_trip()), ...TripReminders.cardIds(_trip())];
      expect(ids.toSet(), hasLength(ids.length));
      expect(ids.every((i) => i > 9999 && i < 0x7FFFFFFF), isTrue);
    });
  });

  group('live card', () {
    List<CardStage> stages(TripProposal t, {ReminderPrefs prefs = const ReminderPrefs(), TripProposal? alt}) =>
        TripReminders.cardStages(trip: t, prefs: prefs, now: _t(9, 0), lang: 'en_US', alternative: alt);

    test('follows on without gaps from leaving to arrival', () {
      final s = stages(_trip());
      expect(s.map((x) => (x.start, x.end)), [
        (_t(9, 50), _t(10, 0)),
        (_t(10, 0), _t(10, 20)),
        (_t(10, 20), _t(10, 26)),
        (_t(10, 26), _t(11, 0)),
      ]);
      expect(s[2].title, contains('Track 5'));
      expect(stages(_trip(), prefs: const ReminderPrefs(card: false)), isEmpty);
    });

    test('waits for the alternative after a missed change', () {
      final s = stages(_trip(midRt: '10:30'), alt: _later());
      expect(s.last.end, _t(10, 56));
      expect(s.last.title, contains('IC2'));
    });
  });

  group('problems', () {
    List<(ProblemKind, int)> of(TripProposal t, [DateTime? now]) => [
      for (final p in TripReminders.problems(t, now ?? _t(9, 0))) (p.kind, p.ride),
    ];

    test('tells a missed change from a tight one', () {
      expect(of(_trip()), isEmpty);
      expect(of(_trip(midRt: '10:22')), isEmpty);
      expect(of(_trip(midRt: '10:24')), [(ProblemKind.tight, 1)]);
      expect(of(_trip(midRt: '10:26')), [(ProblemKind.missed, 1)]);
      // The next ride is late as well, so there is time after all.
      expect(of(_trip(midRt: '10:26', nextRt: '10:35')), isEmpty);
    });

    test('a change that was always short is not a problem', () {
      final t = _of([
        _ride('A', _stop('A', '10:00'), _stop('B', '10:20')),
        _ride('IC', _stop('B', '10:21'), _stop('C', '11:00')),
      ]);
      expect(of(t), isEmpty);
    });

    test('counts the walk to another stop', () {
      TripProposal t(String rt) => _of([
        _ride('A', _stop('A', '10:00'), _stop('B', '10:20', rt: rt)),
        _walk(_stop('B', '10:20'), _stop('B2', '10:25')),
        _ride('IC', _stop('B2', '10:30'), _stop('C', '11:00')),
      ]);
      expect(of(t('')), isEmpty);
      expect(of(t('10:26')), [(ProblemKind.missed, 1)]);
    });

    test('cancelled rides, but not those already behind the user', () {
      expect(of(_trip(nextCancelled: true)), [(ProblemKind.cancelled, 1)]);
      expect(of(_trip(firstCancelled: true), _t(10, 5)), isEmpty);
    });
  });

  test('checks 15 and 5 minutes before leaving, boarding and getting off', () {
    final times = <DateTime>[];
    var now = _t(9, 0);
    for (;;) {
      final next = TripReminders.nextCheck(_trip(), const ReminderPrefs(), now);
      if (next == null) break;
      times.add(now = next);
    }
    expect(times, [_t(9, 35), _t(9, 45), _t(9, 55), _t(10, 11), _t(10, 21), _t(10, 45), _t(10, 55)]);
  });

  group('alternatives', () {
    test('best is the first to arrive that leaves in time and works', () {
      TripProposal one(String dep, String arr, {bool cancelled = false}) =>
          _of([_ride('X', _stop('B', dep), _stop('C', arr), cancelled: cancelled)]);
      final best = TripReminders.best([
        one('10:20', '10:50'),
        one('10:32', '11:05', cancelled: true),
        one('10:35', '11:40'),
        one('10:40', '11:20'),
      ], _t(10, 31));
      expect(best?.depTime, '10:40');
    });

    test('splice keeps the rides before the broken one', () {
      final rest = _of([_ride('IC2', _stop('B', '10:56'), _stop('C', '11:30'))]);
      final t = TripReminders.splice(_trip(), 1, rest, _t(9, 0));
      expect(TripReminders.rides(t).map((l) => l.name), ['A', 'IC2']);
      expect((t.depTime, t.arrTime, t.durationMin, t.changes), ('10:00', '11:30', 90, 1));
    });

    test('takes delays from the stops of a journey', () {
      final leg = _trip().legs.first;
      final moved = LiveTripUpdates.withStops(leg, [
        _stop('Z', '09:50'),
        _stop('A', '10:00', rt: '10:03', track: '2'),
        // Listed with its departure, two minutes after the arrival.
        _stop('B', '10:22', rt: '10:27'),
      ]);
      expect((moved.origin.rtTime, moved.origin.track), ('10:03', '2'));
      expect(moved.destination.rtTime, '10:25');
    });
  });

  group('TripAlertsStore', () {
    late FakeNotifications phone;
    late FakeUpdates live;
    late DateTime now;
    late TripAlertsStore store;
    final checks = <DateTime?>[];

    TripAlertsStore open() =>
        TripAlertsStore(notifications: phone, now: () => now, onNextCheck: (at) async => checks.add(at));

    Future<void> follow([TripProposal? trip]) =>
        store.follow(trip: trip ?? _trip(), origin: _a, destination: _c, prefs: const ReminderPrefs(), lang: 'en_US');

    Future<void> at(int h, int m, [TripProposal? fresh]) async {
      now = _t(h, m);
      phone.fire(now);
      if (fresh != null) {
        live.fresh = fresh;
        await store.refresh(live, 'en_US');
      }
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      phone = FakeNotifications();
      live = FakeUpdates();
      now = _t(9, 0);
      checks.clear();
      store = open();
      await store.load(lang: 'en_US');
    });

    test('recognises a trip elsewhere in the results and after a restart', () async {
      await follow(_trip(idx: 'route_1'));
      expect(store.tracked(_trip(idx: 'route_3', depRt: '10:02')), isNotNull);
      expect(phone.scheduled, hasLength(3));
      expect(checks.last, _t(9, 35));
      final again = open();
      await again.load(lang: 'en_US');
      expect(again.trackedTrips.single.key, TripReminders.tripKey(_trip()));
    });

    test('does not ring for what is already past when set', () async {
      now = _t(9, 55);
      await follow();
      expect(phone.rang, isEmpty);
      expect(phone.scheduled, hasLength(2));
    });

    test('each reminder rings once, however often times change', () async {
      await follow();
      await at(9, 51);
      expect(phone.rang, ['Time to leave']);
      await at(9, 52, _trip(depRt: '10:01', midRt: '10:21'));
      await at(9, 53, _trip(depRt: '10:02', midRt: '10:22'));
      await at(9, 54, _trip(depRt: '10:25', midRt: '10:45', nextRt: '10:51'));
      expect(phone.rang, ['Time to leave']);
      // The one still in the shade shows the new time, without a sound.
      expect(phone.silent, isNotEmpty);
      expect(phone.scheduled.values.where((r) => r.kind == ReminderKind.leave), isEmpty);
    });

    test('moves reminders with a delay and says so once', () async {
      await follow();
      await at(9, 30, _trip(depRt: '10:06', midRt: '10:26', nextRt: '10:32'));
      expect(phone.scheduled.values.first.at, _t(9, 56));
      expect(phone.updates.single.$1, 'A is 6 min late');
      expect(phone.updates.single.$2, contains('Leave at 09:56'));
      await at(9, 31, _trip(depRt: '10:07', midRt: '10:27', nextRt: '10:33'));
      expect(phone.updates, hasLength(1));
      await at(9, 32, _trip());
      expect(phone.updates.last.$1, 'A is back on time');
    });

    test('a missed change offers the next ride, and switching follows it', () async {
      live.other = _later();
      await follow();
      await at(10, 5, _trip(midRt: '10:30'));
      expect(live.askedForRide, 1);
      expect(phone.updates.single, (
        "You won't catch IC",
        'Next: IC2 at 10:56, there at 11:30',
        NotificationService.useAlternativeAction,
      ));
      await at(10, 6, _trip(midRt: '10:31'));
      expect(phone.updates, hasLength(1));

      final key = TripReminders.tripKey(_trip());
      final t = await store.useAlternative(key, 'en_US');
      expect(store.byKey(key), isNull);
      expect(store.trackedTrips.single.key, t!.key);
      expect(phone.scheduled.values.map((r) => r.at), [_t(10, 17), _t(11, 27)]);
    });

    test('says when a missed ride can be caught after all', () async {
      live.other = _later();
      await follow();
      await at(10, 5, _trip(midRt: '10:30'));
      await at(10, 8, _trip(midRt: '10:30', nextRt: '10:40'));
      expect(phone.updates.last.$1, 'You can catch IC after all');
      expect(store.trackedTrips.single.alternative, isNull);
    });

    test('warns about a tight change, a new platform and a cancellation', () async {
      await follow();
      await at(10, 5, _trip(midRt: '10:24'));
      expect(phone.updates.last.$1, 'Only 2 min to change');
      expect(phone.updates.last.$3, NotificationService.showNextAction);
      await at(10, 7, _trip(midRt: '10:24', nextTrack: '7'));
      expect(phone.updates.last.$1, 'IC moved to track 7');
      await at(10, 9, _trip(midRt: '10:24', nextTrack: '7', nextCancelled: true));
      expect(phone.updates.last, ('IC is cancelled', 'Open Spor for other routes', null));
      expect(phone.updates, hasLength(3));
    });

    test('the user can move the time to leave', () async {
      await follow();
      await at(9, 51);
      final key = TripReminders.tripKey(_trip());
      await store.setPrefs(key, const ReminderPrefs(lead: 5, auto: false), 'en_US');
      expect(phone.scheduled.values.where((r) => r.kind == ReminderKind.leave).single.at, _t(9, 55));
      await at(9, 55);
      expect(phone.rang, ['Time to leave', 'Time to leave']);
    });

    test('a card swiped away stays away, but comes back after a restart', () async {
      await follow();
      await at(9, 55);
      phone.active.clear();
      await open().load(lang: 'en_US');
      expect(phone.cards, isNotEmpty);
      now = _t(9, 56);
      live.fresh = _trip(depRt: '10:01');
      await store.refresh(live, 'en_US');
      expect(phone.cards, isEmpty);
      expect(store.trackedTrips.single.prefs.card, isFalse);
      expect(phone.scheduled, isNotEmpty);
    });

    test('turning it off removes everything', () async {
      await follow();
      await store.unfollow(TripReminders.tripKey(_trip()));
      expect(phone.scheduled, isEmpty);
      expect(phone.cards, isEmpty);
      expect(store.trackedTrips, isEmpty);
      expect(checks.last, isNull);
    });

    test('forgets a trip that is over', () async {
      await follow();
      now = _t(12, 0);
      final later = open();
      await later.load(lang: 'en_US');
      expect(later.trackedTrips, isEmpty);
      expect(checks.last, isNull);
    });

    test('two checks right after each other look things up once', () async {
      await follow();
      live.fresh = _trip(depRt: '10:01');
      expect(await store.refresh(live, 'en_US', minGap: const Duration(minutes: 1)), 1);
      live.fresh = _trip(depRt: '10:02');
      expect(await open().refresh(live, 'en_US', minGap: const Duration(minutes: 1)), 0);
    });

    test('takes over reminders of version 1.4.0 and clears its alarms', () async {
      SharedPreferences.setMockInitialValues({
        TripAlertsStore.legacyKey: jsonEncode({
          'reminders': [
            {
              'trip': _trip().toJson(),
              'origin': _a.toJson(),
              'dest': _c.toJson(),
              'prefs': {'leave': 15, 'alight': true, 'live': false},
            },
          ],
        }),
      });
      store = open();
      await store.load(lang: 'en_US');
      expect(store.trackedTrips.single.prefs, const ReminderPrefs());
      expect(phone.cancelled, containsAll(TripReminders.legacyIds(_trip(), _a, _c)));
      expect(phone.scheduled, hasLength(3));
    });
  });

  test('stopDateTime rolls times after midnight to the next day', () {
    final stop = TripStop(name: 'X', time: '00:15', date: '', track: '', rtTime: '');
    expect(NotificationService.stopDateTime(stop, DateTime(2026, 12, 14, 23, 50)), DateTime(2026, 12, 15, 0, 15));
  });
}
