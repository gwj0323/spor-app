import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/route_alerts.dart';

TripStop _s(String time, {String? rt, bool cancelled = false}) =>
    TripStop(name: 'X', time: time, date: '2026-12-15', track: '1', rtTime: rt ?? time, cancelled: cancelled);

TripProposal _trip(String dep, {String? rt, bool cancelled = false, String line = 'IC 845'}) => TripProposal(
  idx: dep,
  durationMin: 30,
  depTime: dep,
  arrTime: '23:59',
  changes: 0,
  legs: [
    TripLeg(type: 'WALK', name: 'Walk', direction: '', origin: _s(dep), destination: _s(dep), notes: ''),
    TripLeg(
      type: 'IC',
      name: line,
      direction: 'Aarhus H',
      origin: _s(dep, rt: rt),
      destination: _s('23:59'),
      notes: '',
      cancelled: cancelled,
    ),
  ],
);

void main() {
  final now = DateTime(2026, 12, 15, 8, 0);

  test('no issue when trips run on time', () {
    expect(findRouteIssue([_trip('08:05'), _trip('08:20')], now), isNull);
  });

  test('a cancelled trip is reported with the next one that runs', () {
    final issue = findRouteIssue([
      _trip('08:05', cancelled: true),
      _trip('08:15', cancelled: true),
      _trip('08:25'),
    ], now);
    expect(issue?.kind, RouteIssueKind.cancelled);
    expect(issue?.plannedTime, '08:05');
    expect(issue?.nextOkTime, '08:25');
  });

  test('small delays are ignored, big ones reported', () {
    expect(findRouteIssue([_trip('08:05', rt: '08:08')], now), isNull);
    final issue = findRouteIssue([_trip('08:05', rt: '08:12')], now);
    expect(issue?.kind, RouteIssueKind.delayed);
    expect(issue?.delayMin, 7);
    expect(issue?.line, 'IC 845');
  });

  test('trips outside the window are ignored', () {
    expect(findRouteIssue([_trip('07:30', cancelled: true), _trip('10:00', cancelled: true)], now), isNull);
  });

  test('the key changes when the delay changes', () {
    final a = findRouteIssue([_trip('08:05', rt: '08:12')], now)!;
    final b = findRouteIssue([_trip('08:05', rt: '08:20')], now)!;
    expect(a.key, isNot(b.key));
  });
}
