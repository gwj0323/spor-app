import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/departure.dart';
import '../models/trip.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../i18n/translations.dart';
import 'transit_badge.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';
import 'ios.dart';

class JourneyDetailSheet extends StatefulWidget {
  final Departure departure;
  final String? currentStation;

  const JourneyDetailSheet({super.key, required this.departure, this.currentStation});

  static Future<void> show(BuildContext context, {required Departure departure, String? currentStation}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showModalBottomSheet(
      sheetAnimationStyle: AppTheme.sheetAnimation,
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
    final ios = IosColors.of(context);
    final palette = StatusPalette.of(context);
    final dep = widget.departure;
    final lineColor = TransitBadgeHelper.parse(dep.name, dep.type).bg;
    final details = [
      dep.time,
      if (dep.track.isNotEmpty && dep.track != '-') "${I18n.t(context, 'trip_platform')} ${dep.track}",
    ].join(" · ");

    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && _error!.isNotEmpty && (_stops == null || _stops!.isEmpty)) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: ios.secondaryLabel),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: _loadJourneyDetail, child: Text(I18n.t(context, "api_retry"))),
            ],
          ),
        ),
      );
    } else if (_stops == null || _stops!.isEmpty) {
      body = Center(
        child: Text(I18n.t(context, "trip_no_stops"), style: TextStyle(color: ios.secondaryLabel)),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: ios.secondaryGroupedBackground,
              borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            ),
            child: Column(
              children: [
                for (var idx = 0; idx < _stops!.length; idx++)
                  _stopRow(context, _stops![idx], idx == 0, idx == _stops!.length - 1, lineColor, palette),
              ],
            ),
          ),
        ],
      );
    }

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: ios.groupedBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 5,
                margin: const EdgeInsets.only(top: 6, bottom: 8),
                decoration: BoxDecoration(color: ios.tertiaryLabel, borderRadius: BorderRadius.circular(3)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 16, 12),
              child: Row(
                children: [
                  TransitBadge(text: dep.name, typeCode: dep.type),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          I18n.t(context, "leg_towards", {"dest": dep.direction}),
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: details),
                              if (dep.isDelayed)
                                TextSpan(
                                  text: " · +${dep.delay} min",
                                  style: TextStyle(color: palette.bad, fontWeight: FontWeight.w500),
                                ),
                            ],
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  CircleIconButton(
                    icon: CupertinoIcons.xmark,
                    size: 30,
                    tooltip: I18n.t(context, "a11y_close"),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Flexible(child: body),
          ],
        ),
      ),
    );
  }

  /// The stop the user is looking at: an exact name match if there is one,
  /// otherwise the first stop whose name contains it ("København H" must not
  /// also mark "København H C").
  int? get _currentIndex {
    final current = widget.currentStation?.trim().toLowerCase();
    final stops = _stops;
    if (current == null || current.isEmpty || stops == null) return null;
    final exact = stops.indexWhere((s) => s.name.trim().toLowerCase() == current);
    if (exact >= 0) return exact;
    final partial = stops.indexWhere((s) => s.name.toLowerCase().contains(current));
    return partial >= 0 ? partial : null;
  }

  /// One stop on the line's route. Long-press opens it in the maps app.
  Widget _stopRow(
    BuildContext context,
    TripStop stop,
    bool isFirst,
    bool isLast,
    Color lineColor,
    StatusPalette palette,
  ) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    final isTerminal = isFirst || isLast;
    final isCurrent = _currentIndex != null && _stops!.indexOf(stop) == _currentIndex;
    final hasDelay = stop.rtTime.isNotEmpty && stop.rtTime != stop.time;
    final strong = isTerminal || isCurrent;

    return InkWell(
      onLongPress: () => LocationService.openInMaps(0.0, 0.0, name: stop.name),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 64,
              child: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Center(
                  child: SizedBox(
                    width: double.infinity,
                    child: Text(
                      hasDelay ? stop.rtTime : stop.time,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                        color: hasDelay ? palette.bad : (strong ? ios.label : ios.secondaryLabel),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 24,
              child: Column(
                children: [
                  Expanded(child: Container(width: 4, color: isFirst ? Colors.transparent : lineColor)),
                  Container(
                    width: isCurrent ? 14 : 10,
                    height: isCurrent ? 14 : 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isCurrent || isTerminal ? lineColor : ios.secondaryGroupedBackground,
                      border: Border.all(color: lineColor, width: isCurrent || isTerminal ? 0 : 2.5),
                    ),
                  ),
                  Expanded(child: Container(width: 4, color: isLast ? Colors.transparent : lineColor)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 9, 16, 9),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        stop.name,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isCurrent)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(I18n.t(context, "journey_detail_current_stop"), style: theme.textTheme.bodySmall),
                      ),
                    if (stop.track.isNotEmpty && stop.track != '-')
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          "${I18n.t(context, 'trip_platform')} ${stop.track}",
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
