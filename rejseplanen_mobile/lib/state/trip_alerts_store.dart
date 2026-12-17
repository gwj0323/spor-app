import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n/translations.dart';
import '../models/station.dart';
import '../models/trip.dart';
import '../services/notification_service.dart';
import '../services/trip_reminders.dart';

export '../services/trip_reminders.dart' show ReminderPrefs;

/// A trip the user asked to be reminded about or to follow live.
class TrackedTrip {
  final TripProposal trip;
  final Station origin;
  final Station destination;
  final ReminderPrefs prefs;
  const TrackedTrip(this.trip, this.origin, this.destination, [this.prefs = const ReminderPrefs()]);

  Map<String, dynamic> toJson() => {
    'trip': trip.toJson(),
    'origin': origin.toJson(),
    'dest': destination.toJson(),
    'prefs': prefs.toJson(),
  };

  static TrackedTrip? fromJson(dynamic json) {
    if (json is! Map) return null;
    try {
      return TrackedTrip(
        TripProposal.fromJson(Map<String, dynamic>.from(json['trip'] as Map)),
        Station.fromJson(Map<String, dynamic>.from(json['origin'] as Map)),
        Station.fromJson(Map<String, dynamic>.from(json['dest'] as Map)),
        ReminderPrefs.fromJson(json['prefs']),
      );
    } catch (_) {
      return null;
    }
  }

  /// Expected end of the trip, or null if it cannot be determined.
  DateTime? arrival(DateTime now) =>
      trip.legs.isEmpty ? null : NotificationService.stopDateTime(trip.legs.last.destination, now);

  bool isOver(DateTime now) {
    final end = arrival(now);
    return end != null && now.isAfter(end.add(NotificationService.ongoingGrace));
  }
}

/// Trip reminders and the live trip card. Both are persisted, so the app
/// still knows about them after a restart and can clean up finished trips.
class TripAlertsStore extends ChangeNotifier {
  static const String storageKey = 'spor_trip_alerts_v1';

  final NotificationService _notifications;
  final DateTime Function() _now;

  TripAlertsStore({NotificationService? notifications, DateTime Function()? now})
    : _notifications = notifications ?? NotificationService(),
      _now = now ?? DateTime.now;

  final Map<String, TrackedTrip> _reminders = {};
  TrackedTrip? _ongoing;

  /// Trips with reminders, the soonest first.
  List<TrackedTrip> get trackedTrips {
    final now = _now();
    final list = _reminders.values.where((t) => !t.isOver(now)).toList();
    DateTime start(TrackedTrip t) =>
        (t.trip.legs.isEmpty ? null : NotificationService.stopDateTime(t.trip.legs.first.origin, now)) ?? now;
    list.sort((a, b) => start(a).compareTo(start(b)));
    return list;
  }

  bool isTripReminderActive(String tripIdx) => _reminders.containsKey(tripIdx);

  /// The reminders chosen for [tripIdx], or null when none are set.
  ReminderPrefs? reminderPrefs(String tripIdx) => _reminders[tripIdx]?.prefs;
  bool isOngoingTripActive(String tripIdx) => _ongoing?.trip.idx == tripIdx;
  bool get hasActiveOngoingTrip => _ongoing != null;
  TripProposal? get activeOngoingTrip => _ongoing?.trip;
  Station? get activeOngoingOrigin => _ongoing?.origin;
  Station? get activeOngoingDest => _ongoing?.destination;

  /// Loads saved alerts, drops trips that are over and restores the live
  /// card of a trip still in progress (its scheduled updates survive app
  /// restarts on their own, but not a reboot without exact alarms).
  Future<void> load({String? lang}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw != null) {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        for (final r in (data['reminders'] as List? ?? const [])) {
          final t = TrackedTrip.fromJson(r);
          if (t != null) _reminders[t.trip.idx] = t;
        }
        _ongoing = TrackedTrip.fromJson(data['ongoing']);
      }
    } catch (e) {
      debugPrint('[TripAlertsStore] load failed: $e');
    }
    final changed = _dropFinished();
    if (_ongoing != null && lang != null) {
      await _notifications.startOngoingTrip(
        trip: _ongoing!.trip,
        origin: _ongoing!.origin,
        destination: _ongoing!.destination,
        lang: lang,
      );
    }
    if (changed) await _save();
    notifyListeners();
  }

  bool _dropFinished() {
    final now = _now();
    final before = _reminders.length;
    _reminders.removeWhere((_, t) => t.isOver(now));
    var changed = before != _reminders.length;
    if (_ongoing != null && _ongoing!.isOver(now)) {
      _ongoing = null;
      changed = true;
      _notifications.stopOngoingTrip();
    }
    return changed;
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode({'reminders': _reminders.values.map((t) => t.toJson()).toList(), 'ongoing': _ongoing?.toJson()}),
      );
    } catch (e) {
      debugPrint('[TripAlertsStore] save failed: $e');
    }
  }

  /// Sets the reminders of [trip] to [prefs], replacing what an earlier
  /// save scheduled, and starts or stops the live card. Returns false when
  /// the live card was asked for but the trip is already over.
  Future<bool> setReminders({
    required TripProposal trip,
    required Station origin,
    required Station destination,
    required ReminderPrefs prefs,
    required String lang,
  }) async {
    if (!prefs.any) {
      await cancelReminders(trip, origin: origin, destination: destination);
      return true;
    }
    final previous = _reminders[trip.idx];
    if (previous != null) {
      await _notifications.cancelTripReminders(previous.trip, origin: origin, destination: destination);
    }
    await _schedule(trip, origin, destination, prefs, lang);
    _reminders[trip.idx] = TrackedTrip(trip, origin, destination, prefs);

    var liveOk = true;
    if (prefs.live) {
      liveOk = await _startLive(trip, origin, destination, lang);
    } else if (isOngoingTripActive(trip.idx)) {
      await _notifications.stopOngoingTrip();
      _ongoing = null;
    }
    _dropFinished();
    notifyListeners();
    await _save();
    return liveOk;
  }

  Future<void> _schedule(TripProposal trip, Station origin, Station destination, ReminderPrefs prefs, String lang) {
    final plan = TripReminders.plan(
      trip: trip,
      origin: origin,
      destination: destination,
      prefs: prefs,
      now: _now(),
      lang: lang,
    );
    return _notifications.scheduleReminders(plan, lang: lang);
  }

  /// Only one trip has a live card; starting one turns off another's.
  Future<bool> _startLive(TripProposal trip, Station origin, Station destination, String lang) async {
    final other = _ongoing == null || _ongoing!.trip.idx == trip.idx ? null : _reminders[_ongoing!.trip.idx];
    if (other != null) {
      _reminders[other.trip.idx] = TrackedTrip(
        other.trip,
        other.origin,
        other.destination,
        other.prefs.copyWith(live: false),
      );
    }
    final started = await _notifications.startOngoingTrip(
      trip: trip,
      origin: origin,
      destination: destination,
      lang: lang,
    );
    _ongoing = started ? TrackedTrip(trip, origin, destination) : null;
    return started;
  }

  /// Looks up the latest times of trips that start within the next three
  /// hours or are under way, and moves their reminders and live card when a
  /// ride is late or cancelled. [search] returns fresh results for a trip's
  /// route, or null when they cannot be fetched. Tells the user once about a
  /// new cancellation or a delay that changed by 3 minutes or more.
  /// Returns how many trips changed.
  Future<int> refresh(Future<List<TripProposal>?> Function(TrackedTrip tracked) search, String lang) async {
    final now = _now();
    var changed = 0;
    for (final tracked in trackedTrips) {
      final start = tracked.trip.legs.isEmpty
          ? null
          : NotificationService.stopDateTime(tracked.trip.legs.first.origin, now);
      if (start == null || start.isAfter(now.add(const Duration(hours: 3)))) continue;
      final results = await search(tracked);
      if (results == null) continue;
      final found = TripReminders.match(tracked.trip, results);
      if (found == null) continue;
      final fresh = TripProposal(
        idx: tracked.trip.idx,
        durationMin: found.durationMin,
        depTime: found.depTime,
        arrTime: found.arrTime,
        changes: found.changes,
        legs: found.legs,
      );
      if (jsonEncode(fresh.toJson()) == jsonEncode(tracked.trip.toJson())) continue;
      changed++;

      final oldDelay = TripReminders.departureDelay(tracked.trip, now);
      final newDelay = TripReminders.departureDelay(fresh, now);
      final newlyCancelled = fresh.hasCancelledLeg && !tracked.trip.hasCancelledLeg;

      await _notifications.cancelTripReminders(tracked.trip, origin: tracked.origin, destination: tracked.destination);
      _reminders[fresh.idx] = TrackedTrip(fresh, tracked.origin, tracked.destination, tracked.prefs);
      if (!fresh.hasCancelledLeg) {
        await _schedule(fresh, tracked.origin, tracked.destination, tracked.prefs, lang);
      }
      if (isOngoingTripActive(fresh.idx)) {
        await _startLive(fresh, tracked.origin, tracked.destination, lang);
      }

      if (newlyCancelled) {
        final leg = fresh.legs.firstWhere((l) => l.cancelled);
        await _notifications.showInstantNotification(
          id: 6000 + NotificationService.stableHash(fresh.idx) % 1000,
          title: I18n.tr('notif_trip_cancelled_title', lang),
          body: I18n.tr('notif_trip_cancelled_body', lang, {'line': leg.name}),
        );
      } else if ((newDelay - oldDelay).abs() >= 3 && start.isAfter(now)) {
        final ride = fresh.legs.firstWhere((l) => !l.isWalk, orElse: () => fresh.legs.first);
        await _notifications.showInstantNotification(
          id: 6000 + NotificationService.stableHash(fresh.idx) % 1000,
          title: I18n.tr('notif_trip_delayed_title', lang, {'line': ride.name}),
          body: I18n.tr('notif_trip_delayed_body', lang, {
            'line': ride.name,
            'time': ride.origin.rtTime.isNotEmpty ? ride.origin.rtTime : ride.origin.time,
            'min': '$newDelay',
          }),
        );
      }
    }
    if (changed > 0) {
      notifyListeners();
      await _save();
    }
    return changed;
  }

  Future<void> cancelReminders(TripProposal trip, {Station? origin, Station? destination}) async {
    await _notifications.cancelTripReminders(trip, origin: origin, destination: destination);
    _reminders.remove(trip.idx);
    if (isOngoingTripActive(trip.idx)) {
      await stopOngoingTrip(save: false);
    }
    notifyListeners();
    await _save();
  }

  /// Removes the live card, and turns it off in the trip's reminders.
  Future<void> stopOngoingTrip({bool save = true}) async {
    await _notifications.stopOngoingTrip();
    if (_ongoing == null) return;
    final tracked = _reminders[_ongoing!.trip.idx];
    if (tracked != null && tracked.prefs.live) {
      _reminders[tracked.trip.idx] = TrackedTrip(
        tracked.trip,
        tracked.origin,
        tracked.destination,
        tracked.prefs.copyWith(live: false),
      );
    }
    _ongoing = null;
    notifyListeners();
    if (save) await _save();
  }
}
