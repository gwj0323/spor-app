import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../i18n/translations.dart';
import '../../services/notification_service.dart';
import '../../state/favorites_store.dart';
import '../../widgets/ios.dart';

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
          subtitle: I18n.t(context, "settings_route_alerts_short"),
          value: config.routeAlerts,
          onChanged: config.hasApiKey
              ? (v) async {
                  if (v) await NotificationService().requestPermission();
                  config.setRouteAlerts(v);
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
    final sent = I18n.t(context, "reminder_test_sent");
    final denied = I18n.t(context, "reminder_perm_banner_title");
    final messenger = ScaffoldMessenger.of(context);
    var granted = await notifications.areNotificationsEnabled();
    if (!granted) granted = await notifications.requestPermission();
    if (granted) await notifications.showInstantNotification(id: 999, title: title, body: body);
    messenger.showSnackBar(SnackBar(content: Text(granted ? sent : denied), duration: const Duration(seconds: 2)));
  }
}
