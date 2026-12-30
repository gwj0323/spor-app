import '../models/trip.dart';
import 'api/hafas_parser.dart';

enum RouteIssueKind { cancelled, delayed }

/// A problem with the next departure on a saved route.
class RouteIssue {
  final RouteIssueKind kind;

  /// The affected trip.
  final TripProposal trip;

  /// Line name of the affected leg, such as "IC 845" or "S-tog C".
  final String line;

  /// Planned departure of the affected leg, "HH:mm".
  final String plannedTime;

  /// Planned date of the affected leg, "yyyy-MM-dd" (may be empty).
  final String date;

  /// Minutes late, for [RouteIssueKind.delayed].
  final int delayMin;

  /// Departure time of the next trip that is not cancelled, if any.
  final String? nextOkTime;

  const RouteIssue({
    required this.kind,
    required this.trip,
    required this.line,
    required this.plannedTime,
    required this.date,
    this.delayMin = 0,
    this.nextOkTime,
  });

  /// Identifies this issue so the same problem is only announced once.
  String get key => "${kind.name}|$line|$date|$plannedTime|$delayMin";
}

/// Delays below this are not worth a notification.
const int routeAlertMinDelay = 5;

/// Looks at the trips found for a saved route and returns the first problem
/// with a trip that leaves within [window] of [now]: a cancelled leg, or a
/// leg leaving [routeAlertMinDelay]+ minutes late. Null when all is well.
RouteIssue? findRouteIssue(
  List<TripProposal> trips,
  DateTime now, {
  Duration window = const Duration(minutes: 90),
  int minDelay = routeAlertMinDelay,
}) {
  final rides = <(TripProposal, TripLeg, DateTime)>[];
  for (final trip in trips) {
    final legs = trip.legs.where((l) => !l.isWalk).toList();
    if (legs.isEmpty) continue;
    final first = legs.first;
    final dep = HafasParser.dateTimeOf(first.origin.date, first.origin.time);
    if (dep == null) continue;
    rides.add((trip, first, dep));
  }

  String? nextOk(TripProposal after) {
    var seen = false;
    for (final (trip, _, _) in rides) {
      if (identical(trip, after)) {
        seen = true;
        continue;
      }
      if (seen && !trip.hasCancelledLeg) return trip.depTime;
    }
    return null;
  }

  for (final (trip, first, dep) in rides) {
    // Skip trips that already left, or are too far ahead to matter yet.
    if (dep.isBefore(now.subtract(const Duration(minutes: 1))) || dep.isAfter(now.add(window))) continue;

    final cancelledLeg = trip.legs.where((l) => !l.isWalk && (l.cancelled || l.origin.cancelled)).firstOrNull;
    if (cancelledLeg != null) {
      return RouteIssue(
        kind: RouteIssueKind.cancelled,
        trip: trip,
        line: cancelledLeg.name,
        plannedTime: cancelledLeg.origin.time,
        date: cancelledLeg.origin.date,
        nextOkTime: nextOk(trip),
      );
    }

    final delay = HafasParser.delayMinutes(
      time: first.origin.time,
      date: first.origin.date,
      rtTime: first.origin.rtTime,
      rtDate: first.origin.rtDate,
    );
    if (delay >= minDelay) {
      return RouteIssue(
        kind: RouteIssueKind.delayed,
        trip: trip,
        line: first.name,
        plannedTime: first.origin.time,
        date: first.origin.date,
        delayMin: delay,
      );
    }
  }
  return null;
}
