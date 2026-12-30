import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../i18n/translations.dart';
import '../models/station.dart';
import '../models/trip.dart';
import 'api/hafas_parser.dart';
import 'trip_reminders.dart';

/// One phase of the live trip card: from [start] the card shows [leg].
class OngoingStage {
  final DateTime start;

  /// When the card for this stage should disappear (start of the next
  /// stage, or a while after arrival for the last one).
  final DateTime end;
  final TripLeg? leg;
  const OngoingStage(this.start, this.end, this.leg);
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

  /// Live trip card ids are [ongoingNotificationId] + stage index.
  static const int ongoingNotificationId = 8888;
  static const int maxOngoingStages = 24;

  /// How long the last live card stays after the expected arrival.
  static const Duration ongoingGrace = Duration(minutes: 15);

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
        onDidReceiveNotificationResponse: (response) {
          debugPrint('[NotificationService] Tapped notification: ${response.payload}');
        },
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
      try {
        final status = await Permission.notification.request();
        if (status.isGranted || status.isLimited || status.isProvisional) granted = true;
      } catch (e) {
        debugPrint('[NotificationService] Permission request error: $e');
      }
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        await android.requestNotificationsPermission();
        try {
          await android.requestExactAlarmsPermission();
        } catch (_) {}
        if (await android.areNotificationsEnabled() == true) granted = true;
      }
      return granted || await areNotificationsEnabled();
    } catch (e) {
      debugPrint('[NotificationService] Request permission error: $e');
      return areNotificationsEnabled();
    }
  }

  NotificationDetails _reminderDetails() => NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      I18n.tr('notif_channel_reminders', _channelLang),
      channelDescription: I18n.tr('notif_channel_reminders_desc', _channelLang),
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      icon: androidIcon,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
    ),
    iOS: const DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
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
      await _plugin.show(id: id, title: title, body: body, notificationDetails: _reminderDetails(), payload: payload);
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

  /// Schedules [reminders] (see [TripReminders.plan]); those already due
  /// are shown at once.
  Future<void> scheduleReminders(List<PlannedReminder> reminders, {String lang = 'en_US'}) async {
    if (reminders.isEmpty) return;
    await init(lang: lang);
    final now = DateTime.now();
    for (final r in reminders) {
      if (r.isDue(now)) {
        await showInstantNotification(id: r.id, title: r.title, body: r.body, payload: r.kind.name);
      } else {
        await _zoned(r.id, r.title, r.body, r.at, _reminderDetails(), r.kind.name);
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

  Future<void> cancelTripReminders(TripProposal trip, {Station? origin, Station? destination}) async {
    for (final id in TripReminders.allIds(trip, origin: origin, destination: destination)) {
      try {
        await _plugin.cancel(id: id);
      } catch (e) {
        debugPrint('[NotificationService] Error cancelling reminder $id: $e');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Live trip card
  // ---------------------------------------------------------------------------

  /// Splits a trip into the phases of the live card. The card shows the
  /// current (or next) ride and switches when the previous ride arrives.
  @visibleForTesting
  static List<OngoingStage> ongoingStages(TripProposal trip, DateTime now) {
    final rides = trip.legs.where((l) => !l.isWalk).toList();
    final tripEnd = (trip.legs.isNotEmpty ? stopDateTime(trip.legs.last.destination, now) : null) ?? now;
    final hideAt = tripEnd.add(ongoingGrace);
    if (!hideAt.isAfter(now)) return const [];
    if (rides.isEmpty) return [OngoingStage(now, hideAt, null)];

    final stages = <OngoingStage>[];
    var start = now;
    for (var i = 0; i < rides.length && stages.length < maxOngoingStages; i++) {
      final isLast = i == rides.length - 1;
      final end = isLast ? hideAt : (stopDateTime(rides[i].destination, now) ?? hideAt);
      if (!end.isAfter(now)) continue; // this ride is already over
      stages.add(OngoingStage(start.isBefore(now) ? now : start, end, rides[i]));
      start = end;
    }
    return stages;
  }

  NotificationDetails _ongoingDetails(Duration visibleFor) => NotificationDetails(
    android: AndroidNotificationDetails(
      ongoingChannelId,
      I18n.tr('notif_channel_ongoing', _channelLang),
      channelDescription: I18n.tr('notif_channel_ongoing_desc', _channelLang),
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      autoCancel: false,
      onlyAlertOnce: true,
      showWhen: true,
      icon: androidIcon,
      category: AndroidNotificationCategory.status,
      visibility: NotificationVisibility.public,
      // Each stage removes itself when the next one appears, and the last
      // one after arrival, even if the app is no longer running.
      timeoutAfter: visibleFor.inMilliseconds,
    ),
    iOS: const DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: false,
      presentSound: false,
      interruptionLevel: InterruptionLevel.passive,
    ),
  );

  (String, String) _ongoingText(TripProposal trip, TripLeg? leg, Station destination, String lang) {
    final line = leg?.name ?? trip.depTime;
    final track = (leg != null && leg.origin.track.isNotEmpty && leg.origin.track != '-')
        ? ' (${I18n.tr("trip_platform", lang)} ${leg.origin.track})'
        : '';
    final nextStop = leg?.destination.name ?? destination.name;
    final title = I18n.tr('notif_ongoing_title', lang, {'line': line + track, 'station': nextStop});
    final arrive = leg == null
        ? trip.arrTime
        : (leg.destination.rtTime.isNotEmpty ? leg.destination.rtTime : leg.destination.time);
    final body = I18n.tr('notif_ongoing_body', lang, {
      'time': arrive,
      'nextStop': nextStop,
      'dest': destination.name,
      'arrTime': trip.arrTime,
    });
    return (title, body);
  }

  /// Shows the live trip card now and pre-schedules its updates for each
  /// ride, so it stays right while the app is in the background or closed.
  /// On iOS only the current stage is shown: scheduled stages would arrive
  /// as separate alerts there, and the trip reminders already cover them.
  /// Returns false when the trip is already over.
  Future<bool> startOngoingTrip({
    required TripProposal trip,
    required Station origin,
    required Station destination,
    required String lang,
  }) async {
    await init(lang: lang);
    await stopOngoingTrip();
    final stages = ongoingStages(trip, DateTime.now());
    if (stages.isEmpty) return false;
    final scheduleAhead = defaultTargetPlatform == TargetPlatform.android;

    for (var i = 0; i < stages.length; i++) {
      final stage = stages[i];
      final (title, body) = _ongoingText(trip, stage.leg, destination, lang);
      final details = _ongoingDetails(stage.end.difference(stage.start));
      final id = ongoingNotificationId + i;
      final payload = 'ongoing_trip_${trip.idx}';
      try {
        if (i == 0) {
          await _plugin.show(id: id, title: title, body: body, notificationDetails: details, payload: payload);
        } else if (scheduleAhead) {
          await _zoned(id, title, body, stage.start, details, payload);
        }
      } catch (e) {
        debugPrint('[NotificationService] Live card stage $i failed: $e');
      }
    }
    return true;
  }

  /// Removes the live trip card and its scheduled updates.
  Future<void> stopOngoingTrip() async {
    for (var i = 0; i < maxOngoingStages; i++) {
      try {
        await _plugin.cancel(id: ongoingNotificationId + i);
      } catch (_) {}
    }
  }

  Future<void> cancelAll() => _plugin.cancelAll();
}
