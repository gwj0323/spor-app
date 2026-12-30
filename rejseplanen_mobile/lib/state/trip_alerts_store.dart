import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n/translations.dart';
import '../models/station.dart';
import '../models/trip.dart';
import '../services/notification_service.dart';
import '../services/trip_reminders.dart';
import '../services/trip_updates.dart';

export '../services/trip_reminders.dart' show ReminderPrefs;

/// A trip the user asked to be reminded about.
class TrackedTrip {
  final TripProposal trip;
  final Station origin;
  final Station destination;
  final ReminderPrefs prefs;

  /// Another way to finish the trip, once it cannot go as planned.
  final TripProposal? alternative;

  /// Slots of reminders that have gone off; each one sounds only once.
  final Set<int> sent;

  /// Problems and changes the user has been told about.
  final Set<String> told;

  const TrackedTrip(
    this.trip,
    this.origin,
    this.destination, {
    this.prefs = const ReminderPrefs(),
    this.alternative,
    this.sent = const {},
    this.told = const {},
  });

  String get key => TripReminders.tripKey(trip);

  TrackedTrip copyWith({
    TripProposal? trip,
    ReminderPrefs? prefs,
    TripProposal? Function()? alternative,
    Set<int>? sent,
    Set<String>? told,
  }) => TrackedTrip(
    trip ?? this.trip,
    origin,
    destination,
    prefs: prefs ?? this.prefs,
    alternative: alternative == null ? this.alternative : alternative(),
    sent: sent ?? this.sent,
    told: told ?? this.told,
  );

  List<PlannedReminder> plan(DateTime now, String lang) => TripReminders.plan(
    trip: trip,
    destination: destination,
    prefs: prefs,
    now: now,
    lang: lang,
    alternative: alternative,
  );

  /// The problem that keeps the trip from going as planned, if any.
  TripProblem? problem(DateTime now) => TripReminders.problems(trip, now).firstOrNull;

  Map<String, dynamic> toJson() => {
    'trip': trip.toJson(),
    'origin': origin.toJson(),
    'dest': destination.toJson(),
    'prefs': prefs.toJson(),
    if (alternative != null) 'alt': alternative!.toJson(),
    'sent': sent.toList(),
    'told': told.toList(),
  };

  static TrackedTrip? fromJson(dynamic json) {
    if (json is! Map) return null;
    try {
      final trip = TripProposal.fromJson(Map<String, dynamic>.from(json['trip'] as Map));
      return TrackedTrip(
        trip,
        Station.fromJson(Map<String, dynamic>.from(json['origin'] as Map)),
        Station.fromJson(Map<String, dynamic>.from(json['dest'] as Map)),
        prefs: ReminderPrefs.fromJson(json['prefs']) ?? TripReminders.autoPrefs(trip),
        alternative: json['alt'] is Map ? TripProposal.fromJson(Map<String, dynamic>.from(json['alt'] as Map)) : null,
        sent: {...(json['sent'] as List? ?? const []).whereType<int>()},
        told: {...(json['told'] as List? ?? const []).whereType<String>()},
      );
    } catch (_) {
      return null;
    }
  }

  /// Expected end of the trip, or null if it cannot be determined.
  DateTime? arrival(DateTime now) {
    final legs = (alternative ?? trip).legs;
    return legs.isEmpty ? null : NotificationService.stopDateTime(legs.last.destination, now);
  }

  bool isOver(DateTime now) {
    final end = arrival(now);
    return end != null && now.isAfter(end.add(const Duration(minutes: 15)));
  }
}

/// The trips the user is reminded about. Persisted, and shared with the
/// background checks: those run in an isolate of their own, so every change
/// starts from what is stored.
class TripAlertsStore extends ChangeNotifier {
  static const String storageKey = 'spor_trip_alerts_v2';
  static const String legacyKey = 'spor_trip_alerts_v1';
  static const String _checkedKey = 'spor_trip_alerts_checked';

  final NotificationService _notifications;
  final DateTime Function() _now;

  /// Called with the next moment fresh times are worth looking up, or null.
  final Future<void> Function(DateTime? at)? onNextCheck;

  TripAlertsStore({NotificationService? notifications, DateTime Function()? now, this.onNextCheck})
    : _notifications = notifications ?? NotificationService(),
      _now = now ?? DateTime.now;

  final Map<String, TrackedTrip> _trips = {};

  /// Trips with reminders, the soonest first.
  List<TrackedTrip> get trackedTrips {
    final now = _now();
    DateTime start(TrackedTrip t) => TripReminders.departure(t.trip, now) ?? now;
    return _trips.values.where((t) => !t.isOver(now)).toList()..sort((a, b) => start(a).compareTo(start(b)));
  }

  TrackedTrip? tracked(TripProposal trip) => _trips[TripReminders.tripKey(trip)];
  TrackedTrip? byKey(String key) => _trips[key];

  // ---------------------------------------------------------------------------
  // Storage
  // ---------------------------------------------------------------------------

  /// Loads saved trips and, given [lang], schedules them again: alarms are
  /// lost when their permission is withdrawn, and this restores them.
  Future<void> load({String? lang}) async {
    await _read();
    await _migrate(lang);
    if (lang != null) {
      for (final t in trackedTrips) {
        _trips[t.key] = await _sync(t, t, lang, restore: true);
      }
      await _clearFinished();
      await _write();
      await _planCheck();
    }
    notifyListeners();
  }

  Future<void> _read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString(storageKey);
      final list = raw == null ? const [] : jsonDecode(raw) as List;
      _trips.clear();
      for (final j in list) {
        final t = TrackedTrip.fromJson(j);
        if (t != null) _trips[t.key] = t;
      }
    } catch (e) {
      debugPrint('[TripAlertsStore] load failed: $e');
    }
  }

  /// Picks up what version 1.4.0 and earlier stored, and removes what they
  /// scheduled under other ids. Waits for a start with a language.
  Future<void> _migrate(String? lang) async {
    if (lang == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(legacyKey);
      if (raw == null) return;
      await prefs.remove(legacyKey);
      for (final j in ((jsonDecode(raw) as Map)['reminders'] as List? ?? const [])) {
        final t = TrackedTrip.fromJson(j);
        if (t == null) continue;
        await _notifications.cancelIds(TripReminders.legacyIds(t.trip, t.origin, t.destination));
        if (!t.isOver(_now())) _trips.putIfAbsent(t.key, () => t);
      }
      await _notifications.cancelIds([for (var i = 0; i < 24; i++) NotificationService.legacyCardId + i]);
    } catch (e) {
      debugPrint('[TripAlertsStore] migration failed: $e');
    }
  }

  Future<void> _write() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonEncode([for (final t in _trips.values) t.toJson()]));
    } catch (e) {
      debugPrint('[TripAlertsStore] save failed: $e');
    }
  }

  Future<void> _clearFinished() async {
    final now = _now();
    for (final t in _trips.values.where((t) => t.isOver(now)).toList()) {
      await _cancelAll(t);
      _trips.remove(t.key);
    }
  }

  Future<void> _cancelAll(TrackedTrip t) => _notifications.cancelIds([
    ...TripReminders.alertIds(t.trip),
    ...TripReminders.cardIds(t.trip),
    TripReminders.idFor(t.key, TripReminders.updateSlot),
  ]);

  Future<void> _planCheck() async {
    final now = _now();
    final times = [for (final t in trackedTrips) ?TripReminders.nextCheck(t.trip, t.prefs, now)]..sort();
    await onNextCheck?.call(times.firstOrNull);
  }

  Future<void> _finish() async {
    await _clearFinished();
    await _write();
    notifyListeners();
    await _planCheck();
  }

  // ---------------------------------------------------------------------------
  // Changes by the user
  // ---------------------------------------------------------------------------

  /// Starts following [trip]. Reminders whose time has passed already are
  /// not sent: the user is looking at the trip right now.
  Future<TrackedTrip> follow({
    required TripProposal trip,
    required Station origin,
    required Station destination,
    required ReminderPrefs prefs,
    required String lang,
  }) async {
    await _read();
    final now = _now();
    var t = TrackedTrip(trip, origin, destination, prefs: prefs);
    t = t.copyWith(
      sent: {
        for (final r in t.plan(now, lang))
          if (!r.at.isAfter(now)) r.slot,
      },
      told: _known(trip, now),
    );
    _trips[t.key] = await _sync(null, t, lang);
    await _finish();
    return _trips[t.key] ?? t;
  }

  /// What the user can already see about [trip]; only later changes are news.
  static Set<String> _known(TripProposal trip, DateTime now) => {
    for (final p in TripReminders.problems(trip, now)) p.key,
    'delay:${TripReminders.departureDelay(trip, now)}',
  };

  Future<void> unfollow(String key) async {
    await _read();
    final t = _trips.remove(key);
    if (t != null) await _cancelAll(t);
    await _finish();
  }

  Future<void> setPrefs(String key, ReminderPrefs prefs, String lang) async {
    await _read();
    final old = _trips[key];
    if (old == null) return;
    final now = _now();
    // Moving the time to leave into the future makes it sound again.
    final leave = TripReminders.leaveAt(old.trip, prefs, now);
    final again = prefs.lead != old.prefs.lead && leave != null;
    final next = old.copyWith(
      prefs: prefs,
      sent: again
          ? {...old.sent.where((s) => s != TripReminders.leaveSlot), if (!leave.isAfter(now)) TripReminders.leaveSlot}
          : null,
    );
    _trips[key] = await _sync(old, next, lang, leaveMoved: again);
    await _finish();
  }

  /// Continues with the alternative of a trip that broke down.
  Future<TrackedTrip?> useAlternative(String key, String lang) async {
    await _read();
    final old = _trips[key];
    final alt = old?.alternative;
    if (old == null || alt == null) return null;
    final now = _now();
    await _cancelAll(old);
    _trips.remove(key);
    var t = TrackedTrip(alt, old.origin, old.destination, prefs: old.prefs);
    t = t.copyWith(
      sent: {
        for (final r in t.plan(now, lang))
          if (!r.at.isAfter(now)) r.slot,
      },
      told: _known(alt, now),
    );
    _trips[t.key] = await _sync(null, t, lang);
    await _finish();
    return _trips[t.key];
  }

  /// Called when the user closes the live card.
  Future<void> hideCard(String key, String lang) async {
    final t = _trips[key];
    if (t != null) await setPrefs(key, t.prefs.copyWith(card: false), lang);
  }

  // ---------------------------------------------------------------------------
  // Keeping up with the traffic
  // ---------------------------------------------------------------------------

  /// Looks up the latest times of trips that start within three hours or are
  /// under way, moves their reminders and tells the user what matters.
  /// Skipped when another check finished less than [minGap] ago. Returns how
  /// many trips changed.
  Future<int> refresh(TripUpdates updates, String lang, {Duration minGap = Duration.zero}) async {
    final prefs = await SharedPreferences.getInstance();
    await _read();
    final now = _now();
    final last = prefs.getInt(_checkedKey);
    if (last != null) {
      final since = now.difference(DateTime.fromMillisecondsSinceEpoch(last));
      if (!since.isNegative && since < minGap) {
        await _planCheck();
        return 0;
      }
    }
    await prefs.setInt(_checkedKey, now.millisecondsSinceEpoch);

    var changed = 0;
    for (final tracked in trackedTrips) {
      final start = TripReminders.departure(tracked.trip, now);
      if (start == null || start.isAfter(now.add(const Duration(hours: 3)))) continue;
      final fresh = await updates.latest(tracked.trip, tracked.origin, tracked.destination, now);
      if (fresh == null) continue;

      // Look again for a way out while the trip stays broken: the last
      // suggestion may be late or gone by now.
      final broken = TripReminders.problems(fresh, now).where((p) => p.breaksTrip).firstOrNull;
      final alternative = broken == null
          ? null
          : await updates.alternative(fresh, broken.ride, tracked.origin, tracked.destination, now) ??
                tracked.alternative;

      // The user may have changed or removed the trip during the lookups.
      await _read();
      final current = _trips[tracked.key];
      if (current == null) continue;
      final next = current.copyWith(trip: fresh, alternative: () => alternative);
      if (jsonEncode(next.toJson()) == jsonEncode(current.toJson())) continue;
      changed++;
      final synced = await _sync(current, next, lang);
      _trips[tracked.key] = await _announce(current, synced, now, lang);
      await _write();
    }
    await _finish();
    return changed;
  }

  /// Brings the notifications in line with [t]. Reminders that have gone off
  /// (under the times of [old]) never sound again; one still in the shade is
  /// updated without a sound. A live card the user swiped away stays away,
  /// except on [restore], when it may be gone for other reasons. Returns [t]
  /// with what has been sent.
  Future<TrackedTrip> _sync(
    TrackedTrip? old,
    TrackedTrip t,
    String lang, {
    bool restore = false,
    bool leaveMoved = false,
  }) async {
    final now = _now();
    final sent = {...t.sent};
    final before = {for (final r in old?.plan(now, lang) ?? const <PlannedReminder>[]) r.slot: r};
    for (final r in before.values) {
      if (!r.at.isAfter(now) && !(leaveMoved && r.kind == ReminderKind.leave)) sent.add(r.slot);
    }
    final active = await _notifications.activeIds();
    final keep = <int>{};

    for (final r in t.plan(now, lang)) {
      if (!r.event.isAfter(now)) continue;
      keep.add(r.id);
      if (!sent.contains(r.slot)) {
        if (r.at.isAfter(now)) {
          await _notifications.scheduleReminder(r, tripKey: t.key, lang: lang);
        } else {
          await _notifications.showReminder(r, tripKey: t.key, lang: lang);
          sent.add(r.slot);
        }
      } else if (active.contains(r.id)) {
        final was = before[r.slot];
        if (was == null || was.title != r.title || was.body != r.body) {
          await _notifications.showReminder(r, tripKey: t.key, lang: lang, silent: true);
        }
      }
    }
    await _notifications.cancelIds(TripReminders.alertIds(t.trip).where((id) => !keep.contains(id)));

    var prefs = t.prefs;
    if (old != null && !restore && prefs.card && await _notifications.canBeExact()) {
      final shown = TripReminders.cardStages(
        trip: old.trip,
        prefs: old.prefs,
        now: now,
        lang: lang,
        alternative: old.alternative,
      ).where((s) => s.start.isBefore(now.subtract(const Duration(minutes: 1))) && s.end.isAfter(now)).firstOrNull;
      if (shown != null && !active.contains(shown.id)) prefs = prefs.copyWith(card: false);
    }
    final stages = TripReminders.cardStages(
      trip: t.trip,
      prefs: prefs,
      now: now,
      lang: lang,
      alternative: t.alternative,
    ).where((s) => s.end.isAfter(now)).toList();
    final cards = {for (final s in stages) s.id};
    await _notifications.cancelIds(TripReminders.cardIds(t.trip).where((id) => !cards.contains(id)));
    for (final s in stages) {
      await _notifications.showCard(s, tripKey: t.key, lang: lang);
    }
    return t.copyWith(sent: sent, prefs: prefs);
  }

  /// Sends at most one message about what changed between [old] and [t]: the
  /// most serious thing the user does not know yet.
  Future<TrackedTrip> _announce(TrackedTrip old, TrackedTrip t, DateTime now, String lang) async {
    final list = TripReminders.rides(t.trip);
    final told = {...t.told};
    final problems = TripReminders.problems(t.trip, now);
    final keys = {for (final p in problems) p.key};
    String time(TripStop s) => s.rtTime.isNotEmpty ? s.rtTime : s.time;

    Future<TrackedTrip> send(String title, String body, {String? action}) async {
      await _notifications.showTripUpdate(
        id: TripReminders.idFor(t.key, TripReminders.updateSlot),
        title: title,
        body: body,
        tripKey: t.key,
        lang: lang,
        action: action,
      );
      return t.copyWith(told: told);
    }

    for (final p in problems) {
      if (!told.add(p.key)) continue;
      final ride = list[p.ride];
      final params = {'line': ride.name, 'gap': '${p.gap}', 'station': ride.origin.name};
      if (p.kind == ProblemKind.tight) {
        return send(
          I18n.tr('notif_tight_title', lang, params),
          I18n.tr('notif_tight_body', lang, {
            ...params,
            'time': time(ride.origin),
            'track': TripReminders.hasTrack(ride.origin)
                ? I18n.tr('notif_track_suffix', lang, {'track': ride.origin.track})
                : '',
          }),
          action: NotificationService.showNextAction,
        );
      }
      final alt = t.alternative;
      final altRide = alt == null ? null : TripReminders.rides(alt).elementAtOrNull(p.ride);
      return send(
        I18n.tr(p.kind == ProblemKind.cancelled ? 'notif_trip_cancelled_title' : 'notif_missed_title', lang, params),
        alt == null || altRide == null
            ? I18n.tr('notif_no_alternative_body', lang)
            : I18n.tr('notif_alternative_body', lang, {
                'line': altRide.name,
                'time': time(altRide.origin),
                'arrive': time(alt.legs.last.destination),
              }),
        action: altRide != null ? NotificationService.useAlternativeAction : null,
      );
    }

    // Good news matters too: the user may have given up on the ride.
    final recovered = told
        .where((k) => (k.startsWith('missed:') || k.startsWith('cancelled:')) && !keys.contains(k))
        .toList();
    for (final k in recovered) {
      told.remove(k);
      final r = int.tryParse(k.split(':').last) ?? -1;
      if (r < 0 || r >= list.length) continue;
      final dep = NotificationService.stopDateTime(list[r].origin, now);
      if (dep == null || !dep.isAfter(now)) continue;
      return send(
        I18n.tr('notif_recovered_title', lang, {'line': list[r].name}),
        I18n.tr('notif_recovered_body', lang, {'time': time(list[r].origin), 'station': list[r].origin.name}),
      );
    }

    final oldRides = TripReminders.rides(old.trip);
    for (var r = 0; r < list.length; r++) {
      final from = oldRides[r].origin;
      final to = list[r].origin;
      final dep = NotificationService.stopDateTime(to, now);
      if (dep == null || !dep.isAfter(now) || dep.isAfter(now.add(const Duration(hours: 1)))) continue;
      if (!TripReminders.hasTrack(from) || !TripReminders.hasTrack(to) || from.track == to.track) continue;
      return send(
        I18n.tr('notif_track_title', lang, {'line': list[r].name, 'track': to.track}),
        I18n.tr('notif_track_body', lang, {'time': time(to), 'station': to.name}),
      );
    }

    // Later departures, once for every three minutes or more of difference.
    final delay = TripReminders.departureDelay(t.trip, now);
    final known = told.where((k) => k.startsWith('delay:')).map((k) => int.parse(k.substring(6))).lastOrNull;
    final before = known ?? 0;
    final dep = TripReminders.departure(t.trip, now);
    if (dep != null && dep.isAfter(now) && list.isNotEmpty && (delay - before).abs() >= 3) {
      told
        ..removeWhere((k) => k.startsWith('delay:'))
        ..add('delay:$delay');
      final leave = TripReminders.leaveAt(t.trip, t.prefs, now)!;
      final params = {
        'line': list.first.name,
        'min': '$delay',
        'time': time(list.first.origin),
        'leave': TripReminders.clock(leave),
      };
      return send(
        I18n.tr(delay > 0 ? 'notif_trip_delayed_title' : 'notif_on_time_title', lang, params),
        I18n.tr(leave.isAfter(now) ? 'notif_trip_delayed_leave_body' : 'notif_trip_delayed_body', lang, params),
      );
    }
    return t.copyWith(told: told);
  }
}
