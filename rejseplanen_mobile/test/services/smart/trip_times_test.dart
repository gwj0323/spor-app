import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/smart/trip_times.dart';

TripStop _stop(String time, {String rt = ''}) =>
    TripStop(name: 'x', time: time, date: '2026-12-30', track: '', rtTime: rt, rtDate: rt.isEmpty ? '' : '2026-12-30');

TripLeg _leg(String type, TripStop from, TripStop to) =>
    TripLeg(type: type, name: type, direction: '', origin: from, destination: to, notes: '');

TripProposal _trip(List<TripLeg> legs) =>
    TripProposal(idx: 'x', durationMin: 18, depTime: '15:16', arrTime: '15:34', changes: 0, legs: legs);

void main() {
  DateTime at(int h, int m, [int s = 0]) => DateTime(2026, 12, 30, h, m, s);

  test('counts down to the start of the walk, not to the ride', () {
    final trip = _trip([_leg('WALK', _stop('15:16'), _stop('15:18')), _leg('MET', _stop('15:18'), _stop('15:34'))]);
    expect(TripTimes.of(trip, at(15, 10)).minutesLeft(at(15, 10)), 6);
    expect(TripTimes.of(trip, at(15, 16, 30)).missed(at(15, 16, 30)), isFalse);
    // The metro leaves in a minute, but the walk takes two.
    expect(TripTimes.of(trip, at(15, 17)).missed(at(15, 17)), isTrue);
    expect(TripTimes.of(trip, at(15, 17)).walksFirst, isTrue);
  });

  test('a late first ride leaves more time to set out', () {
    final trip = _trip([
      _leg('WALK', _stop('15:16'), _stop('15:18')),
      _leg('MET', _stop('15:18', rt: '15:21'), _stop('15:32', rt: '15:36')),
      _leg('WALK', _stop('15:32'), _stop('15:34')),
    ]);
    final times = TripTimes.of(trip, at(15, 17));
    expect(times.minutesLeft(at(15, 17)), 2);
    expect(TripTimes.clock(times.leave!), '15:19');
    expect(TripTimes.clock(times.arrive!), '15:38');
    // 15:19 to 15:38, and the walks in the details say the same.
    expect(times.minutes, 19);
    final legs = TripTimes.legs(trip, at(15, 17));
    expect((legs.first.origin.rtTime, legs.first.destination.rtTime), ('15:19', '15:21'));
    expect((legs.last.origin.rtTime, legs.last.destination.rtTime), ('15:36', '15:38'));
    expect(legs[1], same(trip.legs[1]));
  });
}
