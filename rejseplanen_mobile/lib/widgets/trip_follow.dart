import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../i18n/translations.dart';
import '../models/station.dart';
import '../models/trip.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/trip_reminders.dart';
import '../state/trip_alerts_store.dart';
import 'trip_reminder_sheet.dart';

/// Turning on reminders for a trip: one tap, no questions, except for the
/// permissions Android wants the user to give.
class TripFollow {
  TripFollow._();

  static const String _exactAskedKey = 'spor_exact_alarm_asked';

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
    final notifications = NotificationService();
    if (!await notifications.areNotificationsEnabled() && !await notifications.requestPermission()) {
      if (context.mounted) await _askInSettings(context);
      return;
    }

    final prefs = TripReminders.autoPrefs(trip, metresToStop: await _metresToStop(trip, origin));
    final tracked = await alerts.follow(trip: trip, origin: origin, destination: destination, prefs: prefs, lang: lang);
    final now = DateTime.now();
    final leave = TripReminders.leaveAt(trip, prefs, now);
    final departure = TripReminders.departure(trip, now);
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
    if (context.mounted) await _askForExact(context);
  }

  /// Straight-line distance to the first stop. Only for a trip that leaves
  /// soon: later on the user may be somewhere else. Never asks for the
  /// location permission, and does not keep the user waiting.
  static Future<double?> _metresToStop(TripProposal trip, Station origin) async {
    if (origin.lat == 0 && origin.lon == 0) return null;
    final now = DateTime.now();
    final departure = TripReminders.departure(trip, now);
    if (departure == null || departure.isAfter(now.add(const Duration(hours: 2)))) return null;
    try {
      final here = await LocationService.getCurrentPosition(
        requestIfNotGranted: false,
      ).timeout(const Duration(seconds: 3));
      if (here.lat == null || here.lon == null) return null;
      return Geolocator.distanceBetween(here.lat!, here.lon!, origin.lat, origin.lon);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _askInSettings(BuildContext context) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(I18n.t(ctx, "reminder_perm_dialog_title")),
      content: Text(I18n.t(ctx, "reminder_perm_dialog_body")),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(I18n.t(ctx, "common_cancel"))),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            Geolocator.openAppSettings();
          },
          child: Text(I18n.t(ctx, "reminder_perm_open_settings")),
        ),
      ],
    ),
  );

  /// Explains the exact alarm permission once; after that the reminder list
  /// keeps saying that reminders may be late.
  static Future<void> _askForExact(BuildContext context) async {
    if (await NotificationService().canBeExact()) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_exactAskedKey) == true) return;
    await prefs.setBool(_exactAskedKey, true);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(I18n.t(ctx, "reminder_exact_title")),
        content: Text(I18n.t(ctx, "reminder_exact_body")),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(I18n.t(ctx, "reminder_exact_later"))),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              NotificationService().requestExact();
            },
            child: Text(I18n.t(ctx, "reminder_exact_open")),
          ),
        ],
      ),
    );
  }
}
