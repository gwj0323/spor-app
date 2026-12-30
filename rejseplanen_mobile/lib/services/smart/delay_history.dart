import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/departure.dart';
import '../../models/trip.dart';
import '../api/hafas_parser.dart';

/// How late one departure turned out to be.
class DelaySample {
  final String line;
  final String stop;

  /// Planned departure.
  final DateTime planned;
  final int delayMin;

  const DelaySample(this.line, this.stop, this.planned, this.delayMin);

  String get key => '$line|$stop|${planned.millisecondsSinceEpoch ~/ 60000}';

  List<Object> toJson() => [line, stop, planned.millisecondsSinceEpoch ~/ 60000, delayMin];

  static DelaySample? fromJson(dynamic j) {
    if (j is! List || j.length != 4 || j[2] is! int || j[3] is! int) return null;
    return DelaySample('${j[0]}', '${j[1]}', DateTime.fromMillisecondsSinceEpoch((j[2] as int) * 60000), j[3] as int);
  }
}

/// What past departures say about a line at this stop and time of day.
class UsualDelay {
  /// Median delay in minutes.
  final int median;

  /// Departures seen, and how many of them were [DelayHistory.lateFrom]+ late.
  final int seen;
  final int late;

  const UsualDelay({required this.median, required this.seen, required this.late});

  /// Late often enough to be worth telling.
  bool get isOftenLate => median >= DelayHistory.lateFrom || late * 2 >= seen;
}

/// Remembers, on this device only, how late departures were that the app
/// loaded anyway. It never calls the API by itself.
class DelayHistory {
  static const String storageKey = 'spor_delay_history_v1';
  static const int maxSamples = 2000;
  static const int maxAgeDays = 60;
  static const int lateFrom = 3;

  /// Below this many different days there is no answer.
  static const int minDays = 5;

  /// Shared by the API client that fills it and the screens that read it.
  static final DelayHistory shared = DelayHistory();

  final Map<String, DelaySample> _samples = {};
  Future<void>? _loading;
  Future<void> _saving = Future.value();

  int get length => _samples.length;

  Future<void> load() => _loading ??= _read();

  Future<void> _read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _merge(prefs.getString(storageKey));
    } catch (e) {
      debugPrint('[DelayHistory] load failed: $e');
    }
  }

  void _merge(String? raw) {
    if (raw == null) return;
    for (final j in jsonDecode(raw) as List) {
      final s = DelaySample.fromJson(j);
      if (s != null) _samples.putIfAbsent(s.key, () => s);
    }
  }

  /// Only a prognosis from about the time of departure says how late it
  /// really was; earlier ones still change.
  static bool _isSettled(DateTime planned, int delay, DateTime now) {
    final actual = planned.add(Duration(minutes: delay));
    return actual.isBefore(now.add(const Duration(minutes: 5))) &&
        actual.isAfter(now.subtract(const Duration(hours: 1)));
  }

  bool _add(String line, String stop, String date, String time, int delay, DateTime now) {
    final planned = HafasParser.dateTimeOf(date, time);
    if (line.isEmpty || stop.isEmpty || planned == null || !_isSettled(planned, delay, now)) return false;
    final s = DelaySample(line, stop, planned, delay);
    if (_samples[s.key]?.delayMin == delay) return false;
    _samples[s.key] = s;
    return true;
  }

  Future<void> recordBoard(List<Departure> rows, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    var changed = false;
    for (final d in rows) {
      if (!d.hasRealtime || d.isCancelled) continue;
      if (_add(d.name, d.stop, d.date, d.time, d.delay, at)) changed = true;
    }
    if (changed) await _save(at);
  }

  Future<void> recordTrips(List<TripProposal> trips, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    var changed = false;
    for (final leg in trips.expand((t) => t.legs)) {
      final o = leg.origin;
      if (leg.isWalk || leg.cancelled || !o.hasRealtime) continue;
      final delay = HafasParser.delayMinutes(time: o.time, date: o.date, rtTime: o.rtTime, rtDate: o.rtDate);
      if (_add(leg.name, o.name, o.date, o.time, delay, at)) changed = true;
    }
    if (changed) await _save(at);
  }

  Future<void> _save(DateTime now) => _saving = _saving.then((_) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // The background task may have added samples in the meantime.
      await prefs.reload();
      _merge(prefs.getString(storageKey));
      final oldest = now.subtract(const Duration(days: maxAgeDays));
      _samples.removeWhere((_, s) => s.planned.isBefore(oldest));
      if (_samples.length > maxSamples) {
        final byAge = _samples.values.toList()..sort((a, b) => a.planned.compareTo(b.planned));
        for (final s in byAge.take(_samples.length - maxSamples)) {
          _samples.remove(s.key);
        }
      }
      await prefs.setString(storageKey, jsonEncode([for (final s in _samples.values) s.toJson()]));
    } catch (e) {
      debugPrint('[DelayHistory] save failed: $e');
    }
  });

  /// Past delays of [line] at [stop] within 45 minutes of this time of day,
  /// on the same kind of day. Null until enough different days were seen.
  UsualDelay? usual(String line, String stop, DateTime planned) {
    final target = planned.hour * 60 + planned.minute;
    final delays = <int>[];
    final days = <int>{};
    for (final s in _samples.values) {
      if (s.line != line || s.stop != stop) continue;
      if ((s.planned.weekday >= 6) != (planned.weekday >= 6)) continue;
      if (!s.planned.isBefore(planned)) continue;
      final diff = (s.planned.hour * 60 + s.planned.minute - target).abs();
      if ((diff > 720 ? 1440 - diff : diff) > 45) continue;
      delays.add(s.delayMin);
      days.add(s.planned.year * 10000 + s.planned.month * 100 + s.planned.day);
    }
    if (days.length < minDays) return null;
    delays.sort();
    return UsualDelay(
      median: delays[delays.length ~/ 2],
      seen: delays.length,
      late: delays.where((d) => d >= lateFrom).length,
    );
  }

  Future<void> clear() async {
    _samples.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
  }
}
