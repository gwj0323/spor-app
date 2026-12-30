import '../models/station.dart';
import '../models/trip.dart';
import 'api_client.dart';
import 'notification_service.dart';
import 'trip_reminders.dart';

/// Where the latest times of a followed trip come from.
abstract class TripUpdates {
  /// [trip] with its current times, or null when they cannot be had.
  Future<TripProposal?> latest(TripProposal trip, Station origin, Station destination, DateTime now);

  /// A way to finish [trip] when its ride number [ride] cannot be taken:
  /// the rides before it, then the first connection that works.
  Future<TripProposal?> alternative(TripProposal trip, int ride, Station origin, Station destination, DateTime now);
}

class LiveTripUpdates implements TripUpdates {
  final RejseplanenApiClient client;
  const LiveTripUpdates(this.client);

  @override
  Future<TripProposal?> latest(TripProposal trip, Station origin, Station destination, DateTime now) async {
    if (trip.legs.isEmpty) return null;
    final start = trip.legs.first.origin;
    final found = TripReminders.match(
      trip,
      await _search(origin.id, destination.id, start.date.isEmpty ? null : start.date, start.time),
    );
    if (found != null) return found;
    // A search may leave out a trip that is already under way, so ask about
    // each ride that is still ahead.
    final departed = TripReminders.departure(trip, now);
    return departed != null && departed.isBefore(now) ? _rideByRide(trip, now) : null;
  }

  Future<List<TripProposal>> _search(String from, String to, String? date, String time) async {
    final res = await client.getTrips(from, to, dateStr: date, timeStr: time);
    // Cached answers are old news, and demo data is not real.
    return res.source == DataSource.live && !res.hasFailure ? res.data : const [];
  }

  Future<TripProposal?> _rideByRide(TripProposal trip, DateTime now) async {
    var updated = false;
    final legs = <TripLeg>[];
    for (final leg in trip.legs) {
      final ref = leg.journeyDetailRef;
      final arrival = NotificationService.stopDateTime(leg.destination, now);
      if (leg.isWalk || ref == null || arrival == null || arrival.isBefore(now)) {
        legs.add(leg);
        continue;
      }
      final res = await client.getJourneyDetail(ref);
      final stops = res.source == DataSource.live && !res.hasFailure ? res.data : const <TripStop>[];
      legs.add(withStops(leg, stops));
      updated = updated || stops.isNotEmpty;
    }
    if (!updated) return null;
    return TripProposal(
      idx: trip.idx,
      durationMin: trip.durationMin,
      depTime: trip.depTime,
      arrTime: trip.arrTime,
      changes: trip.changes,
      legs: legs,
    );
  }

  /// [leg] with the delays, platforms and cancellations found in [stops],
  /// the stops of its vehicle's journey.
  static TripLeg withStops(TripLeg leg, List<TripStop> stops) {
    final from = stops.indexWhere((s) => s.name == leg.origin.name);
    final to = stops.indexWhere((s) => s.name == leg.destination.name, from < 0 ? 0 : from + 1);
    return TripLeg(
      type: leg.type,
      name: leg.name,
      direction: leg.direction,
      origin: from < 0 ? leg.origin : _moved(leg.origin, stops[from]),
      destination: to < 0 ? leg.destination : _moved(leg.destination, stops[to]),
      notes: leg.notes,
      journeyDetailRef: leg.journeyDetailRef,
      stops: leg.stops,
      cancelled: leg.cancelled,
    );
  }

  /// A journey lists departure times where it has them, so the delay is
  /// carried over rather than the time: [stop] may be an arrival.
  static TripStop _moved(TripStop stop, TripStop live) {
    final ref = DateTime.now();
    final planned = NotificationService.stopDateTime(live, ref, realtime: false);
    final actual = NotificationService.stopDateTime(live, ref);
    final own = NotificationService.stopDateTime(stop, ref, realtime: false);
    if (planned == null || actual == null || own == null) return stop;
    final at = own.add(actual.difference(planned));
    String two(int n) => n.toString().padLeft(2, '0');
    return TripStop(
      name: stop.name,
      time: stop.time,
      date: stop.date,
      track: TripReminders.hasTrack(live) ? live.track : stop.track,
      rtTime: TripReminders.clock(at),
      rtDate: stop.date.isEmpty ? '' : '${at.year}-${two(at.month)}-${two(at.day)}',
      cancelled: live.cancelled,
    );
  }

  @override
  Future<TripProposal?> alternative(
    TripProposal trip,
    int ride,
    Station origin,
    Station destination,
    DateTime now,
  ) async {
    final rides = TripReminders.rides(trip);
    if (ride >= rides.length) return null;
    // Before the first ride the whole trip can change; after that the user
    // is at, or on the way to, the stop where they change.
    var from = origin.id;
    var ready = now;
    if (ride > 0) {
      from = rides[ride - 1].destination.name;
      final arrival = NotificationService.stopDateTime(rides[ride - 1].destination, now);
      if (arrival != null && arrival.isAfter(now)) ready = arrival;
      ready = ready.add(const Duration(minutes: 1));
    } else {
      final planned = NotificationService.stopDateTime(trip.legs.first.origin, now, realtime: false);
      if (planned != null && planned.isAfter(now)) ready = planned;
    }
    String two(int n) => n.toString().padLeft(2, '0');
    final results = await _search(
      from,
      destination.id,
      '${ready.year}-${two(ready.month)}-${two(ready.day)}',
      TripReminders.clock(ready),
    );
    // Whole minutes: a ride at 08:23 is still fine at 08:23:20.
    final floor = DateTime(ready.year, ready.month, ready.day, ready.hour, ready.minute);
    final rest = TripReminders.best(results, floor);
    return rest == null ? null : TripReminders.splice(trip, ride, rest, now);
  }
}
