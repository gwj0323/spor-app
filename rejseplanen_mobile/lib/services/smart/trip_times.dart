import '../../models/trip.dart';
import '../notification_service.dart';

/// When the user has to set out and when they arrive, with delays counted in.
/// A walk to the first stop starts later when the first ride is late, and a
/// walk at the end shifts with the last ride.
class TripTimes {
  final DateTime? leave;
  final DateTime? arrive;

  /// The trip starts with a walk rather than at the stop.
  final bool walksFirst;

  const TripTimes({this.leave, this.arrive, this.walksFirst = false});

  factory TripTimes.of(TripProposal trip, DateTime now) {
    if (trip.legs.isEmpty) return const TripTimes();
    DateTime? planned(TripStop s) => NotificationService.stopDateTime(s, now, realtime: false);
    Duration late(TripStop? s) {
      if (s == null) return Duration.zero;
      final live = NotificationService.stopDateTime(s, now);
      final plan = planned(s);
      return live == null || plan == null ? Duration.zero : live.difference(plan);
    }

    final rides = trip.legs.where((l) => !l.isWalk);
    return TripTimes(
      leave: planned(trip.legs.first.origin)?.add(late(rides.firstOrNull?.origin)),
      arrive: planned(trip.legs.last.destination)?.add(late(rides.lastOrNull?.destination)),
      walksFirst: trip.legs.first.isWalk && rides.isNotEmpty,
    );
  }

  /// Whole minutes until it is time to leave; negative once it has passed.
  int? minutesLeft(DateTime now) => leave == null ? null : (leave!.difference(now).inSeconds / 60).ceil();

  bool missed(DateTime now) => (minutesLeft(now) ?? 0) < 0;

  static String clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}
