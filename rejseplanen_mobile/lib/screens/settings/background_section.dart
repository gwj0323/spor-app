import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../i18n/translations.dart';
import '../../services/notification_service.dart';
import '../../state/favorites_store.dart';
import '../../widgets/ios.dart';
import '../../widgets/notification_access.dart';

/// Settings group for background work: saved-route alerts and the widget.
class BackgroundSection extends StatelessWidget {
  const BackgroundSection({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final config = context.watch<AppConfig>();
    final favorites = context.watch<FavoritesStore>();
    final muted = theme.colorScheme.onSurfaceVariant;
    final isAndroid = !kIsWeb && Platform.isAndroid;

    return SettingsGroup(
      header: I18n.t(context, "settings_background_group"),
      footer: [
        I18n.t(context, "settings_route_alerts_desc"),
        if (isAndroid) I18n.t(context, "settings_widget_desc"),
      ].join("\n\n"),
      children: [
        SwitchRow(
          title: I18n.t(context, "settings_route_alerts"),
          value: config.routeAlerts,
          onChanged: config.hasApiKey
              ? (v) async {
                  config.setRouteAlerts(v);
                  if (v) await NotificationAccess.ensure(context);
                }
              : null,
        ),
        GroupedRow(
          title: Text(I18n.t(context, "reminder_test_btn"), style: TextStyle(color: theme.colorScheme.primary)),
          onTap: () => _sendTest(context),
        ),
        if (isAndroid)
          GroupedRow(
            title: Text(I18n.t(context, "settings_widget_station")),
            trailing: Text(
              favorites.widgetStation?.name ?? I18n.t(context, "settings_widget_none"),
              style: theme.textTheme.bodyLarge?.copyWith(color: muted),
            ),
          ),
      ],
    );
  }

  Future<void> _sendTest(BuildContext context) async {
    final notifications = NotificationService();
    final title = I18n.t(context, "reminder_test_title");
    final body = I18n.t(context, "reminder_test_body");
    final sent = I18n.t(context, "reminder_test_scheduled");
    final late = I18n.t(context, "reminder_test_late");
    final messenger = ScaffoldMessenger.of(context);
    if (!await NotificationAccess.ensure(context) || !context.mounted) return;
    // Without exact alarms the test would come late and look like a fault.
    final exact = await NotificationAccess.ensureExact(context);
    await notifications.scheduleTest(title, body, const Duration(minutes: 1));
    messenger.showSnackBar(SnackBar(content: Text(exact ? sent : late), duration: const Duration(seconds: 4)));
  }
}
