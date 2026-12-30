import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../i18n/translations.dart';
import '../models/trip.dart';
import 'api/hafas_parser.dart';
import 'background_refresh.dart';
import 'trip_reminders.dart';

/// What the user tapped: a trip's notification or one of its buttons.
class NotificationTap {
  final String tripKey;

  /// One of the action ids in [NotificationService], or null for a tap on
  /// the notification itself.
  final String? action;
  const NotificationTap(this.tripKey, this.action);

  static NotificationTap? from(NotificationResponse? response) {
    final payload = response?.payload;
    if (payload == null || !payload.startsWith('{')) return null;
    try {
      final key = (jsonDecode(payload) as Map)['trip'];
      return key is String ? NotificationTap(key, response!.actionId) : null;
    } catch (_) {
      return null;
    }
  }
}

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  String _channelLang = 'en_US';

  static const String channelId = 'spor_trip_reminders';
  static const String ongoingChannelId = 'spor_ongoing_trip';

  /// White silhouette in res/drawable. Android draws small icons from the alpha
  /// channel only, so the opaque launcher icon would show as a blank square.
  static const String androidIcon = 'ic_notification';

  /// First id of the live card in version 1.4.0 and earlier.
  static const int legacyCardId = 8888;
  static const int testId = 999;

  /// Buttons on trip notifications.
  static const String useAlternativeAction = 'use_alternative';
  static const String showNextAction = 'show_next';
  static const String hideCardAction = 'hide_card';

  /// The latest tap that has not been handled; the app clears it.
  final ValueNotifier<NotificationTap?> tapped = ValueNotifier(null);

  Future<void> init({String lang = 'en_US'}) async {
    if (_initialized) return;

    try {
      tz.initializeTimeZones();
      // Rejseplanen times are Danish local time.
      tz.setLocalLocation(tz.getLocation('Europe/Copenhagen'));
    } catch (e) {
      debugPrint('[NotificationService] Timezone init error: $e');
    }

    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings(androidIcon),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );

    try {
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) => tapped.value = NotificationTap.from(response),
        onDidReceiveBackgroundNotificationResponse: onBackgroundNotificationAction,
      );
      _initialized = true;
      await updateLanguage(lang, force: true);
    } catch (e) {
      debugPrint('[NotificationService] Init error: $e');
    }
  }

  /// Creates (or renames) the Android channels in the app language. Android
  /// lets an app update a channel's name and description at any time.
  Future<void> updateLanguage(String lang, {bool force = false}) async {
    if (!_initialized || (!force && lang == _channelLang)) return;
    _channelLang = lang;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;
    try {
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          channelId,
          I18n.tr('notif_channel_reminders', lang),
          description: I18n.tr('notif_channel_reminders_desc', lang),
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          showBadge: true,
        ),
      );
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          ongoingChannelId,
          I18n.tr('notif_channel_ongoing', lang),
          description: I18n.tr('notif_channel_ongoing_desc', lang),
          importance: Importance.low,
          playSound: false,
          enableVibration: false,
          showBadge: false,
        ),
      );
    } catch (e) {
      debugPrint('[NotificationService] Channel update failed: $e');
    }
  }

  Future<bool> areNotificationsEnabled() async {
    await init();
    try {
      final status = await Permission.notification.status;
      if (status.isGranted || status.isLimited || status.isProvisional) return true;
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return android != null && await android.areNotificationsEnabled() == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    await init();
    try {
      var granted = false;
      final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        granted = await ios.requestPermissions(alert: true, badge: true, sound: true) == true;
      }
      // Ask once: Android shows its dialog again for every request, and stops
      // showing it after two refusals.
      if (await _android?.requestNotificationsPermission() == true) granted = true;
      return granted || await areNotificationsEnabled();
    } catch (e) {
      debugPrint('[NotificationService] Request permission error: $e');
      return areNotificationsEnabled();
    }
  }

  /// True only when it is certain that notifications are turned off.
  Future<bool> areNotificationsBlocked() async {
    await init();
    try {
      final android = _android;
      if (android != null) return await android.areNotificationsEnabled() == false;
      final status = await Permission.notification.status;
      return status.isDenied || status.isPermanentlyDenied;
    } catch (_) {
      return false;
    }
  }

  /// Whether the system would still show its permission dialog after a
  /// refusal.
  Future<bool> canAskAgain() async {
    try {
      return await Permission.notification.shouldShowRequestRationale;
    } catch (_) {
      return false;
    }
  }

  /// Opens the system's notification settings for the app.
  Future<void> openSettings() async {
    try {
      if (await _android?.openAppNotificationSettings() == true) return;
    } catch (e) {
      debugPrint('[NotificationService] Notification settings failed: $e');
    }
    await openAppSettings();
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Whether reminders come on the minute. New installs on Android 14+ must
  /// be allowed to by the user; until then the system may hold them back.
  Future<bool> canBeExact() async {
    await init();
    try {
      return await _android?.canScheduleExactNotifications() ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Opens the system page where exact alarms are allowed.
  Future<void> requestExact() async {
    try {
      await _android?.requestExactAlarmsPermission();
    } catch (e) {
      debugPrint('[NotificationService] Exact alarm request failed: $e');
    }
  }

  /// The tap that started the app, if a trip notification did.
  Future<NotificationTap?> launchTap() async {
    await init();
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      return details?.didNotificationLaunchApp == true ? NotificationTap.from(details!.notificationResponse) : null;
    } catch (_) {
      return null;
    }
  }

  NotificationDetails _reminderDetails({String? body, bool silent = false, List<AndroidNotificationAction>? actions}) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          I18n.tr('notif_channel_reminders', _channelLang),
          channelDescription: I18n.tr('notif_channel_reminders_desc', _channelLang),
          importance: Importance.max,
          priority: Priority.max,
          playSound: true,
          enableVibration: true,
          icon: androidIcon,
          // Shows all of a longer text when expanded.
          styleInformation: body == null ? null : BigTextStyleInformation(body),
          silent: silent,
          actions: actions,
          category: AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.public,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: !silent,
          interruptionLevel: silent ? InterruptionLevel.passive : InterruptionLevel.timeSensitive,
        ),
      );

  Future<void> showInstantNotification({
    int id = 999,
    required String title,
    required String body,
    String? payload,
  }) async {
    await init();
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _reminderDetails(body: body),
        payload: payload,
      );
    } catch (e) {
      debugPrint('[NotificationService] Show notification error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Time helpers
  // ---------------------------------------------------------------------------

  /// When a stop is (expected to be) reached, using the real-time time when
  /// known. Without a date on the stop, [reference]'s day is used, rolling
  /// over to the next day for times well before [reference].
  static DateTime? stopDateTime(TripStop stop, DateTime reference, {bool realtime = true}) {
    final useRt = realtime && stop.rtTime.isNotEmpty;
    final time = useRt ? stop.rtTime : stop.time;
    if (time.isEmpty) return null;
    final date = useRt && stop.rtDate.isNotEmpty ? stop.rtDate : stop.date;
    final exact = HafasParser.dateTimeOf(date, time);
    if (exact != null) return exact;
    final parts = HafasParser.formatTime(time).split(':');
    if (parts.length < 2) return null;
    var dt = DateTime(
      reference.year,
      reference.month,
      reference.day,
      int.tryParse(parts[0]) ?? 0,
      int.tryParse(parts[1]) ?? 0,
    );
    if (dt.isBefore(reference.subtract(const Duration(hours: 4)))) {
      dt = dt.add(const Duration(days: 1));
    }
    return dt;
  }

  /// Deterministic 31-bit FNV-1a hash so notification ids stay stable across
  /// restarts (String.hashCode gives no such guarantee).
  static int stableHash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0x7FFFFFFF;
    }
    return h;
  }

  // ---------------------------------------------------------------------------
  // Trip reminders
  // ---------------------------------------------------------------------------

  static String _payload(String tripKey) => jsonEncode({'trip': tripKey});

  Future<void> scheduleReminder(PlannedReminder r, {required String tripKey, required String lang}) async {
    await init(lang: lang);
    await _zoned(r.id, r.title, r.body, r.at, _reminderDetails(body: r.body), _payload(tripKey));
  }

  /// Shows [r] now; [silent] when it only replaces the text of one the user
  /// has seen.
  Future<void> showReminder(
    PlannedReminder r, {
    required String tripKey,
    required String lang,
    bool silent = false,
  }) async {
    await init(lang: lang);
    try {
      await _plugin.show(
        id: r.id,
        title: r.title,
        body: r.body,
        notificationDetails: _reminderDetails(body: r.body, silent: silent),
        payload: _payload(tripKey),
      );
    } catch (e) {
      debugPrint('[NotificationService] Reminder ${r.id} failed: $e');
    }
  }

  /// Tells the user that a followed trip changed, with a button for [action].
  Future<void> showTripUpdate({
    required int id,
    required String title,
    required String body,
    required String tripKey,
    required String lang,
    String? action,
  }) async {
    await init(lang: lang);
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _reminderDetails(
          body: body,
          actions: [
            if (action != null)
              AndroidNotificationAction(
                action,
                I18n.tr(action == useAlternativeAction ? 'notif_action_use' : 'notif_action_next', lang),
                showsUserInterface: true,
              ),
          ],
        ),
        payload: _payload(tripKey),
      );
    } catch (e) {
      debugPrint('[NotificationService] Trip update $id failed: $e');
    }
  }

  /// Sends a test through the same alarm as real reminders, so it also shows
  /// whether the phone lets them through with the screen off.
  Future<void> scheduleTest(String title, String body, Duration after) async {
    await init();
    await _zoned(testId, title, body, DateTime.now().add(after), _reminderDetails(body: body), '');
  }

  /// Ids of the notifications now in the shade.
  Future<Set<int>> activeIds() async {
    try {
      return {for (final n in await _plugin.getActiveNotifications()) ?n.id};
    } catch (e) {
      debugPrint('[NotificationService] Active notifications unknown: $e');
      return const {};
    }
  }

  /// Removes notifications, shown or still scheduled.
  Future<void> cancelIds(Iterable<int> ids) async {
    for (final id in ids) {
      try {
        await _plugin.cancel(id: id);
      } catch (e) {
        debugPrint('[NotificationService] Error cancelling $id: $e');
      }
    }
  }

  /// Schedules at an absolute time, preferring exact alarms and falling back
  /// to inexact ones when exact alarm access has not been granted.
  Future<void> _zoned(
    int id,
    String? title,
    String? body,
    DateTime at,
    NotificationDetails details,
    String payload,
  ) async {
    final fromNow = at.difference(DateTime.now());
    if (fromNow.isNegative) {
      await _plugin.show(id: id, title: title, body: body, notificationDetails: details, payload: payload);
      return;
    }
    final when = tz.TZDateTime.now(tz.local).add(fromNow);
    for (final mode in const [
      AndroidScheduleMode.alarmClock,
      AndroidScheduleMode.exactAllowWhileIdle,
      AndroidScheduleMode.inexactAllowWhileIdle,
    ]) {
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: when,
          notificationDetails: details,
          androidScheduleMode: mode,
          payload: payload,
        );
        return;
      } catch (e) {
        debugPrint('[NotificationService] $mode failed for $id: $e');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Live trip card
  // ---------------------------------------------------------------------------

  /// Shows a phase of the live card, or schedules it when it is still ahead,
  /// so the card stays right with the app closed. It counts down to the end
  /// of the phase and then removes itself. Android only: on iOS each phase
  /// would arrive as a separate alert.
  Future<void> showCard(CardStage s, {required String tripKey, required String lang}) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    await init(lang: lang);
    final now = DateTime.now();
    final start = s.start.isAfter(now) ? s.start : now;
    final visible = s.end.difference(start);
    if (visible <= Duration.zero) return;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        ongoingChannelId,
        I18n.tr('notif_channel_ongoing', _channelLang),
        channelDescription: I18n.tr('notif_channel_ongoing_desc', _channelLang),
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: true,
        requestPromotedOngoing: true,
        shortCriticalText: s.chip,
        when: s.end.millisecondsSinceEpoch,
        usesChronometer: true,
        chronometerCountDown: true,
        timeoutAfter: visible.inMilliseconds,
        icon: androidIcon,
        category: AndroidNotificationCategory.navigation,
        visibility: NotificationVisibility.public,
        actions: [AndroidNotificationAction(hideCardAction, I18n.tr('notif_action_hide', lang))],
      ),
    );
    try {
      if (s.start.isAfter(now)) {
        await _zoned(s.id, s.title, s.body, s.start, details, _payload(tripKey));
      } else {
        await _plugin.show(
          id: s.id,
          title: s.title,
          body: s.body,
          notificationDetails: details,
          payload: _payload(tripKey),
        );
      }
    } catch (e) {
      debugPrint('[NotificationService] Live card ${s.id} failed: $e');
    }
  }

  Future<void> cancelAll() => _plugin.cancelAll();
}
