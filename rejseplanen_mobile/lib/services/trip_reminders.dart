import 'dart:math' as math;

import '../i18n/translations.dart';
import '../models/station.dart';
import '../models/trip.dart';
import 'notification_service.dart';

/// How one trip is followed. Nothing here has to be chosen by the user:
/// [TripReminders.autoPrefs] works it out, and the user can only move the
/// time to leave.
class ReminderPrefs {
  /// Minutes before the first ride departs that the reminder to leave comes.
  final int lead;

  /// Estimated walk to the first stop in minutes, or null when unknown.
  final int? walk;

  /// False once the user moved the time to leave.
  final bool auto;

  /// Show the live card on the way. Turned off when the user dismisses it.
  final bool card;

  const ReminderPrefs({this.lead = defaultLead, this.walk, this.auto = true, this.card = true});

  /// Used when the distance to the stop is unknown.
  static const int defaultLead = 10;

  /// Time to spare at the stop, on top of the walk.
  static const int spare = 3;
  static const int minLead = 1;
  static const int maxLead = 60;

  ReminderPrefs copyWith({int? lead, bool? auto, bool? card}) =>
      ReminderPrefs(lead: lead ?? this.lead, walk: walk, auto: auto ?? this.auto, card: card ?? this.card);

  Map<String, dynamic> toJson() => {'lead': lead, if (walk != null) 'walk': walk, 'auto': auto, 'card': card};

  /// Null for what older versions saved.
  static ReminderPrefs? fromJson(dynamic json) {
    if (json is! Map || json['lead'] is! num) return null;
    return ReminderPrefs(
      lead: (json['lead'] as num).toInt(),
      walk: (json['walk'] as num?)?.toInt(),
      auto: json['auto'] as bool? ?? true,
      card: json['card'] as bool? ?? true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderPrefs && other.lead == lead && other.walk == walk && other.auto == auto && other.card == card;

  @override
  int get hashCode => Object.hash(lead, walk, auto, card);
}

enum ReminderKind { leave, change, arrive }

/// One notification of a trip, with the time it goes off.
class PlannedReminder {
  final ReminderKind kind;

  /// Which reminder of the trip this is; stays the same when times change.
  final int slot;
  final int id;

  /// When the notification goes off.
  final DateTime at;

  /// What it is about: the first departure or reaching a stop.
  final DateTime event;
  final String title;
  final String body;

  const PlannedReminder({
    required this.kind,
    required this.slot,
    required this.id,
    required this.at,
    required this.event,
    required this.title,
    required this.body,
  });
}

/// One phase of the live card: waiting for a ride, or riding.
class CardStage {
  final int id;
  final DateTime start;
  final DateTime end;
  final String title;
  final String body;

  /// Shown in the status bar chip on Android 16+.
  final String chip;

  const CardStage({
    required this.id,
    required this.start,
    required this.end,
    required this.title,
    required this.body,
    required this.chip,
  });
}

enum ProblemKind { cancelled, missed, tight }

/// Something that stands in the way of a trip.
class TripProblem {
  final ProblemKind kind;

  /// Index among the trip's rides of the one that is cancelled or that the
  /// user may not catch.
  final int ride;

  /// Minutes left to change, for [ProblemKind.tight].
  final int gap;

  const TripProblem(this.kind, this.ride, {this.gap = 0});

  /// The trip cannot be finished as planned.
  bool get breaksTrip => kind != ProblemKind.tight;
  String get key => '${kind.name}:$ride';
}

/// Works out what to tell the user about a trip, and when. Pure functions:
/// showing and storing is up to [NotificationService] and TripAlertsStore.
class TripReminders {
  TripReminders._();

  /// How long before reaching a stop the get-off reminder comes.
  static const int alightMinutes = 3;

  /// A ride this short is announced together with the change before it.
  static const int shortRideMinutes = alightMinutes + 1;

  /// How long before a departure or arrival fresh times are looked up.
  static const List<int> checkBefore = [15, 5];

  /// Walking estimate: straight-line metres times [detour], at [walkSpeed]
  /// metres a minute. Beyond [maxWalkMetres] the user will not be walking.
  static const double detour = 1.3;
  static const double walkSpeed = 80;
  static const double maxWalkMetres = 2000;

  static List<TripLeg> rides(TripProposal trip) => [
    for (final l in trip.legs)
      if (!l.isWalk) l,
  ];

  /// Identifies a journey by its rides and their planned times, so it is
  /// recognised in a later search wherever it stands in the results.
  static String tripKey(TripProposal trip) {
    final r = rides(trip);
    if (r.isEmpty) {
      final from = trip.legs.firstOrNull?.origin;
      return 'walk|${from?.name}|${from?.date}|${trip.depTime}|${trip.arrTime}';
    }
    return r.map((l) => '${l.name}@${l.origin.name}@${l.origin.date} ${l.origin.time}').join('>');
  }

  // Notification ids: a block of 100 for each trip, well above the fixed ids
  // used elsewhere and below the 32-bit limit.
  static const int leaveSlot = 1;
  static const int updateSlot = 2;
  static const int _alightSlot = 10;
  static const int _waitSlot = 40;
  static const int _rideSlot = 70;
  static const int _maxRides = 30;

  static int idFor(String key, int slot) => 100000 + (NotificationService.stableHash(key) % 20000000) * 100 + slot;

  static Iterable<int> alertIds(TripProposal trip) sync* {
    final key = tripKey(trip);
    yield idFor(key, leaveSlot);
    for (var i = 0; i < math.min(rides(trip).length, _maxRides); i++) {
      yield idFor(key, _alightSlot + i);
    }
  }

  static Iterable<int> cardIds(TripProposal trip) sync* {
    final key = tripKey(trip);
    for (var i = 0; i < math.min(rides(trip).length, _maxRides); i++) {
      yield idFor(key, _waitSlot + i);
      yield idFor(key, _rideSlot + i);
    }
  }

  /// Ids that version 1.4.0 and earlier used, to clear what they scheduled.
  static List<int> legacyIds(TripProposal trip, Station origin, Station destination) {
    final base = NotificationService.stableHash('${trip.depTime}|${trip.arrTime}|${origin.name}|${destination.name}');
    return [
      (base + 101) % 100000,
      (base + 301) % 100000,
      for (var i = 0; i < trip.legs.length; i++) (base + 200 + i) % 100000,
    ];
  }

  // ---------------------------------------------------------------------------
  // Times
  // ---------------------------------------------------------------------------

  static DateTime? _at(TripStop s, DateTime ref, {bool realtime = true}) =>
      NotificationService.stopDateTime(s, ref, realtime: realtime);

  static int _minutes(DateTime? from, DateTime? to) =>
      from == null || to == null ? 0 : (to.difference(from).inSeconds / 60).floor();

  static String clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static String _stopClock(TripStop s) => s.rtTime.isNotEmpty ? s.rtTime : s.time;

  static bool hasTrack(TripStop s) => s.track.isNotEmpty && s.track != '-';

  static String _track(TripStop s, String lang) =>
      hasTrack(s) ? I18n.tr('notif_track_suffix', lang, {'track': s.track}) : '';

  /// When the first ride departs; for a trip on foot, when it starts.
  static DateTime? departure(TripProposal trip, DateTime ref) {
    if (trip.legs.isEmpty) return null;
    return _at((rides(trip).firstOrNull ?? trip.legs.first).origin, ref);
  }

  static DateTime? leaveAt(TripProposal trip, ReminderPrefs prefs, DateTime ref) =>
      departure(trip, ref)?.subtract(Duration(minutes: prefs.lead));

  /// Minutes the first ride leaves later than planned.
  static int departureDelay(TripProposal trip, DateTime ref) {
    if (trip.legs.isEmpty) return 0;
    final stop = (rides(trip).firstOrNull ?? trip.legs.first).origin;
    return _minutes(_at(stop, ref, realtime: false), _at(stop, ref));
  }

  /// When to leave, from the walk to the first stop: the one in the trip
  /// itself, or an estimate from [metresToStop]. Without either, or when the
  /// stop is too far to walk, a fixed time.
  static ReminderPrefs autoPrefs(TripProposal trip, {double? metresToStop}) {
    final first = trip.legs.firstOrNull;
    if (first != null && first.isWalk && rides(trip).isNotEmpty) {
      final ref = DateTime.now();
      final walk = _minutes(_at(first.origin, ref, realtime: false), _at(first.destination, ref, realtime: false));
      if (walk > 0) return ReminderPrefs(lead: _clampLead(walk + ReminderPrefs.spare), walk: walk);
    }
    final walk = metresToStop == null ? null : walkMinutes(metresToStop);
    if (walk != null) {
      return ReminderPrefs(lead: _clampLead(walk + ReminderPrefs.spare), walk: walk);
    }
    return const ReminderPrefs();
  }

  /// Estimated walk for a straight-line distance, or null when it is too far
  /// to walk.
  static int? walkMinutes(double metres) =>
      metres > maxWalkMetres ? null : math.max(1, (metres * detour / walkSpeed).ceil());

  static int _clampLead(int lead) => lead.clamp(ReminderPrefs.minLead, ReminderPrefs.maxLead);

  // ---------------------------------------------------------------------------
  // Problems
  // ---------------------------------------------------------------------------

  static bool isCancelled(TripLeg l) => l.cancelled || l.origin.cancelled || l.destination.cancelled;

  /// The walk needed between ride [r] and the next one, in minutes.
  static int _changeWalk(TripProposal trip, int r, DateTime ref) {
    final list = rides(trip);
    if (list[r].destination.name == list[r + 1].origin.name) return 1;
    final from = trip.legs.indexOf(list[r]);
    final to = trip.legs.indexOf(list[r + 1]);
    var total = 0;
    for (var i = from + 1; i < to; i++) {
      final l = trip.legs[i];
      total += _minutes(_at(l.origin, ref, realtime: false), _at(l.destination, ref, realtime: false));
    }
    return math.max(1, total);
  }

  /// Problems with the part of [trip] still ahead at [now], the first one
  /// that breaks the trip leading.
  static List<TripProblem> problems(TripProposal trip, DateTime now) {
    final list = rides(trip);
    final out = <TripProblem>[];
    for (var r = 0; r < list.length; r++) {
      final dep = _at(list[r].origin, now);
      if (dep == null) continue;
      if (isCancelled(list[r])) {
        if (dep.isAfter(now)) out.add(TripProblem(ProblemKind.cancelled, r));
        continue;
      }
      if (r == 0 || isCancelled(list[r - 1])) continue;
      final arr = _at(list[r - 1].destination, now);
      if (arr == null || !(arr.isAfter(now) || dep.isAfter(now))) continue;
      final gap = _minutes(arr, dep);
      final planned = _minutes(
        _at(list[r - 1].destination, now, realtime: false),
        _at(list[r].origin, now, realtime: false),
      );
      final need = _changeWalk(trip, r - 1, now);
      if (gap < math.min(need, planned)) {
        out.add(TripProblem(ProblemKind.missed, r));
      } else if (gap - need < 2 && gap <= planned - 2) {
        out.add(TripProblem(ProblemKind.tight, r, gap: gap));
      }
    }
    out.sort((a, b) => a.breaksTrip == b.breaksTrip ? a.ride.compareTo(b.ride) : (a.breaksTrip ? -1 : 1));
    return out;
  }

  /// The first problem that keeps [trip] from being finished. Looks at the
  /// whole trip, so the answer stays the same while under way.
  static TripProblem? _breakIn(TripProposal trip, DateTime ref) =>
      problems(trip, ref.subtract(const Duration(days: 2))).where((p) => p.breaksTrip).firstOrNull;

  // ---------------------------------------------------------------------------
  // Reminders
  // ---------------------------------------------------------------------------

  /// Every reminder of [trip], oldest first, including those already past.
  /// After a ride that cannot be caught there are none; the change before it
  /// points to [alternative] instead.
  static List<PlannedReminder> plan({
    required TripProposal trip,
    required Station destination,
    required ReminderPrefs prefs,
    required DateTime now,
    required String lang,
    TripProposal? alternative,
  }) {
    final key = tripKey(trip);
    final list = rides(trip);
    final out = <PlannedReminder>[];

    void add(ReminderKind kind, int slot, DateTime at, DateTime event, String title, String body) => out.add(
      PlannedReminder(kind: kind, slot: slot, id: idFor(key, slot), at: at, event: event, title: title, body: body),
    );

    final start = departure(trip, now);
    if (start == null) return out;
    final leave = start.subtract(Duration(minutes: prefs.lead));
    if (list.isEmpty) {
      add(
        ReminderKind.leave,
        leaveSlot,
        leave,
        start,
        I18n.tr('notif_leave_title', lang),
        I18n.tr('notif_leave_walk_only_body', lang, {'dest': destination.name, 'time': trip.arrTime}),
      );
      return out;
    }

    final broken = _breakIn(trip, now);
    final usable = broken?.ride ?? list.length;

    if (usable > 0) {
      final ride = list.first;
      add(
        ReminderKind.leave,
        leaveSlot,
        leave,
        start,
        I18n.tr('notif_leave_title', lang),
        I18n.tr(prefs.walk != null ? 'notif_leave_walk_body' : 'notif_leave_body', lang, {
          'line': ride.name,
          'time': _stopClock(ride.origin),
          'station': ride.origin.name,
          'track': _track(ride.origin, lang),
          'direction': ride.direction,
          'walk': '${prefs.walk ?? 0}',
        }),
      );
    }

    bool short(int r) =>
        r > 0 && r < usable && _minutes(_at(list[r].origin, now), _at(list[r].destination, now)) <= shortRideMinutes;

    // What to do after getting off ride r.
    String next(int r) {
      if (r == list.length - 1) return '';
      if (broken != null && r + 1 == broken.ride) {
        final line = list[r + 1].name;
        final alt = alternative == null ? null : rides(alternative).elementAtOrNull(r + 1);
        if (alt == null) {
          return I18n.tr(
            broken.kind == ProblemKind.cancelled ? 'notif_change_cancelled' : 'notif_change_missed',
            lang,
            {'line': line},
          );
        }
        return I18n.tr('notif_change_alternative', lang, {
          'line': alt.name,
          'time': _stopClock(alt.origin),
          'track': _track(alt.origin, lang),
          'station': alt.origin.name,
        });
      }
      final n = list[r + 1];
      final walk = list[r].destination.name != n.origin.name;
      final body = I18n.tr(
        walk ? 'notif_change_walk_body' : (hasTrack(n.origin) ? 'notif_change_track_body' : 'notif_change_body'),
        lang,
        {
          'line': n.name,
          'time': _stopClock(n.origin),
          'platform': n.origin.track,
          'track': _track(n.origin, lang),
          'station': n.origin.name,
          'gap': '${math.max(0, _minutes(_at(list[r].destination, now), _at(n.origin, now)))}',
        },
      );
      if (!short(r + 1)) return body;
      final ride = I18n.tr('notif_then_off', lang, {
        'min': '${math.max(1, _minutes(_at(n.origin, now), _at(n.destination, now)))}',
        'station': n.destination.name,
      });
      return [body, ride, next(r + 1)].where((s) => s.isNotEmpty).join('\n');
    }

    for (var r = 0; r < math.min(usable, _maxRides); r++) {
      if (short(r)) continue;
      final dep = _at(list[r].origin, now);
      final reach = _at(list[r].destination, now);
      if (reach == null) continue;
      var at = reach.subtract(const Duration(minutes: alightMinutes));
      if (dep != null && at.isBefore(dep)) at = dep;
      final stop = list[r].destination.name;
      if (r < list.length - 1) {
        add(
          ReminderKind.change,
          _alightSlot + r,
          at,
          reach,
          I18n.tr('notif_change_title', lang, {'station': stop}),
          next(r),
        );
      } else {
        final end = _at(trip.legs.last.destination, now) ?? reach;
        final walk = trip.legs.last.isWalk ? _minutes(reach, end) : 0;
        add(
          ReminderKind.arrive,
          _alightSlot + r,
          at,
          reach,
          I18n.tr('notif_arrive_title', lang, {'station': stop}),
          I18n.tr(walk > 0 ? 'notif_arrive_walk_body' : 'notif_arrive_body', lang, {
            'dest': destination.name,
            'walk': '$walk',
            'time': clock(walk > 0 ? end : reach),
          }),
        );
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// The phases of the live card: from the time to leave until the last stop
  /// that can still be reached.
  static List<CardStage> cardStages({
    required TripProposal trip,
    required ReminderPrefs prefs,
    required DateTime now,
    required String lang,
    TripProposal? alternative,
  }) {
    final list = rides(trip);
    final out = <CardStage>[];
    if (!prefs.card || list.isEmpty) return out;
    final key = tripKey(trip);
    final broken = _breakIn(trip, now);
    final usable = broken?.ride ?? list.length;

    void wait(int r, TripLeg ride, DateTime? from) {
      final dep = _at(ride.origin, now);
      if (from == null || dep == null || !dep.isAfter(from)) return;
      out.add(
        CardStage(
          id: idFor(key, _waitSlot + r),
          start: from,
          end: dep,
          title: '${ride.name}${_track(ride.origin, lang)}',
          body: I18n.tr('notif_card_wait_body', lang, {'time': _stopClock(ride.origin), 'station': ride.origin.name}),
          chip: _stopClock(ride.origin),
        ),
      );
    }

    for (var r = 0; r < math.min(usable, _maxRides); r++) {
      final ride = list[r];
      final dep = _at(ride.origin, now);
      final arr = _at(ride.destination, now);
      wait(r, ride, r == 0 ? leaveAt(trip, prefs, now) : _at(list[r - 1].destination, now));
      if (dep == null || arr == null || !arr.isAfter(dep)) continue;
      final nextRide = r + 1 < usable ? list[r + 1] : null;
      out.add(
        CardStage(
          id: idFor(key, _rideSlot + r),
          start: dep,
          end: arr,
          title: I18n.tr('notif_card_ride_title', lang, {'line': ride.name, 'station': ride.destination.name}),
          body: nextRide == null
              ? I18n.tr('notif_card_ride_body', lang, {'time': _stopClock(ride.destination)})
              : I18n.tr('notif_card_ride_change_body', lang, {
                  'time': _stopClock(ride.destination),
                  'line': nextRide.name,
                  'track': _track(nextRide.origin, lang),
                }),
          chip: _stopClock(ride.destination),
        ),
      );
    }
    final alt = alternative == null ? null : rides(alternative).elementAtOrNull(usable);
    if (usable > 0 && usable < math.min(list.length, _maxRides) && alt != null) {
      wait(usable, alt, _at(list[usable - 1].destination, now));
    }
    return out;
  }

  /// The next moment after [now] at which fresh times are worth a lookup:
  /// a little before the user has to leave, board or get off.
  static DateTime? nextCheck(TripProposal trip, ReminderPrefs prefs, DateTime now) {
    final list = rides(trip);
    final times = <DateTime>[
      for (final m in checkBefore) ...[
        ?leaveAt(trip, prefs, now)?.subtract(Duration(minutes: m)),
        for (final r in list) ?_at(r.origin, now)?.subtract(Duration(minutes: m)),
        if (list.isNotEmpty) ?_at(list.last.destination, now)?.subtract(Duration(minutes: m)),
      ],
    ]..sort();
    // Skip ones right after now: the caller has just looked.
    final from = now.add(const Duration(minutes: 1));
    return times.where((t) => t.isAfter(from)).firstOrNull;
  }

  // ---------------------------------------------------------------------------
  // Matching and joining trips
  // ---------------------------------------------------------------------------

  /// The trip in [candidates] that is the same journey as [old].
  static TripProposal? match(TripProposal old, List<TripProposal> candidates) {
    if (rides(old).isEmpty) return null;
    final want = tripKey(old);
    return candidates.where((c) => tripKey(c) == want).firstOrNull;
  }

  /// Of [candidates], the one that arrives first among those that leave at or
  /// after [ready] and can be finished.
  static TripProposal? best(List<TripProposal> candidates, DateTime ready) {
    TripProposal? found;
    DateTime? foundEnd;
    for (final c in candidates) {
      if (rides(c).isEmpty || _breakIn(c, ready) != null) continue;
      final dep = _at(c.legs.first.origin, ready);
      final end = _at(c.legs.last.destination, ready);
      if (dep == null || end == null || dep.isBefore(ready)) continue;
      if (foundEnd == null || end.isBefore(foundEnd)) {
        found = c;
        foundEnd = end;
      }
    }
    return found;
  }

  /// [trip] up to ride [ride], continued with [rest].
  static TripProposal splice(TripProposal trip, int ride, TripProposal rest, DateTime ref) {
    if (ride == 0) return rest;
    final last = trip.legs.indexOf(rides(trip)[ride - 1]);
    final legs = [...trip.legs.take(last + 1), ...rest.legs];
    return TripProposal(
      idx: rest.idx,
      durationMin: math.max(0, _minutes(_at(legs.first.origin, ref), _at(legs.last.destination, ref))),
      depTime: trip.depTime,
      arrTime: rest.arrTime,
      changes: legs.where((l) => !l.isWalk).length - 1,
      legs: legs,
    );
  }
}
