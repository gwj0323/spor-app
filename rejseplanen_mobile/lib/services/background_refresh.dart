import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart' show NotificationResponse;
import 'package:material_ui/material_ui.dart' show WidgetsFlutterBinding;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../config/app_config.dart';
import '../i18n/translations.dart';
import '../models/station.dart';
import '../state/favorites_store.dart';
import 'api_client.dart';
import 'home_widget_service.dart';
import 'notification_service.dart';
import 'route_alerts.dart';
import 'trip_updates.dart';
import '../state/trip_alerts_store.dart';
import 'commute_watch.dart';
import 'smart/delay_history.dart';

/// Entry point the OS calls for background work. Must be top level.
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      await BackgroundRefresh.run();
    } catch (e) {
      debugPrint('[BackgroundRefresh] failed: $e');
    }
    // Always report success: a retry would only spend more API quota.
    return true;
  });
}

/// Runs shortly before the user has to leave, board or get off.
@pragma('vm:entry-point')
Future<void> tripCheckAlarm() async {
  try {
    await BackgroundRefresh.checkTrips();
  } catch (e) {
    debugPrint('[BackgroundRefresh] trip check failed: $e');
  }
}

/// A button on a notification that does not open the app: closing the card.
@pragma('vm:entry-point')
Future<void> onBackgroundNotificationAction(NotificationResponse response) async {
  final tap = NotificationTap.from(response);
  if (tap == null || tap.action != NotificationService.hideCardAction) return;
  WidgetsFlutterBinding.ensureInitialized();
  final config = AppConfig();
  await config.loadSettings();
  final alerts = TripAlertsStore(onNextCheck: BackgroundRefresh.scheduleTripCheck);
  await alerts.load();
  await alerts.hideCard(tap.tripKey, config.effectiveLanguage);
}

/// Periodic background work, about every 30 minutes (Android) or when iOS
/// allows: refresh the home-screen widget, keep trip reminders in step with
/// delays, and check saved routes for cancellations and big delays. Calls
/// no API when none of these is in use.
class BackgroundRefresh {
  /// Also listed under BGTaskSchedulerPermittedIdentifiers in ios/Runner/Info.plist.
  static const String taskId = 'com.spor.mobile.refresh';
  static const String _sentKey = 'spor_route_alerts_sent';

  /// No alerts at night.
  static const int quietFrom = 23;
  static const int quietUntil = 5;

  static bool _initialized = false;

  /// Registers the periodic task. Safe to call on every start.
  static Future<void> schedule() async {
    if (kIsWeb) return;
    try {
      if (!_initialized) {
        await Workmanager().initialize(backgroundDispatcher);
        _initialized = true;
      }
      await Workmanager().registerPeriodicTask(
        taskId,
        taskId,
        frequency: const Duration(minutes: 30),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
    } catch (e) {
      debugPrint('[BackgroundRefresh] schedule failed: $e');
    }
  }

  static Future<void> run() async {
    WidgetsFlutterBinding.ensureInitialized();
    final config = AppConfig();
    final favorites = FavoritesStore();
    await config.loadSettings();
    await favorites.load();
    // Demo data must never reach a widget or a notification.
    if (!config.hasApiKey) return;

    await DelayHistory.shared.load();
    final client = RejseplanenApiClient(config, delays: DelayHistory.shared);
    final lang = config.effectiveLanguage;

    final station = favorites.widgetStation;
    if (station != null && await HomeWidgetService.hasWidgets()) {
      final res = await client.getDepartureBoard(station.id);
      if (!res.hasFailure) await HomeWidgetService.update(station, res.data, lang);
    }

    await _refreshTrips(client, lang);

    final hour = DateTime.now().hour;
    final quiet = hour >= quietFrom || hour < quietUntil;
    if (config.routeAlerts && !quiet) {
      await checkRoutes(client, alertRoutes(favorites), lang);
    }

    // Regular trips are only looked at around their usual time.
    await CommuteWatch(client: client, notifications: NotificationService()).run(DateTime.now(), lang);
  }

  /// Looks up fresh times for the trips with reminders.
  static Future<void> checkTrips() async {
    WidgetsFlutterBinding.ensureInitialized();
    final config = AppConfig();
    await config.loadSettings();
    if (!config.hasApiKey) return;
    await _refreshTrips(RejseplanenApiClient(config), config.effectiveLanguage);
  }

  static Future<void> _refreshTrips(RejseplanenApiClient client, String lang) async {
    final alerts = TripAlertsStore(onNextCheck: scheduleTripCheck);
    await alerts.load();
    if (alerts.trackedTrips.isEmpty) return;
    await NotificationService().init(lang: lang);
    await alerts.refresh(LiveTripUpdates(client), lang, minGap: const Duration(minutes: 1));
  }

  static const int _tripCheckId = 4242;

  /// Sets the alarm for the next trip check; each check sets the one after.
  /// Android only: elsewhere the periodic task has to do.
  static Future<void> scheduleTripCheck(DateTime? at) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await AndroidAlarmManager.initialize();
      if (at == null) {
        await AndroidAlarmManager.cancel(_tripCheckId);
        return;
      }
      final exact = await NotificationService().canBeExact();
      await AndroidAlarmManager.oneShotAt(
        at,
        _tripCheckId,
        tripCheckAlarm,
        exact: exact,
        allowWhileIdle: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
    } catch (e) {
      debugPrint('[BackgroundRefresh] trip check not scheduled: $e');
    }
  }

  /// Saved routes plus home ⇄ work, at most four to limit API calls.
  static List<(Station, Station)> alertRoutes(FavoritesStore favorites) {
    final routes = <(Station, Station)>[];
    final home = favorites.home;
    final work = favorites.work;
    if (home != null && work != null) {
      routes.add((home, work));
      routes.add((work, home));
    }
    for (final t in favorites.favoriteTrips) {
      final r = (t['origin']!, t['dest']!);
      if (!routes.any((x) => x.$1.id == r.$1.id && x.$2.id == r.$2.id)) routes.add(r);
    }
    return routes.take(4).toList();
  }

  static Future<void> checkRoutes(RejseplanenApiClient client, List<(Station, Station)> routes, String lang) async {
    final prefs = await SharedPreferences.getInstance();
    final sent = prefs.getStringList(_sentKey) ?? <String>[];
    final notifications = NotificationService();
    var initialized = false;

    for (final (origin, dest) in routes) {
      final res = await client.getTrips(origin.id, dest.id);
      if (res.hasFailure || res.isMock) continue;
      final issue = findRouteIssue(res.data, DateTime.now());
      if (issue == null) continue;
      final key = "${origin.id}>${dest.id}|${issue.key}";
      if (sent.contains(key)) continue;

      if (!initialized) {
        await notifications.init(lang: lang);
        initialized = true;
      }
      final (title, body) = alertText(issue, "${origin.name} → ${dest.name}", lang);
      await notifications.showInstantNotification(id: 7000 + key.hashCode.abs() % 1000, title: title, body: body);
      sent.add(key);
    }
    // Remember only the latest announcements.
    final trimmed = sent.length > 50 ? sent.sublist(sent.length - 50) : sent;
    await prefs.setStringList(_sentKey, trimmed);
  }

  @visibleForTesting
  static (String, String) alertText(RouteIssue issue, String route, String lang) {
    if (issue.kind == RouteIssueKind.cancelled) {
      final params = {"route": route, "time": issue.plannedTime, "line": issue.line, "next": issue.nextOkTime ?? ""};
      return (
        I18n.tr("alert_cancelled_title", lang, params),
        I18n.tr(issue.nextOkTime != null ? "alert_cancelled_body_next" : "alert_cancelled_body", lang, params),
      );
    }
    final params = {"route": route, "time": issue.plannedTime, "line": issue.line, "min": "${issue.delayMin}"};
    return (I18n.tr("alert_delayed_title", lang, params), I18n.tr("alert_delayed_body", lang, params));
  }
}
