import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/departure.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/commute_watch.dart';
import 'package:mobile/services/device_calendar.dart';
import 'package:mobile/services/route_alerts.dart';
import 'package:mobile/services/smart/commute_habits.dart';
import 'package:mobile/services/smart/crowding.dart';
import 'package:mobile/services/smart/delay_history.dart';
import 'package:mobile/services/smart/last_trip.dart';
import 'package:mobile/services/smart/notice_filter.dart';
import 'package:mobile/services/smart_transit_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _a = Station(id: '1', name: 'A');
final _b = Station(id: '2', name: 'B');

CommuteEvent _event(DateTime t, {Station? from, Station? to}) => CommuteEvent(
  origin: from ?? _a,
  dest: to ?? _b,
  timestampMs: t.millisecondsSinceEpoch,
  hourOfDay: t.hour + t.minute / 60,
  weekday: t.weekday,
);

String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';
String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// A trip of several rides, changing at stops named after their number.
TripProposal _rides(List<(DateTime, DateTime)> times) => TripProposal(
  idx: '${times.first.$1}',
  durationMin: times.last.$2.difference(times.first.$1).inMinutes,
  depTime: _clock(times.first.$1),
  arrTime: _clock(times.last.$2),
  changes: times.length - 1,
  legs: [
    for (final (i, t) in times.indexed)
      TripLeg(
        type: 'Bus',
        name: 'Bus $i',
        direction: '',
        notes: '',
        origin: TripStop(name: 'S$i', time: _clock(t.$1), date: _date(t.$1), track: '-', rtTime: _clock(t.$1)),
        destination: TripStop(
          name: 'S${i + 1}',
          time: _clock(t.$2),
          date: _date(t.$2),
          track: '-',
          rtTime: _clock(t.$2),
        ),
      ),
  ],
);

TripProposal _trip(DateTime dep, DateTime arr, {int delay = 0, bool cancelled = false, String line = 'C'}) {
  final late = Duration(minutes: delay);
  return TripProposal(
    idx: '$dep',
    durationMin: arr.difference(dep).inMinutes,
    depTime: _clock(dep),
    arrTime: _clock(arr),
    changes: 0,
    legs: [
      TripLeg(
        type: 'S-Tog',
        name: line,
        direction: 'B',
        notes: '',
        cancelled: cancelled,
        origin: TripStop(
          name: 'A',
          time: _clock(dep),
          date: _date(dep),
          track: '1',
          rtTime: _clock(dep.add(late)),
          rtDate: _date(dep.add(late)),
          hasRealtime: true,
        ),
        destination: TripStop(
          name: 'B',
          time: _clock(arr),
          date: _date(arr),
          track: '1',
          rtTime: _clock(arr.add(late)),
          rtDate: _date(arr.add(late)),
          hasRealtime: true,
        ),
      ),
    ],
  );
}

void main() {
  // 2026-12-30 is a Wednesday.
  final now = DateTime(2026, 12, 30, 7, 30);

  group('commute habits', () {
    test('three different weekdays at about the same time make a habit', () {
      final events = [
        for (final d in [21, 22, 28]) _event(DateTime(2026, 12, d, 8, d % 7)),
      ];
      final h = findCommuteHabits(events, now).single;
      expect(h.days, 3);
      expect(h.weekend, isFalse);
      expect(h.minuteOfDay, inInclusiveRange(480, 486));
    });

    test('many searches on one day do not', () {
      final events = [for (var i = 0; i < 10; i++) _event(DateTime(2026, 12, 28, 8, i))];
      expect(findCommuteHabits(events, now), isEmpty);
    });

    test('scattered times and old searches do not', () {
      expect(
        findCommuteHabits([
          for (final h in [6, 11, 17]) _event(DateTime(2026, 12, 15 + h ~/ 6, h)),
        ], now),
        isEmpty,
      );
      expect(findCommuteHabits([for (var d = 2; d < 6; d++) _event(DateTime(2026, 11, d, 8))], now), isEmpty);
    });

    test('the same route can be a habit in the morning and at night', () {
      final events = [
        for (final d in [21, 22, 28]) ...[_event(DateTime(2026, 12, d, 8)), _event(DateTime(2026, 12, d, 17))],
      ];
      expect(findCommuteHabits(events, now).map((h) => h.minuteOfDay ~/ 60), unorderedEquals([8, 17]));
    });

    test('is due before its time on the right kind of day', () {
      final h = CommuteHabit(origin: _a, dest: _b, minuteOfDay: 8 * 60, weekend: false, days: 3);
      expect(habitsDue([h], now), [h]);
      expect(habitsDue([h], DateTime(2026, 12, 30, 6)), isEmpty);
      expect(habitsDue([h], DateTime(2026, 12, 30, 8, 30)), isEmpty);
      expect(habitsDue([h], DateTime(2026, 12, 26, 7, 30)), isEmpty);
    });
  });

  group('commute problems', () {
    DateTime t(int h, int m) => DateTime(2026, 12, 30, h, m);

    test('small delays stay quiet, a cancellation offers the next arrival', () {
      final until = t(8, 30);
      expect(findCommuteIssue([_trip(t(8, 0), t(8, 20), delay: 6)], now, until: until), isNull);
      final trips = [_trip(t(8, 0), t(8, 20), cancelled: true), _trip(t(8, 10), t(8, 30))];
      final issue = findCommuteIssue(trips, now, until: until)!;
      expect(issue.kind, RouteIssueKind.cancelled);
      final alt = bestAlternative(trips, issue.trip, now);
      final (title, body) = CommuteWatch.alertText(issue, alt, 'B', 'zh_CN');
      expect(title, '08:00 去 B 的 C 取消了');
      expect(body, '可以坐 08:10 的 C，08:30 到。');
    });

    test('a late train that still arrives first has no alternative', () {
      final late = _trip(t(8, 0), t(8, 20), delay: 12);
      expect(bestAlternative([late, _trip(t(8, 20), t(8, 40))], late, now), isNull);
      expect(bestAlternative([late, _trip(t(8, 5), t(8, 25))], late, now), isNotNull);
    });
  });

  group('delay history', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Departure dep(DateTime planned, int delay, {bool realtime = true}) => Departure(
      name: 'C',
      type: 'S-Tog',
      stop: 'A',
      direction: 'B',
      time: _clock(planned),
      date: _date(planned),
      rtTime: _clock(planned.add(Duration(minutes: delay))),
      rtDate: _date(planned.add(Duration(minutes: delay))),
      track: '1',
      delay: delay,
      status: 'normal',
      messages: '',
      hasRealtime: realtime,
    );

    test('answers after five days and survives a restart', () async {
      final h = DelayHistory();
      final days = [21, 22, 23, 28, 29];
      for (final d in days) {
        expect(h.usual('C', 'A', DateTime(2026, 12, 30, 8)), isNull);
        final planned = DateTime(2026, 12, d, 8);
        await h.recordBoard([dep(planned, 4)], now: planned.add(const Duration(minutes: 2)));
      }
      final again = DelayHistory();
      await again.load();
      final u = again.usual('C', 'A', DateTime(2026, 12, 30, 8, 10))!;
      expect((u.median, u.seen, u.late, u.isOftenLate), (4, 5, 5, true));
      expect(again.usual('C', 'A', DateTime(2026, 12, 30, 15)), isNull, reason: 'other time of day');
      expect(again.usual('C', 'A', DateTime(2027, 1, 2, 8)), isNull, reason: 'weekend');
    });

    test('ignores early prognoses and departures without one', () async {
      final h = DelayHistory();
      final planned = DateTime(2026, 12, 30, 8);
      await h.recordBoard([dep(planned, 0)], now: planned.subtract(const Duration(minutes: 30)));
      await h.recordBoard([dep(planned, 0, realtime: false)], now: planned);
      expect(h.length, 0);
      await h.recordTrips([_trip(planned, planned.add(const Duration(minutes: 20)), delay: 3)], now: planned);
      expect(h.length, 1);
    });
  });

  group('last trip', () {
    final evening = DateTime(2026, 12, 30, 22);
    DateTime night(int h, int m) => DateTime(2026, 12, 31, h, m);

    test('is the latest departure that is not cancelled', () {
      final trips = [
        _trip(DateTime(2026, 12, 30, 23, 50), night(0, 20)),
        _trip(night(0, 30), night(1, 0)),
        _trip(night(0, 50), night(1, 20), cancelled: true),
      ];
      expect(findLastTrip(trips, evening)!.trip.depTime, '00:30');
    });

    test('is not shown when lines run all night', () {
      final last = findLastTrip([_trip(night(0, 30), night(1, 0)), _trip(night(3, 20), night(3, 50))], evening);
      expect(last!.allNight, isTrue);
    });

    // Hillerød, as found on the emulator: a direct train at 00:34, then only
    // three night buses in a row with a change of one minute.
    final direct = _trip(night(0, 34), night(1, 15));
    final buses = _rides([(night(2, 13), night(2, 40)), (night(2, 41), night(3, 5)), (night(3, 15), night(3, 50))]);
    final usual = [_trip(DateTime(2026, 12, 30, 22, 4), DateTime(2026, 12, 30, 22, 45))];

    test('is one to rely on, not the last night bus', () {
      final last = findLastTrip([buses, direct], evening, usual: usual)!;
      expect(last.trip.depTime, '00:34');
      expect(last.later!.depTime, '02:13');
    });

    test('a change of a minute is never relied on', () {
      expect(findLastTrip([buses], evening), isNull);
      final tight = _rides([(night(0, 50), night(1, 5)), (night(1, 7), night(1, 20))]);
      final safe = _rides([(night(0, 40), night(0, 55)), (night(1, 0), night(1, 20))]);
      expect(findLastTrip([tight, safe], evening)!.trip.depTime, '00:40');
    });

    test('the search goes back until a good trip turns up', () async {
      final asked = <DateTime?>[];
      final last = await searchLastTrip(evening, (by) async {
        asked.add(by);
        if (by == null) return usual;
        return by == night(4, 0) ? [buses] : [direct];
      });
      expect(last!.trip.depTime, '00:34');
      expect(last.later!.depTime, '02:13');
      expect(asked, [null, night(4, 0), night(3, 49)]);
    });

    test('nothing is claimed after a failed search or with night service', () async {
      expect(await searchLastTrip(evening, (by) async => by == null ? usual : null), isNull);
      final allNight = _trip(night(3, 10), night(3, 50));
      expect(await searchLastTrip(evening, (by) async => by == null ? usual : [allNight]), isNull);
    });

    test('the traffic day ends at four', () {
      expect(serviceEnd(evening), DateTime(2026, 12, 31, 4));
      expect(serviceEnd(night(1, 0)), DateTime(2026, 12, 31, 4));
      expect(isLastTripTime(DateTime(2026, 12, 30, 15)), isFalse);
    });
  });

  group('notices', () {
    bool matters(Map<String, dynamic> m) =>
        NoticeFilter.matters(m, from: 'Fredericia St.', to: 'Odense St.', fromIdx: 5, toIdx: 9);

    test('a lift only matters where the user gets on or off', () {
      expect(matters({'head': 'Elevatoren på Fredericia er ude af drift'}), isTrue);
      expect(matters({'head': 'Elevatoren på Kongens Nytorv er ude af drift'}), isFalse);
    });

    test('a stretch the user does not ride does not matter', () {
      expect(matters({'head': 'x', 'routeIdxFrom': 0, 'routeIdxTo': 32}), isTrue);
      expect(matters({'head': 'x', 'routeIdxFrom': 0, 'routeIdxTo': 5}), isFalse);
      expect(matters({'head': 'x', 'routeIdxFrom': 9, 'routeIdxTo': 12}), isFalse);
      expect(matters({'head': 'x', 'routeIdxFrom': 7, 'routeIdxTo': 7}), isTrue);
      expect(matters({'head': 'x'}), isTrue);
    });
  });

  test('crowding takes the real-time status and the fullest class', () {
    expect(parseCrowding(null), isNull);
    expect(
      parseCrowding([
        {'name': '2', 's': 'NA'},
      ]),
      isNull,
    );
    expect(
      parseCrowding([
        {'s': 'L', 'sRt': 'M'},
        {'s': 'L'},
      ]),
      Crowding.medium,
    );
    expect(saysFewerCars('ICL63kører med færre vogne mellem Kbh. Lufthavn og Aarhus H'), isTrue);
    expect(saysFewerCars('Elevatoren er ude af drift'), isFalse);
  });

  test('calendar: the next event at a real place', () {
    CalendarEvent e(String title, String place, int h) =>
        CalendarEvent(title: title, place: place, start: DateTime(2026, 12, 30, h));
    final picked = DeviceCalendar.pickEvent([
      e('Lunch', 'Vesterbrogade 1', 12),
      e('Call', 'https://zoom.us/j/1', 9),
      e('Meeting', 'Microsoft Teams', 9),
      e('Spor: A ➔ B', 'A, Denmark', 9),
      e('Gone', 'Nørreport', 6),
      e('No place', ' ', 8),
    ], now);
    expect(picked!.title, 'Lunch');
  });

  test('usual route: only routes that were looked up', () {
    final s = SmartTransitService();
    final favorites = [
      {'origin': Station(id: '8', name: 'X'), 'dest': Station(id: '9', name: 'Y')},
    ];
    expect(s.usualRoute(favoriteTrips: favorites, nowOverride: now), isNull);
    s.recordCommuteAction(_a, _b, timestamp: DateTime(2026, 12, 29, 7, 30));
    expect(s.usualRoute(favoriteTrips: favorites, nowOverride: now)!.dest.id, '2');
  });
}
