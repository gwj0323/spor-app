import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// An upcoming event with a place, read from the phone's calendar.
class CalendarEvent {
  final String title;
  final String place;
  final DateTime start;

  const CalendarEvent({required this.title, required this.place, required this.start});
}

/// Reads upcoming events on Android through the platform channel in
/// MainActivity. Only used after the user turned it on from the home screen.
class DeviceCalendar {
  static const MethodChannel _channel = MethodChannel('com.spor.mobile/calendar');

  bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> hasPermission() => _ask('hasPermission');

  /// Shows Android's permission prompt.
  Future<bool> requestPermission() => _ask('requestPermission');

  Future<bool> _ask(String method) async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException catch (e) {
      debugPrint('[DeviceCalendar] $method failed: ${e.code}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// The first event of the next [within] that takes place somewhere.
  Future<CalendarEvent?> nextWithPlace(DateTime now, {Duration within = const Duration(hours: 12)}) async {
    if (!isSupported) return null;
    try {
      final rows = await _channel.invokeListMethod<Map<dynamic, dynamic>>('events', {
        'from': now.millisecondsSinceEpoch,
        'to': now.add(within).millisecondsSinceEpoch,
      });
      return pickEvent([
        for (final r in rows ?? const <Map<dynamic, dynamic>>[])
          CalendarEvent(
            title: '${r['title'] ?? ''}',
            place: '${r['place'] ?? ''}',
            start: DateTime.fromMillisecondsSinceEpoch(r['start'] as int),
          ),
      ], now);
    } catch (e) {
      debugPrint('[DeviceCalendar] events failed: ${e.runtimeType}');
      return null;
    }
  }

  static final _online = RegExp(
    r'https?:|www\.|\b(zoom|teams|google meet|skype|webex|online)\b|线上|腾讯会议',
    caseSensitive: false,
  );

  /// Leaves out events that have started, online meetings and trips this app
  /// added itself.
  @visibleForTesting
  static CalendarEvent? pickEvent(List<CalendarEvent> events, DateTime now) {
    final usable = events.where((e) {
      final place = e.place.trim();
      return place.isNotEmpty && e.start.isAfter(now) && !_online.hasMatch(place) && !e.title.startsWith('Spor:');
    }).toList()..sort((a, b) => a.start.compareTo(b.start));
    return usable.firstOrNull;
  }
}
