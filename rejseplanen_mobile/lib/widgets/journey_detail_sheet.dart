import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/departure.dart';
import '../models/trip.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../i18n/translations.dart';
import 'transit_badge.dart';
import '../theme/status_palette.dart';

class JourneyDetailSheet extends StatefulWidget {
  final Departure departure;
  final String? currentStation;

  const JourneyDetailSheet({super.key, required this.departure, this.currentStation});

  static Future<void> show(BuildContext context, {required Departure departure, String? currentStation}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => JourneyDetailSheet(departure: departure, currentStation: currentStation),
    );
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  State<JourneyDetailSheet> createState() => _JourneyDetailSheetState();
}

class _JourneyDetailSheetState extends State<JourneyDetailSheet> {
  List<TripStop>? _stops;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadJourneyDetail();
  }

  Future<void> _loadJourneyDetail() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final client = context.read<RejseplanenApiClient>();

    final res = await client.getJourneyDetail(
      widget.departure.journeyDetailRef ?? '',
      legName: widget.departure.name,
      originName: widget.currentStation ?? widget.departure.stop,
      destName: widget.departure.direction,
      timeStr: widget.departure.time,
      dateStr: widget.departure.date,
    );

    if (mounted) {
      setState(() {
        _stops = res.data;
        _loading = false;
        _error = res.failure != null ? I18n.t(context, res.failure!.messageKey) : null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dep = widget.departure;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                TransitBadge(text: dep.name, typeCode: dep.type),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "${dep.name} → ${dep.direction}",
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            "${dep.time} ${dep.track != '-' ? '(${I18n.t(context, 'trip_platform')} ${dep.track})' : ''}",
                            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                          if (dep.isDelayed) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: StatusPalette.of(context).badContainer,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                "+${dep.delay} min",
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: StatusPalette.of(context).bad,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.map_outlined),
                  tooltip: I18n.t(context, "station_open_in_maps"),
                  onPressed: () {
                    final targetName = dep.direction.isNotEmpty ? dep.direction : dep.stop;
                    LocationService.openInMaps(0.0, 0.0, name: targetName);
                  },
                ),
                IconButton(
                  tooltip: I18n.t(context, "a11y_close"),
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Content: Stops Timeline
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : (_error != null && _error!.isNotEmpty && (_stops == null || _stops!.isEmpty))
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.info_outline, size: 36, color: Colors.orange.shade400),
                          const SizedBox(height: 10),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: _loadJourneyDetail,
                            icon: const Icon(Icons.refresh, size: 16),
                            label: Text(I18n.t(context, "board_refresh")),
                          ),
                        ],
                      ),
                    ),
                  )
                : (_stops == null || _stops!.isEmpty)
                ? Center(
                    child: Text(
                      I18n.t(context, "trip_no_stops"),
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    itemCount: _stops!.length,
                    itemBuilder: (ctx, idx) {
                      final stop = _stops![idx];
                      final isFirst = idx == 0;
                      final isLast = idx == _stops!.length - 1;
                      final isTerminal = isFirst || isLast;
                      final isCurrent =
                          widget.currentStation != null &&
                          stop.name.toLowerCase().contains(widget.currentStation!.toLowerCase());
                      final hasDelay = stop.rtTime.isNotEmpty && stop.rtTime != stop.time;

                      return IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Time Column
                            SizedBox(
                              width: 48,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    stop.time,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: isTerminal || isCurrent ? FontWeight.bold : FontWeight.w500,
                                      color: isTerminal || isCurrent
                                          ? theme.colorScheme.onSurface
                                          : Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Timeline Indicator Column
                            SizedBox(
                              width: 24,
                              child: Column(
                                children: [
                                  Expanded(
                                    child: isFirst
                                        ? const SizedBox()
                                        : Center(
                                            child: Container(
                                              width: 2,
                                              color: Theme.of(context).colorScheme.outlineVariant,
                                            ),
                                          ),
                                  ),
                                  Container(
                                    width: isCurrent ? 14 : (isTerminal ? 12 : 9),
                                    height: isCurrent ? 14 : (isTerminal ? 12 : 9),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isCurrent
                                          ? StatusPalette.of(context).good
                                          : (isTerminal
                                                ? theme.colorScheme.primary
                                                : Theme.of(context).colorScheme.outline),
                                      border: isTerminal || isCurrent
                                          ? Border.all(color: Colors.white, width: 2)
                                          : null,
                                    ),
                                  ),
                                  Expanded(
                                    child: isLast
                                        ? const SizedBox()
                                        : Center(
                                            child: Container(
                                              width: 2,
                                              color: Theme.of(context).colorScheme.outlineVariant,
                                            ),
                                          ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),

                            // Station Name & Details
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        stop.name,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: isCurrent || isTerminal ? FontWeight.bold : FontWeight.normal,
                                          color: isCurrent
                                              ? StatusPalette.of(context).good
                                              : theme.colorScheme.onSurface,
                                        ),
                                      ),
                                    ),
                                    if (isCurrent) ...[
                                      Container(
                                        margin: const EdgeInsets.only(right: 6),
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: StatusPalette.of(context).goodContainer,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          I18n.t(context, "journey_detail_current_stop"),
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: StatusPalette.of(context).good,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (hasDelay)
                                      Container(
                                        margin: const EdgeInsets.only(right: 6),
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: StatusPalette.of(context).badContainer,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          stop.rtTime,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: StatusPalette.of(context).bad,
                                          ),
                                        ),
                                      ),
                                    if (stop.track.isNotEmpty && stop.track != '-')
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.blueGrey.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          "${I18n.t(context, 'trip_platform')} ${stop.track}",
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.blueGrey.shade800,
                                          ),
                                        ),
                                      ),
                                    const SizedBox(width: 4),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () {
                                        LocationService.openInMaps(0.0, 0.0, name: stop.name);
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.all(4.0),
                                        child: Icon(
                                          Icons.map_outlined,
                                          size: 16,
                                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
