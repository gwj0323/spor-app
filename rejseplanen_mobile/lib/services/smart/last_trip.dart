import '../../models/trip.dart';
import '../notification_service.dart';

/// Evening hours in which the last trip home is worth showing.
bool isLastTripTime(DateTime now) => now.hour >= 20 || now.hour < 4;

/// The end of the traffic day: 04:00 after the evening of [now].
DateTime serviceEnd(DateTime now) =>
    now.hour < 4 ? DateTime(now.year, now.month, now.day, 4) : DateTime(now.year, now.month, now.day + 1, 4);

/// The latest trip among [trips], which were searched to arrive by
/// [serviceEnd]. Null when it leaves so late that the lines simply run all
/// night, when it has left already, or when nothing was found.
TripProposal? findLastTrip(List<TripProposal> trips, DateTime now) {
  final end = serviceEnd(now);
  TripProposal? last;
  DateTime? lastDep;
  for (final t in trips) {
    final ride = t.legs.where((l) => !l.isWalk).firstOrNull;
    if (ride == null || t.hasCancelledLeg) continue;
    final dep = NotificationService.stopDateTime(ride.origin, now);
    if (dep == null || dep.isAfter(end)) continue;
    if (lastDep == null || dep.isAfter(lastDep)) {
      last = t;
      lastDep = dep;
    }
  }
  if (lastDep == null || lastDep.isBefore(now)) return null;
  // Something still leaves in the last hour and a half: night service.
  if (lastDep.isAfter(end.subtract(const Duration(minutes: 90)))) return null;
  return last;
}
