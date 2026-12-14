import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../i18n/translations.dart';
import '../services/api_client.dart';
import '../services/trip_reminders.dart';
import '../state/trip_alerts_store.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';
import 'ios.dart';
import 'trip_reminder_sheet.dart';

/// The trips the user set reminders for, at the top of the journey screen:
/// when the next reminder comes, or that the live card is on. Tapping one
/// opens its reminders. While shown, it keeps the trips' times up to date
/// (on start, when the app comes back, and every few minutes).
class UpcomingReminders extends StatefulWidget {
  const UpcomingReminders({super.key});

  @override
  State<UpcomingReminders> createState() => _UpcomingRemindersState();
}

class _UpcomingRemindersState extends State<UpcomingReminders> with WidgetsBindingObserver {
  static const Duration _refreshEvery = Duration(minutes: 2);
  Timer? _tick;
  DateTime? _lastRefresh;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Keeps "next reminder" current and picks up new delays.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() {});
      _refresh();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh(force: true);
  }

  Future<void> _refresh({bool force = false}) async {
    if (!mounted || _refreshing) return;
    final alerts = context.read<TripAlertsStore>();
    if (alerts.trackedTrips.isEmpty) return;
    final now = DateTime.now();
    if (!force && _lastRefresh != null && now.difference(_lastRefresh!) < _refreshEvery) return;
    final client = context.read<RejseplanenApiClient>();
    final lang = context.read<AppConfig>().effectiveLanguage;
    _refreshing = true;
    _lastRefresh = now;
    try {
      await alerts.refresh(
        (tracked) => TripReminders.searchAgain(client, tracked.trip, tracked.origin, tracked.destination),
        lang,
      );
    } catch (e) {
      debugPrint('[UpcomingReminders] refresh failed: $e');
    } finally {
      _refreshing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final alerts = context.watch<TripAlertsStore>();
    final lang = context.watch<AppConfig>().effectiveLanguage;
    final tracked = alerts.trackedTrips;
    final orphanLive = alerts.hasActiveOngoingTrip && !alerts.isTripReminderActive(alerts.activeOngoingTrip!.idx);

    return AnimatedSize(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: tracked.isEmpty && !orphanLive
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionTitle(I18n.t(context, "trip_reminders_upcoming")),
                  GroupedSection(
                    separatorIndent: 60,
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    children: [
                      for (final t in tracked) _row(context, alerts, t, lang),
                      if (orphanLive) _liveOnlyRow(context, alerts),
                    ],
                  ),
                ],
              ),
            ),
    );
  }

  Widget _row(BuildContext context, TripAlertsStore alerts, TrackedTrip t, String lang) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    final live = alerts.isOngoingTripActive(t.trip.idx);
    final now = DateTime.now();
    final next = TripReminders.plan(
      trip: t.trip,
      origin: t.origin,
      destination: t.destination,
      prefs: t.prefs,
      now: now,
      lang: lang,
    ).where((r) => r.at.isAfter(now)).firstOrNull;

    final String status;
    if (live) {
      status = I18n.t(context, "reminder_live_on");
    } else if (next != null) {
      final kind = switch (next.kind) {
        ReminderKind.leave => "reminder_kind_leave",
        ReminderKind.change => "reminder_kind_change",
        ReminderKind.arrive => "reminder_kind_arrive",
      };
      status = I18n.t(context, "reminder_next", {
        "time": "${next.at.hour.toString().padLeft(2, '0')}:${next.at.minute.toString().padLeft(2, '0')}",
        "what": I18n.t(context, kind),
      });
    } else {
      status = I18n.t(context, "reminder_all_sent");
    }
    final delay = TripReminders.departureDelay(t.trip, now);
    final cancelled = t.trip.hasCancelledLeg;
    final palette = StatusPalette.of(context);

    return GroupedRow(
      leading: RowIcon(
        live ? CupertinoIcons.location_fill : CupertinoIcons.bell_fill,
        color: live ? Colors.white : theme.colorScheme.primary,
        background: live ? palette.good : theme.colorScheme.primaryContainer,
      ),
      title: Text("${t.origin.name} → ${t.destination.name}", style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: "${t.trip.depTime}\u2009–\u2009${t.trip.arrTime} · "),
            if (cancelled)
              TextSpan(
                text: "${I18n.t(context, "status_part_cancelled")} · ",
                style: TextStyle(color: palette.bad, fontWeight: FontWeight.w600),
              )
            else if (delay >= 1)
              TextSpan(
                text: "+${I18n.t(context, "duration_min", {"n": "$delay"})} · ",
                style: TextStyle(color: palette.warn, fontWeight: FontWeight.w600),
              ),
            TextSpan(text: status),
          ],
        ),
        style: theme.textTheme.bodySmall?.copyWith(color: ios.secondaryLabel),
      ),
      chevron: true,
      onTap: () => TripReminderSheet.show(context, trip: t.trip, origin: t.origin, destination: t.destination),
    );
  }

  /// A live card started by an older version, without reminders.
  Widget _liveOnlyRow(BuildContext context, TripAlertsStore alerts) {
    return GroupedRow(
      leading: RowIcon(CupertinoIcons.location_fill, color: Colors.white, background: StatusPalette.of(context).good),
      title: Text("${alerts.activeOngoingOrigin?.name} → ${alerts.activeOngoingDest?.name}"),
      subtitle: Text(I18n.t(context, "reminder_live_on")),
      trailing: CircleIconButton(
        icon: CupertinoIcons.xmark,
        size: 30,
        tooltip: I18n.t(context, "trip_ongoing_stop"),
        onPressed: alerts.stopOngoingTrip,
      ),
    );
  }
}
