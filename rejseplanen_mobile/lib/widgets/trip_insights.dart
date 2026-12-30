import 'package:material_ui/material_ui.dart';

import '../i18n/translations.dart';
import '../models/trip.dart';
import '../services/notification_service.dart';
import '../services/smart/crowding.dart';
import '../services/smart/delay_history.dart';
import '../theme/status_palette.dart';
import '../theme/app_theme.dart';
import 'transit_badge.dart';

/// One or two quiet lines on a trip: a ride that is often late, and how full
/// it will be. Takes no space when nothing is known.
class TripInsights extends StatelessWidget {
  final TripProposal trip;

  /// Defaults to [DelayHistory.shared].
  final DelayHistory? history;

  const TripInsights({super.key, required this.trip, this.history});

  static String _line(TripLeg l) => TransitBadgeHelper.parse(l.name, l.type).display;

  @override
  Widget build(BuildContext context) {
    final palette = StatusPalette.of(context);
    final muted = IosColors.of(context).secondaryLabel;
    final rides = trip.legs.where((l) => !l.isWalk && !l.cancelled).toList();
    final lines = <(IconData, String, Color)>[];

    // The ride that is usually latest.
    (TripLeg, UsualDelay)? latest;
    for (final l in rides) {
      final planned = NotificationService.stopDateTime(l.origin, DateTime.now(), realtime: false);
      final usual = planned == null ? null : (history ?? DelayHistory.shared).usual(l.name, l.origin.name, planned);
      if (usual == null || !usual.isOftenLate) continue;
      if (latest == null || usual.median > latest.$2.median) latest = (l, usual);
    }
    if (latest != null) {
      lines.add((
        Icons.schedule_rounded,
        I18n.t(context, 'insight_often_late', {
          'line': _line(latest.$1),
          'late': '${latest.$2.late}',
          'seen': '${latest.$2.seen}',
          'min': '${DelayHistory.lateFrom}',
        }),
        palette.warn,
      ));
    }

    final known = rides.where((l) => l.crowding != null).toList()
      ..sort((a, b) => b.crowding!.index.compareTo(a.crowding!.index));
    final fullest = known.firstOrNull;
    final short = rides.where((l) => l.fewerCars).firstOrNull;
    if (fullest != null) {
      final level = fullest.crowding!;
      lines.add((
        Icons.people_outline_rounded,
        I18n.t(context, 'insight_crowd_${level.name}', {'line': _line(fullest)}),
        level == Crowding.high ? palette.warn : muted,
      ));
    } else if (short != null) {
      lines.add((
        Icons.people_outline_rounded,
        I18n.t(context, 'insight_fewer_cars', {'line': _line(short)}),
        palette.warn,
      ));
    }

    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          for (final (icon, text, color) in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(
                children: [
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
