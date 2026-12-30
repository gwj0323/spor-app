import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../i18n/translations.dart';
import '../services/api_client.dart';
import '../services/notification_service.dart';
import '../services/trip_reminders.dart';
import '../services/trip_updates.dart';
import '../state/trip_alerts_store.dart';
import '../theme/status_palette.dart';
import 'ios.dart';
import 'trip_reminder_sheet.dart';

/// The trips the user set reminders for, at the top of the journey screen:
/// when the next reminder comes, or what is wrong. Tapping one opens it. While shown, it keeps the trips' times up to date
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
  bool _exact = true;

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkExact();
      _refresh();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _checkExact();
    _refresh(force: true);
  }

  /// Once exact alarms are allowed, what is scheduled is set again as exact.
  Future<void> _checkExact() async {
    final exact = await NotificationService().canBeExact();
    if (!mounted || exact == _exact) return;
    setState(() => _exact = exact);
    if (exact) await context.read<TripAlertsStore>().load(lang: context.read<AppConfig>().effectiveLanguage);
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
      await alerts.refresh(LiveTripUpdates(client), lang);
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

    return AnimatedSize(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: tracked.isEmpty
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
                      for (final t in tracked) _row(context, t, lang),
                      if (!_exact)
                        GroupedRow(
                          leading: Icon(Icons.warning_amber_rounded, color: StatusPalette.of(context).warn),
                          title: Text(I18n.t(context, "reminder_exact_title")),
                          trailing: TextButton(
                            onPressed: NotificationService().requestExact,
                            child: Text(I18n.t(context, "reminder_exact_open")),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }

  Widget _row(BuildContext context, TrackedTrip t, String lang) {
    final theme = Theme.of(context);
    final palette = StatusPalette.of(context);
    final now = DateTime.now();
    final problem = t.problem(now);
    final delay = TripReminders.departureDelay(t.trip, now);
    final next = t.plan(now, lang).where((r) => r.at.isAfter(now)).firstOrNull;

    return GroupedRow(
      leading: RowIcon(
        Icons.notifications_active_rounded,
        color: theme.colorScheme.primary,
        background: theme.colorScheme.primaryContainer,
      ),
      title: Text("${t.origin.name} → ${t.destination.name}", style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: "${t.trip.depTime}\u2009–\u2009${t.trip.arrTime}"),
            if (problem != null)
              TextSpan(
                text: " · ${problemText(context, t, problem)}",
                style: TextStyle(color: problem.breaksTrip ? palette.bad : palette.warn, fontWeight: FontWeight.w600),
              )
            else ...[
              if (delay >= 1)
                TextSpan(
                  text: " · +${I18n.t(context, "duration_min", {"n": "$delay"})}",
                  style: TextStyle(color: palette.warn, fontWeight: FontWeight.w600),
                ),
              if (next != null)
                TextSpan(
                  text:
                      " · ${I18n.t(context, "reminder_next", {"time": TripReminders.clock(next.at), "what": I18n.t(context, switch (next.kind) {
                        ReminderKind.leave => "reminder_kind_leave",
                        ReminderKind.change => "reminder_kind_change",
                        ReminderKind.arrive => "reminder_kind_arrive",
                      })})}",
                ),
            ],
          ],
        ),
      ),
      onTap: () => TripReminderSheet.show(context, t.key),
    );
  }
}
