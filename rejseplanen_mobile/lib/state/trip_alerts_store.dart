import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/station.dart';
import '../models/trip.dart';
import '../services/notification_service.dart';

/// Which reminders the user chose for a trip, so the sheet can show them
/// again when it is reopened.
class ReminderPrefs {
  final bool departure;
  final int departureMinutes;
  final bool transfer;
  final bool arrival;
  final int arrivalMinutes;

  const ReminderPrefs({
    this.departure = true,
    this.departureMinutes = 10,
    this.transfer = true,
    this.arrival = true,
    this.arrivalMinutes = 5,
  });

  bool get any => departure || transfer || arrival;

  Map<String, dynamic> toJson() => {
    'dep': departure,
    'depMin': departureMinutes,
    'transfer': transfer,
    'arr': arrival,
    'arrMin': arrivalMinutes,
  };

  static ReminderPrefs fromJson(dynamic json) {
    if (json is! Map) return const ReminderPrefs();
    return ReminderPrefs(
      departure: json['dep'] as bool? ?? true,
      departureMinutes: (json['depMin'] as num?)?.toInt() ?? 10,
      transfer: json['transfer'] as bool? ?? true,
      arrival: json['arr'] as bool? ?? true,
      arrivalMinutes: (json['arrMin'] as num?)?.toInt() ?? 5,
    );
  }
}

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

  Future<void> enableReminders({
    required TripProposal trip,
    required Station origin,
    required Station destination,
    required String lang,
    bool departure = true,
    int departureAdvanceMinutes = 10,
    bool transfer = true,
    bool arrival = true,
    int arrivalAdvanceMinutes = 5,
  }) async {
    // Clear what an earlier save scheduled, so a reminder switched off since
    // then does not still fire.
    if (_reminders.containsKey(trip.idx)) {
      await _notifications.cancelTripReminders(trip, origin: origin, destination: destination);
    }
    await _notifications.scheduleTripReminders(
      trip: trip,
      origin: origin,
      destination: destination,
      enableDeparture: departure,
      depAdvanceMinutes: departureAdvanceMinutes,
      enableTransfer: transfer,
      enableArrival: arrival,
      arrAdvanceMinutes: arrivalAdvanceMinutes,
      lang: lang,
    );
    _reminders[trip.idx] = TrackedTrip(
      trip,
      origin,
      destination,
      ReminderPrefs(
        departure: departure,
        departureMinutes: departureAdvanceMinutes,
        transfer: transfer,
        arrival: arrival,
        arrivalMinutes: arrivalAdvanceMinutes,
      ),
    );
    _dropFinished();
    notifyListeners();
    await _save();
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

  /// Starts the live trip card. Returns false when the trip is already over.
  Future<bool> startOngoingTrip(TripProposal trip, Station origin, Station destination, String lang) async {
    final started = await _notifications.startOngoingTrip(
      trip: trip,
      origin: origin,
      destination: destination,
      lang: lang,
    );
    if (!started) return false;
    _ongoing = TrackedTrip(trip, origin, destination);
    notifyListeners();
    await _save();
    return true;
  }

  Future<void> stopOngoingTrip({bool save = true}) async {
    await _notifications.stopOngoingTrip();
    if (_ongoing == null) return;
    _ongoing = null;
    notifyListeners();
    if (save) await _save();
  }
}
