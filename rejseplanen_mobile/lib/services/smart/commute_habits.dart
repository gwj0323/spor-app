import '../../models/station.dart';
import 'smart_models.dart';

/// A route the user looks up at about the same time on several days.
class CommuteHabit {
  final Station origin;
  final Station dest;

  /// Usual time as minutes after midnight.
  final int minuteOfDay;

  /// True for Saturday and Sunday, false for Monday to Friday.
  final bool weekend;

  /// On how many different days it was seen.
  final int days;

  const CommuteHabit({
    required this.origin,
    required this.dest,
    required this.minuteOfDay,
    required this.weekend,
    required this.days,
  });

  /// The usual time on the day of [now].
  DateTime timeOn(DateTime now) => DateTime(now.year, now.month, now.day, minuteOfDay ~/ 60, minuteOfDay % 60);
}

/// Finds regular trips in the recorded searches. A trip counts as regular
/// once it was looked up on [minDays] different days in the last four weeks,
/// within [spreadMin] minutes of the same time and on the same kind of day.
List<CommuteHabit> findCommuteHabits(
  List<CommuteEvent> events,
  DateTime now, {
  int minDays = 3,
  int spreadMin = 60,
  int lookbackDays = 28,
}) {
  final since = now.subtract(Duration(days: lookbackDays)).millisecondsSinceEpoch;
  final groups = <String, List<CommuteEvent>>{};
  for (final e in events) {
    if (e.timestampMs < since || e.timestampMs > now.millisecondsSinceEpoch) continue;
    if (e.origin.id.isEmpty || e.dest.id.isEmpty) continue;
    groups.putIfAbsent('${e.origin.id}>${e.dest.id}|${e.weekday >= 6}', () => []).add(e);
  }

  int day(CommuteEvent e) {
    final t = DateTime.fromMillisecondsSinceEpoch(e.timestampMs);
    return t.year * 10000 + t.month * 100 + t.day;
  }

  int minute(CommuteEvent e) => (e.hourOfDay * 60).round();

  final habits = <CommuteHabit>[];
  for (final group in groups.values) {
    final rest = [...group]..sort((a, b) => minute(a).compareTo(minute(b)));
    // Take the busiest time first, then look for a second one: the same
    // route may be used both in the morning and in the evening.
    while (rest.isNotEmpty) {
      var best = const <CommuteEvent>[];
      var bestDays = 0;
      for (final centre in rest) {
        final near = rest.where((e) => (minute(e) - minute(centre)).abs() <= spreadMin).toList();
        final days = near.map(day).toSet().length;
        if (days > bestDays) {
          best = near;
          bestDays = days;
        }
      }
      if (bestDays < minDays) break;
      habits.add(
        CommuteHabit(
          origin: best.first.origin,
          dest: best.first.dest,
          minuteOfDay: minute(best[best.length ~/ 2]).clamp(0, 1439),
          weekend: best.first.weekday >= 6,
          days: bestDays,
        ),
      );
      rest.removeWhere(best.contains);
    }
  }
  habits.sort((a, b) => b.days.compareTo(a.days));
  return habits;
}

/// Habits whose usual time is near enough to check for problems now: from
/// [before] ahead of it until [after] past it.
List<CommuteHabit> habitsDue(
  List<CommuteHabit> habits,
  DateTime now, {
  Duration before = const Duration(minutes: 75),
  Duration after = const Duration(minutes: 15),
}) => [
  for (final h in habits)
    if (h.weekend == (now.weekday >= 6) &&
        !now.isBefore(h.timeOn(now).subtract(before)) &&
        !now.isAfter(h.timeOn(now).add(after)))
      h,
];
