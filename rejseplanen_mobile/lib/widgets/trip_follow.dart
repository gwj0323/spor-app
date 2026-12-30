import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../i18n/translations.dart';
import '../models/station.dart';
import '../models/trip.dart';
import '../services/location_service.dart';
import '../services/trip_reminders.dart';
import '../state/trip_alerts_store.dart';
import 'notification_access.dart';
import 'trip_reminder_sheet.dart';

/// Turning on reminders for a trip: one tap, no questions, except for the
/// permissions Android wants the user to give.
class TripFollow {
  TripFollow._();

  static Future<void> start(
    BuildContext context, {
    required TripProposal trip,
    required Station origin,
    required Station destination,
  }) async {
    final alerts = context.read<TripAlertsStore>();
    final lang = context.read<AppConfig>().effectiveLanguage;
    final messenger = ScaffoldMessenger.of(context);
    void snack(String text, {SnackBarAction? action}) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), action: action, duration: const Duration(seconds: 4), persist: false),
      );

    if (TrackedTrip(trip, origin, destination).isOver(DateTime.now())) {
      return snack(I18n.tr('reminder_over_snack', lang));
    }
    if (!await NotificationAccess.ensure(context)) return;

    void confirm(TrackedTrip tracked) {
      final now = DateTime.now();
      final leave = TripReminders.leaveAt(tracked.trip, tracked.prefs, now);
      final departure = TripReminders.departure(tracked.trip, now);
      snack(
        leave != null && leave.isAfter(now)
            ? I18n.tr('reminder_set_leave_snack', lang, {'time': TripReminders.clock(leave)})
            : I18n.tr('reminder_set_snack', lang, {
                'time': departure == null ? trip.depTime : TripReminders.clock(departure),
              }),
        action: SnackBarAction(
          label: I18n.tr('reminder_adjust', lang),
          onPressed: () {
            if (context.mounted) TripReminderSheet.show(context, tracked.key);
          },
        ),
      );
    }

    // The bell answers at once. When the position is not known yet, the time
    // to leave is corrected as soon as it is.
    final locate = _walkCounts(trip, origin);
    final here = locate ? await LocationService.recentPosition() : null;
    final prefs = TripReminders.autoPrefs(trip, metresToStop: _metres(here, origin));
    final tracked = await alerts.follow(trip: trip, origin: origin, destination: destination, prefs: prefs, lang: lang);
    confirm(tracked);
    if (locate && here == null) {
      final better = await refine(alerts, tracked, lang, () async {
        final loc = await LocationService.getCurrentPosition(requestIfNotGranted: false);
        return loc.lat == null || loc.lon == null ? null : (lat: loc.lat!, lon: loc.lon!);
      });
      if (better != null) confirm(better);
    }
    if (context.mounted) await NotificationAccess.ensureExact(context, once: true);
  }

  /// Sets the time to leave of [tracked] by the walk from where [locate]
  /// finds the user, unless they changed or removed the reminder meanwhile.
  /// Returns the trip when that made a difference.
  @visibleForTesting
  static Future<TrackedTrip?> refine(
    TripAlertsStore alerts,
    TrackedTrip tracked,
    String lang,
    Future<({double lat, double lon})?> Function() locate,
  ) async {
    final metres = _metres(await locate(), tracked.origin);
    if (metres == null) return null;
    final current = alerts.byKey(tracked.key);
    if (current == null || !current.prefs.auto || current.prefs.walk != null) return null;
    final better = TripReminders.autoPrefs(current.trip, metresToStop: metres).copyWith(card: current.prefs.card);
    if (better == current.prefs) return null;
    await alerts.setPrefs(tracked.key, better, lang);
    return alerts.byKey(tracked.key);
  }

  /// Whether the walk from here matters: only for a trip that leaves soon, as
  /// later on the user may be somewhere else, and that does not start with a
  /// walk of its own.
  static bool _walkCounts(TripProposal trip, Station origin) {
    if (origin.lat == 0 && origin.lon == 0) return false;
    if (TripReminders.autoPrefs(trip).walk != null) return false;
    final now = DateTime.now();
    final departure = TripReminders.departure(trip, now);
    return departure != null && !departure.isAfter(now.add(const Duration(hours: 2)));
  }

  /// Straight-line distance to the first stop.
  static double? _metres(({double lat, double lon})? here, Station origin) =>
      here == null ? null : LocationService.metresBetween(here.lat, here.lon, origin.lat, origin.lon);
}
