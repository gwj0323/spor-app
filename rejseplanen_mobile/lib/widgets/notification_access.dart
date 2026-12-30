import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n/translations.dart';
import '../services/notification_service.dart';

/// Asks for what reminders need from the system: permission to notify, and
/// on Android 14+ also "Alarms & reminders", without which they come late.
class NotificationAccess {
  NotificationAccess._();

  static const String _exactAskedKey = 'spor_exact_alarm_asked';

  /// Whether notifications may be shown, asking for permission if needed. The
  /// system asks at most twice; after that only its settings can help.
  static Future<bool> ensure(BuildContext context) async {
    final notifications = NotificationService();
    if (await notifications.areNotificationsEnabled() || await notifications.requestPermission()) return true;
    final askAgain = await notifications.canAskAgain();
    if (!context.mounted) return false;
    if (askAgain) {
      // The user said no a moment ago: say what that means, without
      // putting another dialog in the way.
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(I18n.t(context, "reminder_off_title")), duration: const Duration(seconds: 4)),
        );
      return false;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(I18n.t(ctx, "reminder_perm_dialog_title")),
        content: Text(I18n.t(ctx, "reminder_perm_dialog_body")),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(I18n.t(ctx, "common_cancel"))),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              notifications.openSettings();
            },
            child: Text(I18n.t(ctx, "reminder_perm_open_settings")),
          ),
        ],
      ),
    );
    return false;
  }

  /// Explains the exact alarm permission and opens its page if the user
  /// wants to. With [once] only the first time; after that the reminder list
  /// keeps saying that reminders may be late. Returns whether alarms are
  /// exact now.
  static Future<bool> ensureExact(BuildContext context, {bool once = false}) async {
    final notifications = NotificationService();
    if (await notifications.canBeExact()) return true;
    final prefs = await SharedPreferences.getInstance();
    if (once && prefs.getBool(_exactAskedKey) == true) return false;
    await prefs.setBool(_exactAskedKey, true);
    if (!context.mounted) return false;
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(I18n.t(ctx, "reminder_exact_title")),
        content: Text(I18n.t(ctx, "reminder_exact_body")),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(I18n.t(ctx, "reminder_exact_later"))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(I18n.t(ctx, "reminder_exact_open"))),
        ],
      ),
    );
    if (open != true) return false;
    await notifications.requestExact();
    return notifications.canBeExact();
  }
}
