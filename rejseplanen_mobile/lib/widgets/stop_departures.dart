import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../i18n/translations.dart';
import '../models/departure.dart';
import '../models/station.dart';
import '../services/api/hafas_parser.dart';
import '../services/api_client.dart';
import '../state/navigation_controller.dart';
import '../theme/status_palette.dart';
import 'data_status_banner.dart';
import 'transit_badge.dart';
import 'trip_bar.dart';

/// Departures of one line in one direction from a stop.
class LineDepartures {
  final Departure first;
  final List<int> minutes;

  LineDepartures(this.first, this.minutes);

  /// Groups [list] by line and direction, soonest first, leaving out
  /// cancelled services and anything not within the next hour.
  static List<LineDepartures> group(List<Departure> list, DateTime now) {
    final out = <String, LineDepartures>{};
    for (final d in list) {
      if (d.isCancelled) continue;
      final when = HafasParser.dateTimeOf(
        d.rtDate.isNotEmpty ? d.rtDate : d.date,
        d.rtTime.isNotEmpty ? d.rtTime : d.time,
      );
      if (when == null) continue;
      final min = (when.difference(now).inSeconds / 60).ceil();
      if (min < 0 || min > 60) continue;
      final line = TransitBadgeHelper.parse(d.name, d.type).display;
      out.putIfAbsent("$line|${d.direction}", () => LineDepartures(d, [])).minutes.add(min);
    }
    for (final g in out.values) {
      g.minutes.sort();
    }
    return out.values.toList()..sort((a, b) => a.minutes.first.compareTo(b.minutes.first));
  }
}

/// The next departures from [stop] on the home sheet. Refreshes while it is
/// on screen, and stays quiet while another tab or app is in front.
class StopDepartures extends StatefulWidget {
  final Station stop;

  /// Called with the lines that leave from here, for the map label.
  final void Function(List<(String, String)> lines)? onLines;

  /// Off when the user's position is not known.
  final bool showDistance;

  const StopDepartures({super.key, required this.stop, this.onLines, this.showDistance = true});

  @override
  State<StopDepartures> createState() => _StopDeparturesState();
}

class _StopDeparturesState extends State<StopDepartures> with WidgetsBindingObserver {
  static const _refreshEvery = Duration(minutes: 2);
  static const _shown = 4;

  Timer? _tick;
  ApiResult<List<Departure>>? _result;
  DateTime? _fetchedAt;
  int _seq = 0;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(seconds: 20), (_) => _onTick());
    _fetch();
  }

  @override
  void didUpdateWidget(StopDepartures old) {
    super.didUpdateWidget(old);
    if (old.stop.id != widget.stop.id) {
      _result = null;
      _fetch();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _onTick();
  }

  void _onTick() {
    if (!mounted || !_foreground || context.read<NavigationController>().current != AppTab.trip) return;
    setState(() {});
    final last = _fetchedAt;
    if (last == null || DateTime.now().difference(last) >= _refreshEvery) _fetch();
  }

  Future<void> _fetch() async {
    final seq = ++_seq;
    _fetchedAt = DateTime.now();
    final res = await context.read<RejseplanenApiClient>().getDepartureBoard(widget.stop.id);
    if (!mounted || seq != _seq) return;
    // A failed refresh keeps the rows that are already there.
    if (res.hasFailure && res.data.isEmpty && (_result?.data.isNotEmpty ?? false)) return;
    setState(() => _result = res);
    final lines = <String, (String, String)>{};
    for (final g in LineDepartures.group(res.data, DateTime.now())) {
      lines.putIfAbsent(
        TransitBadgeHelper.parse(g.first.name, g.first.type).display,
        () => (g.first.name, g.first.type),
      );
    }
    widget.onLines?.call(lines.values.take(3).toList());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final res = _result;
    final groups = LineDepartures.group(res?.data ?? const [], DateTime.now()).take(_shown).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  widget.stop.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
              if (widget.showDistance && widget.stop.distance != null)
                Text(widget.stop.distance!, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
            ],
          ),
        ),
        if (res == null)
          const SizedBox(
            height: 120,
            child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
          )
        else ...[
          if (DataStatusBanner.needsBanner(res.source, res.failure))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: DataStatusBanner.of(res, onRetry: _fetch, flat: true),
            ),
          if (groups.isEmpty && !res.hasFailure)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Text(I18n.t(context, "home_no_departures"), style: TextStyle(color: muted)),
            ),
          for (final (i, g) in groups.indexed) _row(context, g, first: i == 0),
        ],
        const Divider(indent: 20, endIndent: 20),
        InkWell(
          onTap: () => context.read<NavigationController>().openBoard(widget.stop),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            alignment: Alignment.centerLeft,
            child: Text(
              I18n.t(context, "home_all_departures"),
              style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, LineDepartures g, {required bool first}) {
    final theme = Theme.of(context);
    final d = g.first;
    final hasTrack = d.track.isNotEmpty && d.track != "-";
    final next = g.minutes.length > 1 ? I18n.t(context, "dep_and_min", {"min": "${g.minutes[1]}"}) : null;
    final now = g.minutes.first == 0;
    return Column(
      children: [
        // From where the text starts, as in the departures list.
        if (!first) const Divider(indent: 20 + TransitBadge.column + 12, endIndent: 20),
        InkWell(
          onTap: () => context.read<NavigationController>().openBoard(widget.stop),
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                TransitBadge(text: d.name, typeCode: d.type, height: 28, width: TransitBadge.column),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.direction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (hasTrack || d.delay > 0)
                        Text.rich(
                          TextSpan(
                            children: [
                              if (hasTrack) TextSpan(text: "${I18n.t(context, "board_col_track")} ${d.track}"),
                              if (hasTrack && d.delay > 0) const TextSpan(text: " · "),
                              if (d.delay > 0)
                                TextSpan(
                                  text: I18n.t(context, "board_late", {"min": "${d.delay}"}),
                                  style: TextStyle(color: StatusPalette.of(context).warn, fontWeight: FontWeight.w600),
                                ),
                            ],
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (now)
                      Text(
                        I18n.t(context, "board_now"),
                        style: theme.textTheme.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
                      )
                    else
                      BigMinutes("board_in_min", g.minutes.first, size: 22),
                    if (next != null) Text(next, style: theme.textTheme.bodySmall?.copyWith(fontSize: 13)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
