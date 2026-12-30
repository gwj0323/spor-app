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
    final rides = trip.legs.where((l) => !l.isWalk);
    return TripTimes(
      leave: _planned(trip.legs.first.origin, now)?.add(_late(rides.firstOrNull?.origin, now)),
      arrive: _planned(trip.legs.last.destination, now)?.add(_late(rides.lastOrNull?.destination, now)),
      walksFirst: trip.legs.first.isWalk && rides.isNotEmpty,
    );
  }

  static DateTime? _planned(TripStop s, DateTime now) => NotificationService.stopDateTime(s, now, realtime: false);

  static Duration _late(TripStop? s, DateTime now) {
    if (s == null) return Duration.zero;
    final live = NotificationService.stopDateTime(s, now);
    final plan = _planned(s, now);
    return live == null || plan == null ? Duration.zero : live.difference(plan);
  }

  /// The legs of [trip] with walks moved along with the rides next to them:
  /// the first walk with the ride it leads to, others with the ride before.
  static List<TripLeg> legs(TripProposal trip, DateTime now) {
    final firstRide = trip.legs.where((l) => !l.isWalk).firstOrNull;
    TripLeg? before;
    final out = <TripLeg>[];
    for (final leg in trip.legs) {
      if (!leg.isWalk) {
        before = leg;
        out.add(leg);
        continue;
      }
      final late = _late(before == null ? firstRide?.origin : before.destination, now);
      TripStop move(TripStop s) {
        final at = late == Duration.zero ? null : _planned(s, now)?.add(late);
        if (at == null) return s;
        return TripStop(
          name: s.name,
          time: s.time,
          date: s.date,
          track: s.track,
          rtTime: clock(at),
          rtDate: '${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')}',
          lat: s.lat,
          lon: s.lon,
        );
      }

      out.add(
        TripLeg(
          type: leg.type,
          name: leg.name,
          direction: leg.direction,
          origin: move(leg.origin),
          destination: move(leg.destination),
          notes: leg.notes,
          notices: leg.notices,
          journeyDetailRef: leg.journeyDetailRef,
          stops: leg.stops,
          cancelled: leg.cancelled,
        ),
      );
    }
    return out;
  }

  /// Minutes from setting out to arriving, null when either is unknown.
  int? get minutes {
    if (leave == null || arrive == null) return null;
    final min = arrive!.difference(leave!).inMinutes;
    return min > 0 ? min : null;
  }

  /// Whole minutes until it is time to leave; negative once it has passed.
  int? minutesLeft(DateTime now) => leave == null ? null : (leave!.difference(now).inSeconds / 60).ceil();

  bool missed(DateTime now) => (minutesLeft(now) ?? 0) < 0;

  static String clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}
