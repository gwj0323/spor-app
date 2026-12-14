import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../i18n/translations.dart';
import '../models/departure.dart';
import '../models/station.dart';

/// Writes the next departures of the widget station for the Android
/// home-screen widget (DepartureWidgetProvider), which only draws what it
/// is given. Updated by the app whenever it loads that board, and by the
/// background refresh.
class HomeWidgetService {
  static const String androidProvider = 'DepartureWidgetProvider';
  static const int maxRows = 4;

  static bool get _supported => !kIsWeb && Platform.isAndroid;

  /// One line per departure: "16:32  IC 845  Aarhus H  · +3".
  @visibleForTesting
  static List<String> rowsFor(List<Departure> departures, String lang) {
    final rows = <String>[];
    for (final d in departures) {
      if (rows.length >= maxRows) break;
      final where = d.direction.isNotEmpty ? d.direction : d.stop;
      var status = '';
      if (d.isCancelled) {
        status = ' · ${I18n.tr("status_cancelled", lang)}';
      } else if (d.hasRealtime && d.delay > 0) {
        status = ' · +${d.delay}';
      }
      final time = d.delay > 0 && !d.isCancelled ? d.rtTime : d.time;
      rows.add('$time  ${d.name}  $where$status');
    }
    return rows;
  }

  static Future<void> update(Station station, List<Departure> departures, String lang) async {
    if (!_supported) return;
    try {
      final rows = rowsFor(departures, lang);
      final now = DateTime.now();
      await HomeWidget.saveWidgetData<String>('station', station.name);
      await HomeWidget.saveWidgetData<String>(
        'rows',
        rows.isEmpty ? I18n.tr("board_no_departures_live", lang) : rows.join('\n'),
      );
      await HomeWidget.saveWidgetData<String>(
        'updated',
        "${I18n.tr("widget_updated", lang)} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}",
      );
      await HomeWidget.updateWidget(androidName: androidProvider);
    } catch (e) {
      debugPrint('[HomeWidgetService] update failed: $e');
    }
  }

  /// Whether any Spor widget is on the home screen.
  static Future<bool> hasWidgets() async {
    if (!_supported) return false;
    try {
      return (await HomeWidget.getInstalledWidgets()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
