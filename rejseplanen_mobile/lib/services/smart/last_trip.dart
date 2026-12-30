import 'dart:math' as math;

import '../../models/trip.dart';
import '../notification_service.dart';
import 'trip_analysis.dart';

/// Evening hours in which the last trip home is worth showing.
bool isLastTripTime(DateTime now) => now.hour >= 20 || now.hour < 4;

/// The end of the traffic day: 04:00 after the evening of [now].
DateTime serviceEnd(DateTime now) =>
    now.hour < 4 ? DateTime(now.year, now.month, now.day, 4) : DateTime(now.year, now.month, now.day + 1, 4);

/// The last trip home to count on, and the last one of all when that leaves
/// later but is a poor choice (several night buses, a change of a minute).
class LastTrip {
  final TripProposal trip;
  final TripProposal? later;

  /// Good trips keep running until morning, so there is no last one to catch.
  final bool allNight;
  const LastTrip(this.trip, {this.later, this.allNight = false});
}

/// Minutes needed at every change of the last trip: missing one means being
/// stuck for the night.
const int safeChangeMinutes = 4;

DateTime? _departure(TripProposal t, DateTime now) {
  final ride = t.legs.where((l) => !l.isWalk).firstOrNull;
  return ride == null ? null : NotificationService.stopDateTime(ride.origin, now);
}

DateTime? _arrival(TripProposal t, DateTime now) =>
    t.legs.isEmpty ? null : NotificationService.stopDateTime(t.legs.last.destination, now);

int _changes(TripProposal t) => math.max(0, t.legs.where((l) => !l.isWalk).length - 1);

/// Picks the last trip from [trips], everything found between [now] and
/// [serviceEnd]. [usual] are the trips that leave about now: the last one
/// must not be much slower or have many more changes than those. Null when no
/// trip can be relied on.
LastTrip? findLastTrip(List<TripProposal> trips, DateTime now, {List<TripProposal> usual = const []}) {
  final end = serviceEnd(now);
  final normal = usual.where((t) => !t.hasCancelledLeg && _departure(t, now) != null).toList();
  final fewest = normal.isEmpty ? null : normal.map(_changes).reduce(math.min);
  final fastest = normal.isEmpty ? null : normal.map((t) => t.durationMin).reduce(math.min);

  bool reliable(TripProposal t) {
    if (fewest != null && _changes(t) > fewest + 1) return false;
    if (fastest != null && t.durationMin > fastest * 1.5 + 10) return false;
    return _changes(t) == 0 || TripAnalysis.analyzeTransferRisk(t).minEffectiveBufferMin >= safeChangeMinutes;
  }

  TripProposal? last;
  DateTime? lastDep;
  TripProposal? any;
  DateTime? anyDep;
  for (final t in trips) {
    final dep = _departure(t, now);
    if (dep == null || t.hasCancelledLeg || dep.isBefore(now) || dep.isAfter(end)) continue;
    if (anyDep == null || dep.isAfter(anyDep)) {
      any = t;
      anyDep = dep;
    }
    if ((lastDep == null || dep.isAfter(lastDep)) && reliable(t)) {
      last = t;
      lastDep = dep;
    }
  }
  if (last == null || lastDep == null) return null;
  return LastTrip(
    last,
    later: anyDep!.isAfter(lastDep) ? any : null,
    // Something good still leaves in the last hour and a half.
    allNight: lastDep.isAfter(end.subtract(const Duration(minutes: 90))),
  );
}

/// Looks for the last trip home. One search returns only a handful of trips,
/// and late at night those can all be night buses, so this goes back from
/// the end of the traffic day until a reliable trip turns up. [search]
/// returns the trips that arrive by a time, or those that leave now when it
/// is given none, and null when it fails. Null when the lines run all night.
Future<LastTrip?> searchLastTrip(
  DateTime now,
  Future<List<TripProposal>?> Function(DateTime? arriveBy) search, {
  int maxSearches = 6,
}) async {
  final usual = await search(null);
  if (usual == null) return null;
  final found = <TripProposal>[];
  var by = serviceEnd(now);
  for (var i = 0; i < maxSearches; i++) {
    final page = await search(by);
    // Without this part of the night a "last" trip would be a guess.
    if (page == null) return null;
    found.addAll(page);
    final last = findLastTrip(found, now, usual: usual);
    if (last != null) return last.allNight ? null : last;
    final arrivals = [for (final t in page) ?_arrival(t, now)];
    if (arrivals.isEmpty) return null;
    final earliest = arrivals.reduce((a, b) => a.isBefore(b) ? a : b);
    final next = (earliest.isBefore(by) ? earliest : by).subtract(const Duration(minutes: 1));
    if (!next.isAfter(now)) return null;
    by = next;
  }
  return null;
}
