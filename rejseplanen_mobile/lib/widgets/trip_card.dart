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
import 'trip_bar.dart';
import 'trip_insights.dart';
import 'trip_leg_detail.dart';
import 'trip_follow.dart';
import 'trip_reminder_sheet.dart';
import '../services/api/hafas_parser.dart';
import '../services/calendar_service.dart';
import '../services/smart/trip_times.dart';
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

  /// Shown on the map: gets a tinted background.
  final bool selected;

  /// Called on every tap, to show the trip on the map.
  final VoidCallback? onTap;

  const TripCard({
    super.key,
    required this.trip,
    required this.origin,
    required this.destination,
    this.isSmartPick = false,
    this.smartReasonKey,
    this.transferRisk,
    this.onTripSelected,
    this.selected = false,
    this.onTap,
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
    final ios = IosColors.of(context);
    final palette = StatusPalette.of(context);
    final firstRide = trip.legs.where((l) => !l.isWalk).firstOrNull;
    final now = DateTime.now();
    // The minutes count down to the first time on the right: when to set out,
    // which is before the ride leaves if there is a walk first.
    final times = TripTimes.of(trip, now);
    final legs = TripTimes.legs(trip, now);
    final leavesInRaw = times.minutesLeft(now);
    final missed = times.missed(now);
    final depTime = times.leave == null ? trip.depTime : TripTimes.clock(times.leave!);
    final arrTime = times.arrive == null ? trip.arrTime : TripTimes.clock(times.arrive!);
    // Only worth saying for the next hour.
    final leavesIn = leavesInRaw != null && leavesInRaw >= 0 && leavesInRaw <= 60 ? leavesInRaw : null;
    // Only a change that is really tight is worth colour.
    final riskVisible = risk.overallLevel == TransferRiskLevel.high;

    final delay = firstRide == null
        ? 0
        : HafasParser.delayMinutes(
            time: firstRide.origin.time,
            date: firstRide.origin.date,
            rtTime: firstRide.origin.rtTime.isNotEmpty ? firstRide.origin.rtTime : firstRide.origin.time,
            rtDate: firstRide.origin.rtDate.isNotEmpty ? firstRide.origin.rtDate : firstRide.origin.date,
          );
    final boardAt = firstRide == null ? null : NotificationService.stopDateTime(firstRide.origin, now);
    final rideGone = boardAt != null && (boardAt.difference(now).inSeconds / 60).ceil() < 0;
    // Under the bar, on the right: only what is worth a second look.
    final (String, Color)? notice = trip.hasCancelledLeg
        ? (I18n.t(context, "status_part_cancelled"), palette.bad)
        : missed
        ? (I18n.t(context, times.walksFirst && !rideGone ? "smart_too_late" : "trip_gone"), ios.secondaryLabel)
        : delay > 0
        ? (I18n.t(context, "board_late", {"min": "$delay"}), palette.warn)
        : riskVisible
        ? (I18n.t(context, "transfer_risk_high", {"min": "${risk.minEffectiveBufferMin}"}), palette.warn)
        : hasAlert
        ? (I18n.t(context, "trip_reminder_active"), palette.good)
        : null;
    final big = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w700,
      height: 1.15,
      color: missed ? ios.secondaryLabel : null,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Material(
      color: widget.selected ? theme.colorScheme.surfaceContainer : theme.colorScheme.surface,
      child: InkWell(
        onTap: () {
          final willExpand = !_expanded;
          setState(() {
            _expanded = willExpand;
          });
          widget.onTap?.call();
          if (willExpand) {
            widget.onTripSelected?.call();
          }
        },
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Minutes until it leaves are what people look for first.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      if (leavesIn == null)
                        Text(depTime, style: big)
                      else if (leavesIn == 0)
                        Text(I18n.t(context, "board_now"), style: big)
                      else
                        BigMinutes("trip_in_min", leavesIn),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: "$depTime\u2009\u2013\u2009$arrTime",
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: missed ? ios.secondaryLabel : null,
                                ),
                              ),
                              TextSpan(
                                text:
                                    "   ${I18n.t(context, "duration_min", {"n": "${times.minutes ?? trip.durationMin}"})}",
                              ),
                            ],
                          ),
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: ios.secondaryLabel,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      // Room for the bell.
                      const SizedBox(width: 36),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Opacity(
                    opacity: missed ? 0.45 : 1,
                    child: TripBar(trip: trip),
                  ),
                  if (firstRide != null) ...[
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            [
                              firstRide.origin.name,
                              if (firstRide.origin.track.isNotEmpty && firstRide.origin.track != "-")
                                "${I18n.t(context, "trip_platform")} ${firstRide.origin.track}",
                            ].join(" · "),
                            style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (notice != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            notice.$1,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 13,
                              color: notice.$2,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],

                  TripInsights(trip: trip),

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
                              for (int i = 0; i < trip.legs.length; i++) ...[
                                TripLegDetail(key: ValueKey(i), leg: legs[i]),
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
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(content: Text(I18n.t(context, "trip_calendar_success"))),
                                          );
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
            // Reminders: one tap sets them, the next opens them. On top of the
            // card, so its touch target does not push the bar down.
            Positioned(
              top: 6,
              right: 8,
              child: IconButton(
                icon: Icon(hasAlert ? Icons.notifications_active_rounded : Icons.notifications_none_rounded),
                color: hasAlert ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                tooltip: I18n.t(context, hasAlert ? "trip_reminder_active" : "trip_reminder_btn"),
                onPressed: _following ? null : () => _toggleReminder(tracked),
              ),
            ),
          ],
        ),
      ),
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
