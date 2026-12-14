import 'package:material_ui/material_ui.dart';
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
import 'trip_reminder_sheet.dart';
import '../services/calendar_service.dart';
import '../services/smart_transit_service.dart';
import 'package:permission_handler/permission_handler.dart';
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final trip = widget.trip;
    final config = Provider.of<AppConfig>(context);
    final alerts = context.watch<TripAlertsStore>();
    final hasAlert = alerts.isTripReminderActive(trip.idx) || alerts.isOngoingTripActive(trip.idx);
    final risk = widget.transferRisk ?? TripAnalysis.analyzeTransferRisk(trip);
    final legSegments = TripAnalysis.computeLegSegments(trip);

    return Card(
      elevation: widget.isSmartPick ? 2 : 1,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: widget.isSmartPick
            ? BorderSide(color: theme.colorScheme.primary.withValues(alpha: isDark ? 0.55 : 0.45), width: 1.4)
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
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
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Smart Pick Header Banner (if top ranked by on-device ML model)
              if (widget.isSmartPick) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        theme.colorScheme.primary.withValues(alpha: isDark ? 0.24 : 0.14),
                        theme.colorScheme.primaryContainer.withValues(alpha: isDark ? 0.15 : 0.30),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.28), width: 0.8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bolt, size: 15, color: theme.colorScheme.primary),
                      const SizedBox(width: 4),
                      Text(
                        I18n.t(context, "smart_pick_badge"),
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
                      ),
                      if (widget.smartReasonKey != null) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            "·",
                            style: TextStyle(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            I18n.t(context, widget.smartReasonKey!),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              // Top Row: Times, Duration, Transfers
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(trip.depTime, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6.0),
                    child: Icon(Icons.arrow_forward, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  Text(trip.arrTime, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  // Duration chip
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      "${trip.durationMin} min",
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.colorScheme.primary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Changes count
                  Text(
                    trip.changes == 0
                        ? I18n.t(context, "trip_direct")
                        : "${trip.changes} ${I18n.t(context, "trip_changes")}",
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),

              // Status & Transfer Warning Row (only show transfer badge when tight/high risk)
              if (risk.overallLevel == TransferRiskLevel.high ||
                  risk.overallLevel == TransferRiskLevel.medium ||
                  hasAlert) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (risk.overallLevel == TransferRiskLevel.high || risk.overallLevel == TransferRiskLevel.medium)
                      _buildTransferRiskChip(context, risk),
                    if (hasAlert)
                      _buildActiveStatusBadge(
                        icon: Icons.notifications_active,
                        label: I18n.t(context, "trip_reminder_active"),
                        color: StatusPalette.of(context).good,
                      ),
                  ],
                ),
              ],

              const SizedBox(height: 12),

              // Badges row for all transit legs
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (int i = 0; i < trip.legs.length; i++) ...[
                    if (trip.legs[i].isWalk)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.directions_walk, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          const SizedBox(width: 2),
                          Text(
                            I18n.t(context, "trip_walk"),
                            style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                        ],
                      )
                    else
                      TransitBadge(text: trip.legs[i].name, typeCode: trip.legs[i].type),
                    if (i < trip.legs.length - 1)
                      Icon(Icons.chevron_right, size: 16, color: Theme.of(context).colorScheme.outline),
                  ],
                ],
              ),

              // Visual Leg Proportion Bar
              if (legSegments.isNotEmpty) ...[const SizedBox(height: 10), _buildLegProportionBar(context, legSegments)],

              // Expandable Detail Timeline
              if (_expanded) ...[
                const Padding(padding: EdgeInsets.symmetric(vertical: 12.0), child: Divider(height: 1)),
                Text(
                  I18n.t(context, "trip_step_by_step"),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                for (int i = 0; i < trip.legs.length; i++) ...[
                  TripLegDetail(key: ValueKey(i), leg: trip.legs[i]),
                  // Show transfer buffer pill between motorized legs
                  for (final tr in risk.transfers)
                    if (tr.fromLegIndex == i) _buildInlineTransferBanner(context, tr),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // 1. Unified Trip Reminders & Live Status Sheet
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: hasAlert
                            ? StatusPalette.of(context).good.withValues(alpha: 0.15)
                            : theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                        foregroundColor: hasAlert ? StatusPalette.of(context).good : theme.colorScheme.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      icon: Icon(hasAlert ? Icons.notifications_active : Icons.notifications_outlined, size: 17),
                      label: Text(
                        hasAlert ? I18n.t(context, "trip_reminder_active") : I18n.t(context, "trip_reminder_btn"),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                      onPressed: () {
                        widget.onTripSelected?.call();
                        TripReminderSheet.show(
                          context,
                          trip: widget.trip,
                          origin: widget.origin,
                          destination: widget.destination,
                        );
                      },
                    ),

                    // 2. Copy Trip Summary
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                      icon: const Icon(Icons.share_outlined, size: 16),
                      label: Text(
                        I18n.t(context, "trip_share_btn"),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                      onPressed: () async {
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

                    // 5. Add to Calendar
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                      icon: const Icon(Icons.calendar_month_outlined, size: 17),
                      label: Text(
                        I18n.t(context, "trip_add_calendar"),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                      onPressed: () async {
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
                                    title: Row(
                                      children: [
                                        const Icon(Icons.calendar_today, color: Colors.amber),
                                        const SizedBox(width: 8),
                                        Expanded(child: Text(I18n.t(ctx, "trip_calendar_perm_title"))),
                                      ],
                                    ),
                                    content: Text(I18n.t(ctx, "trip_calendar_perm_body")),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: Text(I18n.t(ctx, "common_cancel")),
                                      ),
                                      FilledButton.icon(
                                        icon: const Icon(Icons.settings, size: 16),
                                        onPressed: () async {
                                          Navigator.pop(ctx);
                                          await openAppSettings();
                                        },
                                        label: Text(I18n.t(ctx, "trip_calendar_open_settings")),
                                      ),
                                    ],
                                  ),
                                );
                              } else {
                                ScaffoldMessenger.of(
                                  context,
                                ).showSnackBar(SnackBar(content: Text(I18n.t(context, "trip_calendar_error"))));
                              }
                            }
                          }
                        }
                      },
                    ),

                    // 6. Save to Favorites
                    TextButton.icon(
                      icon: const Icon(Icons.star_border, size: 17),
                      label: Text(I18n.t(context, "trip_save_fav"), style: const TextStyle(fontSize: 12)),
                      onPressed: () {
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveStatusBadge({required IconData icon, required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildTransferRiskChip(BuildContext context, TransferRiskSummary risk) {
    Color bg;
    Color border;
    Color fg;
    IconData icon;
    String text;

    switch (risk.overallLevel) {
      case TransferRiskLevel.high:
        bg = StatusPalette.of(context).bad.withValues(alpha: 0.12);
        border = StatusPalette.of(context).bad.withValues(alpha: 0.4);
        fg = StatusPalette.of(context).bad;
        icon = Icons.warning_amber_rounded;
        text = I18n.t(context, "transfer_risk_high", {"min": "${risk.minEffectiveBufferMin}"});
        break;
      case TransferRiskLevel.medium:
        bg = StatusPalette.of(context).warn.withValues(alpha: 0.12);
        border = StatusPalette.of(context).warn.withValues(alpha: 0.4);
        fg = StatusPalette.of(context).warn;
        icon = Icons.schedule;
        text = I18n.t(context, "transfer_risk_medium", {"min": "${risk.minEffectiveBufferMin}"});
        break;
      case TransferRiskLevel.low:
      case TransferRiskLevel.none:
        bg = StatusPalette.of(context).good.withValues(alpha: 0.10);
        border = StatusPalette.of(context).good.withValues(alpha: 0.35);
        fg = StatusPalette.of(context).good;
        icon = Icons.check_circle_outline;
        text = I18n.t(context, "transfer_risk_low", {"min": "${risk.minEffectiveBufferMin}"});
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: fg),
          const SizedBox(width: 3),
          Text(
            text,
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: fg),
          ),
        ],
      ),
    );
  }

  Widget _buildLegProportionBar(BuildContext context, List<LegSegmentShare> segments) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 6,
            child: Row(
              children: [
                for (int i = 0; i < segments.length; i++) ...[
                  Expanded(
                    flex: (segments[i].ratio * 1000).round().clamp(40, 1000),
                    child: Container(
                      color: segments[i].isWalk
                          ? Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.45)
                          : segments[i].color,
                    ),
                  ),
                  if (i < segments.length - 1) const SizedBox(width: 2),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 2,
          children: [
            for (final seg in segments)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: seg.isWalk ? Colors.grey : seg.color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    seg.isWalk ? "🚶 ${seg.label}" : seg.label,
                    style: TextStyle(
                      fontSize: 10,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildInlineTransferBanner(BuildContext context, LegTransferRisk tr) {
    final isHigh = tr.level == TransferRiskLevel.high;
    final isMed = tr.level == TransferRiskLevel.medium;
    final palette = StatusPalette.of(context);
    final color = isHigh ? palette.bad : (isMed ? palette.warn : palette.good);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(
            isHigh
                ? Icons.warning_amber_rounded
                : (isMed ? Icons.transfer_within_a_station : Icons.check_circle_outline),
            size: 15,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              I18n.t(context, "transfer_detail_banner", {"station": tr.stationName, "min": "${tr.effectiveBufferMin}"}),
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color),
            ),
          ),
          if (tr.samePlatform)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: StatusPalette.of(context).good.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                I18n.t(context, "transfer_same_platform"),
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: StatusPalette.of(context).good),
              ),
            ),
        ],
      ),
    );
  }
}
