import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../i18n/translations.dart';
import '../../services/notification_service.dart';
import '../../state/favorites_store.dart';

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          I18n.t(context, "settings_background_group"),
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
        ),
        const SizedBox(height: 8),
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              SwitchListTile(
                secondary: Icon(Icons.notification_important_outlined, color: theme.colorScheme.primary),
                title: Text(I18n.t(context, "settings_route_alerts")),
                subtitle: Text(
                  I18n.t(context, "settings_route_alerts_desc"),
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                isThreeLine: true,
                value: config.routeAlerts,
                onChanged: config.hasApiKey
                    ? (v) async {
                        if (v) await NotificationService().requestPermission();
                        config.setRouteAlerts(v);
                      }
                    : null,
              ),
              if (isAndroid) ...[
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.widgets_outlined, color: theme.colorScheme.primary),
                  title: Text(I18n.t(context, "settings_widget_station")),
                  subtitle: Text(
                    "${favorites.widgetStation?.name ?? I18n.t(context, "settings_widget_none")}\n"
                    "${I18n.t(context, "settings_widget_desc")}",
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  isThreeLine: true,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
