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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trip = widget.trip;
    final config = Provider.of<AppConfig>(context);
    final alerts = context.watch<TripAlertsStore>();
    final hasAlert = alerts.isTripReminderActive(trip.idx) || alerts.isOngoingTripActive(trip.idx);
    final risk = widget.transferRisk ?? TripAnalysis.analyzeTransferRisk(trip);

    final ios = IosColors.of(context);
    final palette = StatusPalette.of(context);
    final riskVisible = risk.overallLevel == TransferRiskLevel.high || risk.overallLevel == TransferRiskLevel.medium;

    // One quiet line of facts under the times: changes, then anything worth
    // a second look (a tight change, an active reminder, the suggestion).
    final facts = <InlineSpan>[
      TextSpan(
        text: trip.changes == 0
            ? I18n.t(context, "trip_direct")
            : I18n.t(context, "trip_changes_n", {"n": "${trip.changes}"}),
      ),
      if (riskVisible)
        TextSpan(
          text:
              " · ${I18n.t(context, risk.overallLevel == TransferRiskLevel.high ? "transfer_risk_high" : "transfer_risk_medium", {"min": "${risk.minEffectiveBufferMin}"})}",
          style: TextStyle(
            color: risk.overallLevel == TransferRiskLevel.high ? palette.bad : palette.warn,
            fontWeight: FontWeight.w500,
          ),
        ),
      if (hasAlert)
        TextSpan(
          text: " · ${I18n.t(context, "trip_reminder_active")}",
          style: TextStyle(color: palette.good, fontWeight: FontWeight.w500),
        ),
      if (widget.isSmartPick)
        TextSpan(
          text: " · ${I18n.t(context, "smart_pick_badge")}",
          style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w500),
        ),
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
