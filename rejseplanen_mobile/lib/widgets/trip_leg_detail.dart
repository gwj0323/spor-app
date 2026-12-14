import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../i18n/translations.dart';
import '../models/trip.dart';
import '../services/api_client.dart';
import 'transit_badge.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';

/// One leg of a trip in the expanded trip card, with its intermediate stops
/// loaded on demand.
class TripLegDetail extends StatefulWidget {
  final TripLeg leg;
  const TripLegDetail({super.key, required this.leg});

  @override
  State<TripLegDetail> createState() => _TripLegDetailState();
}

class _TripLegDetailState extends State<TripLegDetail> {
  bool _expanded = false;
  bool _loading = false;
  List<TripStop>? _stops;

  @override
  Widget build(BuildContext context) {
    final leg = widget.leg;
    final theme = Theme.of(context);

    final ios = IosColors.of(context);
    final palette = StatusPalette.of(context);
    final lineColor = leg.isWalk ? ios.fillStrong : TransitBadgeHelper.parse(leg.name, leg.type).bg;

    Widget stopRow(TripStop stop) {
      final hasTrack = stop.track.isNotEmpty && stop.track != "-";
      return Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          SizedBox(
            width: 50,
            child: Text(
              stop.time,
              style: theme.textTheme.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          Expanded(
            child: Text(stop.name, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
          ),
          if (hasTrack) Text("${I18n.t(context, "trip_platform")} ${stop.track}", style: theme.textTheme.bodySmall),
        ],
      );
    }

    // A coloured line down the side, in the line's own colour, ties the
    // boarding and alighting stops together.
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
              decoration: BoxDecoration(color: lineColor, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  stopRow(leg.origin),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(left: 50),
                    child: Row(
                      children: [
                        if (!leg.isWalk)
                          TransitBadge(text: leg.name, typeCode: leg.type, height: 20)
                        else
                          Icon(Icons.directions_walk, size: 16, color: ios.secondaryLabel),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            leg.isWalk
                                ? I18n.t(context, "trip_walk")
                                : (leg.direction.isNotEmpty
                                      ? I18n.t(context, "leg_towards", {"dest": leg.direction})
                                      : leg.name),
                            style: theme.textTheme.bodySmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (leg.cancelled)
                    Padding(
                      padding: const EdgeInsets.only(left: 50, top: 4),
                      child: Text(
                        I18n.t(context, "trip_leg_cancelled"),
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                      ),
                    ),
                  for (final note in leg.notes.split('\n').where((n) => n.trim().isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.only(left: 50, top: 4),
                      child: Text(note, style: theme.textTheme.bodySmall?.copyWith(color: palette.warn)),
                    ),
                  if (!leg.isWalk)
                    Padding(padding: const EdgeInsets.only(left: 46, top: 2), child: _buildStopsExpander(context, leg)),
                  const SizedBox(height: 6),
                  stopRow(leg.destination),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStopsExpander(BuildContext context, TripLeg leg) {
    final theme = Theme.of(context);
    final isExpanded = _expanded;
    final isLoading = _loading;
    final stops = _stops ?? leg.stops;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () async {
            if (isExpanded) {
              setState(() => _expanded = false);
            } else {
              setState(() => _expanded = true);
              if (_stops == null && !_loading) {
                if (leg.stops != null && leg.stops!.isNotEmpty) {
                  setState(() => _stops = leg.stops!);
                } else {
                  setState(() => _loading = true);
                  final client = context.read<RejseplanenApiClient>();
                  final res = await client.getJourneyDetail(
                    leg.journeyDetailRef ?? '',
                    legName: leg.name,
                    originName: leg.origin.name,
                    destName: leg.destination.name,
                    timeStr: leg.origin.time,
                    dateStr: leg.origin.date,
                  );
                  if (mounted) {
                    setState(() {
                      // Keep failures uncached so the next tap retries.
                      if (!res.hasFailure) _stops = res.data;
                      _loading = false;
                    });
                  }
                }
              }
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isExpanded ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down,
                  size: 12,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 4),
                Text(
                  isExpanded
                      ? I18n.t(context, "trip_hide_stops")
                      : (stops != null && stops.isNotEmpty
                            ? "${I18n.t(context, 'trip_view_stops')} (${stops.length})"
                            : I18n.t(context, "trip_view_stops")),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: theme.colorScheme.primary),
                ),
              ],
            ),
          ),
        ),
        if (isExpanded) ...[
          if (isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              child: Row(
                children: [
                  const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 8),
                  Text(
                    I18n.t(context, "trip_loading_stops"),
                    style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            )
          else if (stops != null && stops.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: IosColors.of(context).tertiaryGroupedBackground,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  for (int sIdx = 0; sIdx < stops.length; sIdx++)
                    _buildStopTimelineRow(context, stops[sIdx], isFirst: sIdx == 0, isLast: sIdx == stops.length - 1),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              child: Text(
                I18n.t(context, "trip_no_stops"),
                style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildStopTimelineRow(BuildContext context, TripStop stop, {required bool isFirst, required bool isLast}) {
    final theme = Theme.of(context);
    final isTerminal = isFirst || isLast;
    final hasDelay = stop.rtTime.isNotEmpty && stop.rtTime != stop.time;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 44,
            child: Text(
              stop.time,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isTerminal ? FontWeight.bold : FontWeight.w500,
                color: isTerminal ? theme.colorScheme.onSurface : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(
            width: 18,
            child: Column(
              children: [
                Expanded(
                  child: isFirst
                      ? const SizedBox()
                      : Center(child: Container(width: 1.5, color: Theme.of(context).colorScheme.outlineVariant)),
                ),
                Container(
                  width: isTerminal ? 9 : 6,
                  height: isTerminal ? 9 : 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isTerminal ? theme.colorScheme.primary : Theme.of(context).colorScheme.outline,
                    border: isTerminal ? Border.all(color: Colors.white, width: 1.5) : null,
                  ),
                ),
                Expanded(
                  child: isLast
                      ? const SizedBox()
                      : Center(child: Container(width: 1.5, color: Theme.of(context).colorScheme.outlineVariant)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      stop.name,
                      style: TextStyle(fontSize: 11, fontWeight: isTerminal ? FontWeight.w600 : FontWeight.normal),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (hasDelay)
                    Container(
                      margin: const EdgeInsets.only(right: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: StatusPalette.of(context).badContainer,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        stop.rtTime,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: StatusPalette.of(context).bad,
                        ),
                      ),
                    ),
                  if (stop.track.isNotEmpty && stop.track != '-')
                    Text(
                      "${I18n.t(context, "trip_platform")} ${stop.track}",
                      style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
