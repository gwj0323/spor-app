import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../i18n/translations.dart';
import '../models/trip.dart';
import '../services/api_client.dart';
import 'transit_badge.dart';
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

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!leg.isWalk)
                TransitBadge(text: leg.name, typeCode: leg.type)
              else
                Icon(Icons.directions_walk, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              if (leg.direction.isNotEmpty)
                Expanded(
                  child: Text(
                    "${I18n.t(context, "board_col_dir")}: ${leg.direction}",
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          // Boarding
          Row(
            children: [
              Text(leg.origin.time, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(width: 8),
              Expanded(child: Text(leg.origin.name, style: const TextStyle(fontSize: 13))),
              if (leg.origin.track.isNotEmpty && leg.origin.track != "-")
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.blueGrey.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    "${I18n.t(context, "trip_platform")} ${leg.origin.track}",
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          // Arrival
          Row(
            children: [
              Text(leg.destination.time, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(width: 8),
              Expanded(child: Text(leg.destination.name, style: const TextStyle(fontSize: 13))),
              if (leg.destination.track.isNotEmpty && leg.destination.track != "-")
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.blueGrey.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    "${I18n.t(context, "trip_platform")} ${leg.destination.track}",
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          if (leg.cancelled) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.cancel_outlined, size: 14, color: Theme.of(context).colorScheme.error),
                const SizedBox(width: 4),
                Text(
                  I18n.t(context, "trip_leg_cancelled"),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ),
          ],
          if (leg.notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final note in leg.notes.split('\n'))
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 13, color: StatusPalette.of(context).warn),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(note, style: TextStyle(fontSize: 11.5, color: StatusPalette.of(context).warn)),
                    ),
                  ],
                ),
              ),
          ],
          // Intermediate Stops Section (journeyDetail)
          if (!leg.isWalk) ...[const SizedBox(height: 8), _buildStopsExpander(context, leg)],
        ],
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
                Icon(isExpanded ? Icons.expand_less : Icons.expand_more, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 4),
                Text(
                  isExpanded
                      ? I18n.t(context, "trip_hide_stops")
                      : (stops != null && stops.isNotEmpty
                            ? "${I18n.t(context, 'trip_view_stops')} (${stops.length})"
                            : I18n.t(context, "trip_view_stops")),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.colorScheme.primary),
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
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.12)),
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
