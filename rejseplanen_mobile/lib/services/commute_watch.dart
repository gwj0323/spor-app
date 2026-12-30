import 'package:shared_preferences/shared_preferences.dart';

import '../i18n/translations.dart';
import '../models/trip.dart';
import '../state/trip_alerts_store.dart';
import 'api_client.dart';
import 'notification_service.dart';
import 'route_alerts.dart';
import 'smart/commute_habits.dart';
import 'smart_transit_service.dart';

/// Watches the trips the user regularly makes, learned from their searches,
/// and speaks up only when one is cancelled or badly late. There is nothing
/// to set up: without a regular trip it does nothing and calls no API.
class CommuteWatch {
  /// Smaller delays are not worth a notification nobody asked for.
  static const int minDelay = 10;
  static const String _sentKey = 'spor_commute_alerts_sent';

  final RejseplanenApiClient client;
  final NotificationService notifications;

  CommuteWatch({required this.client, required this.notifications});

  /// Checks the regular trips due around [now]; returns how many
  /// notifications were sent.
  Future<int> run(DateTime now, String lang) async {
    final prefs = await SharedPreferences.getInstance();
    final habits = SmartTransitService();
    await habits.loadFromPrefs(prefs);
    final due = habitsDue(findCommuteHabits(habits.commuteEvents, now), now).take(2).toList();
    if (due.isEmpty) return 0;

    final sent = prefs.getStringList(_sentKey) ?? <String>[];
    var count = 0;
    for (final habit in due) {
      // From shortly before the usual time, or from now once that has passed.
      final usual = habit.timeOn(now);
      var from = usual.subtract(const Duration(minutes: 10));
      if (from.isBefore(now)) from = now;
      String two(int n) => n.toString().padLeft(2, '0');
      final res = await client.getTrips(
        habit.origin.id,
        habit.dest.id,
        dateStr: '${from.year}-${two(from.month)}-${two(from.day)}',
        timeStr: '${two(from.hour)}:${two(from.minute)}',
      );
      if (res.hasFailure || res.isMock) continue;

      final issue = findCommuteIssue(res.data, now, until: usual.add(const Duration(minutes: 30)));
      if (issue == null) continue;
      // Trips with a reminder tell about their own problems.
      final alerts = TripAlertsStore();
      await alerts.load();
      if (alerts.tracked(issue.trip) != null) continue;

      final key =
          '${habit.origin.id}>${habit.dest.id}|${issue.kind.name}|${issue.line}|${issue.date}|${issue.plannedTime}';
      if (sent.contains(key)) continue;
      final (title, body) = alertText(issue, bestAlternative(res.data, issue.trip, now), habit.dest.name, lang);
      await notifications.init(lang: lang);
      await notifications.showInstantNotification(
        id: 7000 + NotificationService.stableHash(key) % 1000,
        title: title,
        body: body,
      );
      sent.add(key);
      count++;
    }
    if (count > 0) await prefs.setStringList(_sentKey, sent.length > 50 ? sent.sublist(sent.length - 50) : sent);
    return count;
  }

  static (String, String) alertText(RouteIssue issue, TripProposal? instead, String dest, String lang) {
    final ride = instead?.legs.where((l) => !l.isWalk).firstOrNull;
    final params = {
      'dest': dest,
      'line': issue.line,
      'time': issue.plannedTime,
      'min': '${issue.delayMin}',
      if (ride != null) 'altTime': ride.origin.rtTime.isNotEmpty ? ride.origin.rtTime : ride.origin.time,
      if (ride != null) 'altLine': ride.name,
      if (instead != null) 'altArr': _arrival(instead),
    };
    final title = issue.kind == RouteIssueKind.cancelled ? 'commute_cancelled_title' : 'commute_delayed_title';
    return (
      I18n.tr(title, lang, params),
      I18n.tr(ride != null ? 'commute_alert_instead' : 'commute_alert_no_instead', lang, params),
    );
  }

  static String _arrival(TripProposal t) {
    final d = t.legs.last.destination;
    return d.rtTime.isNotEmpty ? d.rtTime : d.time;
  }
}

/// The first cancelled or badly late trip leaving between [now] and [until].
RouteIssue? findCommuteIssue(List<TripProposal> trips, DateTime now, {required DateTime until}) =>
    findRouteIssue(trips, now, window: until.difference(now), minDelay: CommuteWatch.minDelay);

/// The trip that arrives first instead of [affected] and can still be
/// caught; null when staying with a late [affected] is just as fast.
TripProposal? bestAlternative(List<TripProposal> trips, TripProposal affected, DateTime now) {
  DateTime? arrival(TripProposal t) =>
      t.legs.isEmpty ? null : NotificationService.stopDateTime(t.legs.last.destination, now);

  TripProposal? best;
  DateTime? bestArr = affected.hasCancelledLeg ? null : arrival(affected);
  for (final t in trips) {
    if (identical(t, affected) || t.hasCancelledLeg) continue;
    if (!t.legs.any((l) => !l.isWalk)) continue;
    final dep = NotificationService.stopDateTime(t.legs.first.origin, now);
    final arr = arrival(t);
    if (dep == null || arr == null || dep.isBefore(now)) continue;
    if (bestArr == null || arr.isBefore(bestArr)) {
      best = t;
      bestArr = arr;
    }
  }
  return best;
}
