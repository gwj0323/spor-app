import 'package:material_ui/material_ui.dart';
import '../services/notification_service.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/trip.dart';
import '../models/station.dart';
import '../config/app_config.dart';
import '../state/favorites_store.dart';
import '../state/trip_alerts_store.dart';
import '../i18n/translations.dart';
import 'transit_badge.dart';
import 'trip_leg_detail.dart';
import 'trip_follow.dart';
import 'trip_reminder_sheet.dart';
import '../services/calendar_service.dart';
import '../services/smart_transit_service.dart';
import 'package:permission_handler/permission_handler.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';

class TripCard extends StatefulWidget {
  final TripProposal trip;
  final Station origin;
  final Station destination;
  final bool isSmartPick;
  final String? smartReasonKey;
  final TransferRiskSummary? transferRisk;
  final VoidCallback? onTripSelected;

  const TripCard({
    super.key,
    required this.trip,
    required this.origin,
    required this.destination,
    this.isSmartPick = false,
    this.smartReasonKey,
    this.transferRisk,
    this.onTripSelected,
  });

  @override
  State<TripCard> createState() => _TripCardState();
}

class _TripCardState extends State<TripCard> {
  bool _expanded = false;

  /// While the reminder is being set.
  bool _following = false;

  Future<void> _toggleReminder(TrackedTrip? tracked) async {
    widget.onTripSelected?.call();
    if (tracked != null) return TripReminderSheet.show(context, tracked.key);
    if (_following) return;
    setState(() => _following = true);
    try {
      await TripFollow.start(context, trip: widget.trip, origin: widget.origin, destination: widget.destination);
    } finally {
      if (mounted) setState(() => _following = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trip = widget.trip;
    final config = Provider.of<AppConfig>(context);
    final alerts = context.watch<TripAlertsStore>();
    final tracked = alerts.tracked(trip);
    final hasAlert = tracked != null;
    final risk = widget.transferRisk ?? TripAnalysis.analyzeTransferRisk(trip);
    // Count changes from the rides themselves: some responses report 0 for
    // a trip that does change between two lines.
    final rides = trip.legs.where((l) => !l.isWalk).length;
    final changes = rides > 1 ? (trip.changes > rides - 1 ? trip.changes : rides - 1) : trip.changes;
    final legSegments = _expanded ? TripAnalysis.computeLegSegments(trip) : const <LegSegmentShare>[];

    final ios = IosColors.of(context);
    final palette = StatusPalette.of(context);
    final firstRide = trip.legs.where((l) => !l.isWalk).firstOrNull;
    final now = DateTime.now();
    final boardAt = firstRide == null ? null : NotificationService.stopDateTime(firstRide.origin, now);
    final leavesInRaw = boardAt == null ? null : (boardAt.difference(now).inSeconds / 60).ceil();
    // Only worth saying for the next hour.
    final leavesIn = leavesInRaw != null && leavesInRaw >= 0 && leavesInRaw <= 60 ? leavesInRaw : null;
    // Only a change that is really tight is worth colour.
    final riskVisible = risk.overallLevel == TransferRiskLevel.high;

    // One quiet line of facts under the times: changes, then anything worth
    // a second look (a tight change, an active reminder, the suggestion).
    final facts = <InlineSpan>[
      TextSpan(
        text: switch (changes) {
          0 => I18n.t(context, "trip_direct"),
          1 => I18n.t(context, "trip_changes_1"),
          _ => I18n.t(context, "trip_changes_n", {"n": "$changes"}),
        },
      ),
      if (riskVisible)
        TextSpan(
          text: " · ${I18n.t(context, "transfer_risk_high", {"min": "${risk.minEffectiveBufferMin}"})}",
          style: TextStyle(color: palette.warn, fontWeight: FontWeight.w500),
        ),
      if (hasAlert) TextSpan(text: " · ${I18n.t(context, "trip_reminder_active")}"),
    ];

    return Card(
      child: InkWell(
        onTap: () {
          final willExpand = !_expanded;
          setState(() {
            _expanded = willExpand;
          });
          if (willExpand) {
            widget.onTripSelected?.call();
          }
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Expanded(
                              child: Text(
                                "${trip.depTime}\u2009\u2013\u2009${trip.arrTime}",
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                            Text(
                              I18n.t(context, "duration_min", {"n": "${trip.durationMin}"}),
                              style: theme.textTheme.titleMedium,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text.rich(
                          TextSpan(children: facts),
                          style: theme.textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  // Reminders: one tap sets them, the next opens them.
                  Transform.translate(
                    offset: const Offset(8, -8),
                    child: IconButton(
                      icon: Icon(hasAlert ? Icons.notifications_active_rounded : Icons.notifications_none_rounded),
                      color: hasAlert ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                      tooltip: I18n.t(context, hasAlert ? "trip_reminder_active" : "trip_reminder_btn"),
                      onPressed: _following ? null : () => _toggleReminder(tracked),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 4,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (int i = 0; i < trip.legs.length; i++) ...[
                    if (trip.legs[i].isWalk)
                      Icon(Icons.directions_walk, size: 18, color: ios.secondaryLabel)
                    else
                      TransitBadge(text: trip.legs[i].name, typeCode: trip.legs[i].type, height: 22),
                    if (i < trip.legs.length - 1) Icon(Icons.chevron_right_rounded, size: 16, color: ios.tertiaryLabel),
                  ],
                ],
              ),
              // Where and when to board: the first ride's stop, platform and
              // how long until it leaves.
              if (firstRide != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.place_outlined, size: 16, color: ios.secondaryLabel),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        [
                          firstRide.origin.name,
                          if (firstRide.origin.track.isNotEmpty && firstRide.origin.track != "-")
                            "${I18n.t(context, "trip_platform")} ${firstRide.origin.track}",
                        ].join(" · "),
                        style: theme.textTheme.bodyMedium?.copyWith(color: ios.secondaryLabel),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (leavesIn != null)
                      Text(
                        leavesIn <= 0
                            ? I18n.t(context, "board_now")
                            : I18n.t(context, "trip_leaves_in", {"min": "$leavesIn"}),
                        style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
                      ),
                  ],
                ),
              ],

              // Expandable detail timeline, unfolding with an ease-out curve.
              AnimatedSize(
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: !_expanded
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(padding: EdgeInsets.symmetric(vertical: 14.0), child: Divider()),
                          // How the journey time splits between rides and walks.
                          if (legSegments.isNotEmpty) ...[
                            _buildLegProportionBar(context, legSegments),
                            const SizedBox(height: 16),
                          ],
                          for (int i = 0; i < trip.legs.length; i++) ...[
                            TripLegDetail(key: ValueKey(i), leg: trip.legs[i]),
                            // Show transfer buffer pill between motorized legs
                            for (final tr in risk.transfers)
                              if (tr.fromLegIndex == i) _buildInlineTransferBanner(context, tr),
                          ],
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              // Copy Trip Summary
                              _ActionTile(
                                icon: Icons.content_copy_rounded,
                                label: I18n.t(context, "trip_share_btn"),
                                onTap: () async {
                                  widget.onTripSelected?.call();
                                  final text = TripAnalysis.formatTripShareText(
                                    context: context,
                                    trip: widget.trip,
                                    origin: widget.origin,
                                    destination: widget.destination,
                                  );
                                  await Clipboard.setData(ClipboardData(text: text));
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(I18n.t(context, "trip_share_copied")),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                },
                              ),

                              // Add to Calendar
                              _ActionTile(
                                icon: Icons.calendar_month_outlined,
                                label: I18n.t(context, "trip_add_calendar"),
                                onTap: () async {
                                  widget.onTripSelected?.call();
                                  final ok = await CalendarService.addTripToCalendar(
                                    trip: widget.trip,
                                    origin: widget.origin,
                                    destination: widget.destination,
                                    lang: config.effectiveLanguage,
                                  );
                                  if (context.mounted) {
                                    if (ok) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(SnackBar(content: Text(I18n.t(context, "trip_calendar_success"))));
                                    } else {
                                      final permDenied = await CalendarService.isPermanentlyDenied();
                                      if (context.mounted) {
                                        if (permDenied) {
                                          showDialog(
                                            context: context,
                                            builder: (ctx) => AlertDialog(
                                              title: Text(I18n.t(ctx, "trip_calendar_perm_title")),
                                              content: Text(I18n.t(ctx, "trip_calendar_perm_body")),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.pop(ctx),
                                                  child: Text(I18n.t(ctx, "common_cancel")),
                                                ),
                                                FilledButton(
                                                  onPressed: () async {
                                                    Navigator.pop(ctx);
                                                    await openAppSettings();
                                                  },
                                                  child: Text(I18n.t(ctx, "trip_calendar_open_settings")),
                                                ),
                                              ],
                                            ),
                                          );
                                        } else {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(content: Text(I18n.t(context, "trip_calendar_error"))),
                                          );
                                        }
                                      }
                                    }
                                  }
                                },
                              ),

                              // Save to Favorites
                              _ActionTile(
                                icon: Icons.star_border_rounded,
                                label: I18n.t(context, "trip_save_fav"),
                                onTap: () {
                                  context.read<FavoritesStore>().addFavoriteTrip(widget.origin, widget.destination);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(I18n.t(context, "saved_to_fav")),
                                      duration: const Duration(seconds: 2),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLegProportionBar(BuildContext context, List<LegSegmentShare> segments) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 6,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < segments.length; i++) ...[
                Expanded(
                  flex: (segments[i].ratio * 1000).round().clamp(40, 1000),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: segments[i].isWalk ? ios.fillStrong : segments[i].color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                if (i < segments.length - 1) const SizedBox(width: 2),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          [
            for (final seg in segments)
              seg.isWalk
                  ? "${I18n.t(context, "trip_walk")} ${I18n.t(context, "duration_min", {"n": "${seg.durationMin}"})}"
                  : "${TransitBadgeHelper.parse(seg.leg.name, seg.leg.type).display} ${I18n.t(context, "duration_min", {"n": "${seg.durationMin}"})}",
          ].join("  ·  "),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildInlineTransferBanner(BuildContext context, LegTransferRisk tr) {
    final palette = StatusPalette.of(context);
    final ios = IosColors.of(context);
    final color = switch (tr.level) {
      TransferRiskLevel.high => palette.warn,
      _ => ios.secondaryLabel,
    };
    final text = [
      I18n.t(context, "transfer_detail_banner", {"station": tr.stationName, "min": "${tr.effectiveBufferMin}"}),
      if (tr.samePlatform) I18n.t(context, "transfer_same_platform"),
    ].join(" · ");

    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 14),
      child: Row(
        children: [
          Icon(Icons.directions_walk, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}

/// Square action button with the icon above the label, as in Apple Maps.
class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ActionTile({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    final color = theme.colorScheme.primary;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: ios.tertiaryGroupedBackground,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Column(
                children: [
                  Icon(icon, size: 20, color: color),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: color, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
