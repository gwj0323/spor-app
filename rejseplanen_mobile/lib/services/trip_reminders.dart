import '../i18n/translations.dart';
import '../models/station.dart';
import '../models/trip.dart';
import 'api_client.dart';
import 'notification_service.dart';

/// What the user asked to be reminded of for one trip.
///
/// Two kinds of reminder cover a whole journey: one to set off, and one
/// shortly before every stop where the user has to get off (each change and
/// the last stop). The live card shows the current ride in the notification
/// shade.
class ReminderPrefs {
  /// Minutes before the trip starts; 0 means no reminder to set off.
  final int leaveMinutes;

  /// A reminder shortly before every stop where the user gets off.
  final bool alight;

  /// Show the live trip card while travelling.
  final bool live;

  const ReminderPrefs({this.leaveMinutes = 10, this.alight = true, this.live = false});

  static const List<int> leaveOptions = [0, 5, 10, 15, 20];

  /// How long before reaching a stop the get-off reminder comes.
  static const Duration alightAdvance = Duration(minutes: 2);

  bool get any => leaveMinutes > 0 || alight || live;

  ReminderPrefs copyWith({int? leaveMinutes, bool? alight, bool? live}) => ReminderPrefs(
    leaveMinutes: leaveMinutes ?? this.leaveMinutes,
    alight: alight ?? this.alight,
    live: live ?? this.live,
  );

  Map<String, dynamic> toJson() => {'leave': leaveMinutes, 'alight': alight, 'live': live};

  /// Also reads what older versions saved (separate departure, transfer
  /// and arrival switches).
  static ReminderPrefs fromJson(dynamic json) {
    if (json is! Map) return const ReminderPrefs();
    if (json.containsKey('leave')) {
      return ReminderPrefs(
        leaveMinutes: (json['leave'] as num?)?.toInt() ?? 10,
        alight: json['alight'] as bool? ?? true,
        live: json['live'] as bool? ?? false,
      );
    }
    final dep = json['dep'] as bool? ?? true;
    return ReminderPrefs(
      leaveMinutes: dep ? (json['depMin'] as num?)?.toInt() ?? 10 : 0,
      alight: (json['transfer'] as bool? ?? true) || (json['arr'] as bool? ?? true),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderPrefs && other.leaveMinutes == leaveMinutes && other.alight == alight && other.live == live;

  @override
  int get hashCode => Object.hash(leaveMinutes, alight, live);
}

enum ReminderKind { leave, change, arrive }

/// One notification of a trip, with the time it goes off.
class PlannedReminder {
  final ReminderKind kind;
  final int id;

  /// When the notification goes off.
  final DateTime at;

  /// What it is about: the start of the trip or reaching a stop.
  final DateTime event;
  final String title;
  final String body;

  /// The station the reminder is about, for short labels.
  final String station;

  const PlannedReminder({
    required this.kind,
    required this.id,
    required this.at,
    required this.event,
    required this.title,
    required this.body,
    required this.station,
  });

  /// Its time has passed but the event has not, so it is sent right away.
  bool isDue(DateTime now) => !at.isAfter(now);
}

class TripReminders {
  TripReminders._();

  static int idBase(TripProposal trip, {Station? origin, Station? destination}) {
    final sig = StringBuffer()
      ..write(trip.depTime)
      ..write('|')
      ..write(trip.arrTime);
    if (origin != null) sig.write('|${origin.name}');
    if (destination != null) sig.write('|${destination.name}');
    return NotificationService.stableHash(sig.toString());
  }

  /// Every notification id a trip can use, including those of older
  /// versions, so cancelling clears all of them.
  static List<int> allIds(TripProposal trip, {Station? origin, Station? destination}) {
    final base = idBase(trip, origin: origin, destination: destination);
    return [
      (base + 101) % 100000,
      (base + 301) % 100000,
      for (var i = 0; i < trip.legs.length; i++) (base + 200 + i) % 100000,
    ];
  }

  static String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static String _track(TripStop s, String lang) =>
      s.track.isNotEmpty && s.track != '-' ? I18n.tr('notif_track_suffix', lang, {'track': s.track}) : '';

  static int _minutes(DateTime? from, DateTime? to) =>
      (from == null || to == null) ? 0 : to.difference(from).inMinutes.clamp(0, 24 * 60);

  /// The notifications [prefs] gives for [trip], oldest first. Reminders
  /// whose event has already passed are left out; those whose own time has
  /// passed are kept, and sent at once.
  static List<PlannedReminder> plan({
    required TripProposal trip,
    required Station origin,
    required Station destination,
    required ReminderPrefs prefs,
    required DateTime now,
    required String lang,
  }) {
    final legs = trip.legs;
    if (legs.isEmpty) return const [];
    final base = idBase(trip, origin: origin, destination: destination);
    DateTime? at(TripStop s) => NotificationService.stopDateTime(s, now);
    final out = <PlannedReminder>[];

    void add(ReminderKind kind, int id, DateTime? event, Duration advance, String station, String title, String body) {
      if (event == null || !event.isAfter(now)) return;
      out.add(
        PlannedReminder(
          kind: kind,
          id: id % 100000,
          at: event.subtract(advance),
          event: event,
          title: title,
          body: body,
          station: station,
        ),
      );
    }

    final rideIdx = [
      for (var i = 0; i < legs.length; i++)
        if (!legs[i].isWalk) i,
    ];

    if (prefs.leaveMinutes > 0) {
      final start = at(legs.first.origin);
      // When the reminder is already due it goes out now, so say how long
      // is really left.
      final left = start == null ? prefs.leaveMinutes : (start.difference(now).inSeconds / 60).ceil();
      final leaveIn = '${left.clamp(1, prefs.leaveMinutes)}';
      if (rideIdx.isEmpty) {
        add(
          ReminderKind.leave,
          base + 101,
          start,
          Duration(minutes: prefs.leaveMinutes),
          origin.name,
          I18n.tr('notif_leave_title', lang, {'min': leaveIn}),
          I18n.tr('notif_leave_walk_only_body', lang, {'dest': destination.name, 'time': trip.arrTime}),
        );
      } else {
        final ride = legs[rideIdx.first];
        final walk = rideIdx.first > 0 ? _minutes(start, at(ride.origin)) : 0;
        final params = {
          'min': leaveIn,
          'line': ride.name,
          'time': ride.origin.rtTime.isNotEmpty ? ride.origin.rtTime : ride.origin.time,
          'station': ride.origin.name,
          'track': _track(ride.origin, lang),
          'direction': ride.direction,
          'walk': '$walk',
        };
        add(
          ReminderKind.leave,
          base + 101,
          start,
          Duration(minutes: prefs.leaveMinutes),
          ride.origin.name,
          I18n.tr('notif_leave_title', lang, params),
          I18n.tr(walk > 0 ? 'notif_leave_walk_body' : 'notif_leave_body', lang, params),
        );
      }
    }

    if (prefs.alight) {
      for (var r = 0; r < rideIdx.length; r++) {
        final i = rideIdx[r];
        final ride = legs[i];
        final reach = at(ride.destination);
        final stop = ride.destination.name;
        final isLast = r == rideIdx.length - 1;
        if (!isLast) {
          final next = legs[rideIdx[r + 1]];
          final nextDep = at(next.origin);
          final walkLeg = rideIdx[r + 1] > i + 1;
          add(
            ReminderKind.change,
            base + 200 + i,
            reach,
            ReminderPrefs.alightAdvance,
            stop,
            I18n.tr('notif_change_title', lang, {'station': stop, 'line': next.name}),
            I18n.tr(walkLeg ? 'notif_change_walk_body' : 'notif_change_body', lang, {
              'line': next.name,
              'time': next.origin.rtTime.isNotEmpty ? next.origin.rtTime : next.origin.time,
              'track': _track(next.origin, lang),
              'station': next.origin.name,
              'gap': '${_minutes(reach, nextDep)}',
            }),
          );
        } else {
          final end = at(legs.last.destination);
          final walk = i < legs.length - 1 ? _minutes(reach, end) : 0;
          final params = {
            'station': stop,
            'dest': destination.name,
            'walk': '$walk',
            'time': end == null ? trip.arrTime : _clock(end),
          };
          add(
            ReminderKind.arrive,
            base + 200 + i,
            reach,
            ReminderPrefs.alightAdvance,
            stop,
            I18n.tr('notif_arrive_title', lang, params),
            I18n.tr(walk > 0 ? 'notif_arrive_walk_body' : 'notif_arrive_body', lang, params),
          );
        }
      }
    }

    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// The trip in [candidates] that is the same journey as [old]: the same
  /// rides, leaving at the same planned time. Used to pick up delays.
  static TripProposal? match(TripProposal old, List<TripProposal> candidates) {
    String sig(TripProposal t) =>
        t.legs.where((l) => !l.isWalk).map((l) => '${l.name}@${l.origin.name}@${l.origin.time}').join('>');
    final want = sig(old);
    if (want.isEmpty) return null;
    for (final c in candidates) {
      if (sig(c) == want) return c;
    }
    return null;
  }

  /// Minutes the trip's first ride leaves later than planned (negative when
  /// early), or 0 when unknown.
  static int departureDelay(TripProposal trip, DateTime now) {
    final ride = trip.legs.firstWhere((l) => !l.isWalk, orElse: () => trip.legs.first);
    final planned = NotificationService.stopDateTime(ride.origin, now, realtime: false);
    final actual = NotificationService.stopDateTime(ride.origin, now);
    return (planned == null || actual == null) ? 0 : actual.difference(planned).inMinutes;
  }

  /// Searches [trip]'s route again from its planned start, for
  /// [TripAlertsStore.refresh]. Null when no live answer could be had.
  static Future<List<TripProposal>?> searchAgain(
    RejseplanenApiClient client,
    TripProposal trip,
    Station origin,
    Station destination,
  ) async {
    if (trip.legs.isEmpty) return null;
    final start = trip.legs.first.origin;
    final res = await client.getTrips(
      origin.id,
      destination.id,
      dateStr: start.date.isEmpty ? null : start.date,
      timeStr: start.time,
    );
    if (res.hasFailure || res.isMock) return null;
    return res.data;
  }
}
