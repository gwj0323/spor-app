import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../i18n/translations.dart';
import '../models/trip.dart';
import '../services/smart/trip_times.dart';
import '../services/trip_reminders.dart';
import '../state/trip_alerts_store.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';
import 'ios.dart';
import 'trip_leg_detail.dart';

/// A trip with reminders: what is wrong with it, if anything, when to leave,
/// and its rides. Changes take effect at once.
class TripReminderSheet extends StatelessWidget {
  final String tripKey;

  const TripReminderSheet({super.key, required this.tripKey});

  static Future<void> show(BuildContext context, String tripKey) => showModalBottomSheet<void>(
    sheetAnimationStyle: AppTheme.sheetAnimation,
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => TripReminderSheet(tripKey: tripKey),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final alerts = context.watch<TripAlertsStore>();
    final lang = context.watch<AppConfig>().effectiveLanguage;
    final tracked = alerts.byKey(tripKey);
    // Gone once the trip is over or its reminders are turned off.
    if (tracked == null) return const SizedBox(width: double.infinity, height: 80);
    final now = DateTime.now();
    final trip = tracked.trip;
    final problem = tracked.problem(now);
    final times = TripTimes.of(trip, now);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "${tracked.origin.name} → ${tracked.destination.name}",
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  "${times.leave == null ? trip.depTime : TripTimes.clock(times.leave!)}\u2009–\u2009${times.arrive == null ? trip.arrTime : TripTimes.clock(times.arrive!)}",
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (problem != null) _ProblemBox(tracked: tracked, problem: problem, lang: lang),
          _LeaveRow(tracked: tracked, lang: lang, now: now),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, leg) in TripTimes.legs(trip, now).indexed) TripLegDetail(key: ValueKey(i), leg: leg),
              ],
            ),
          ),
          Center(
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
              onPressed: () {
                final messenger = ScaffoldMessenger.of(context);
                final text = I18n.tr("reminder_cancelled_snack", lang);
                Navigator.pop(context);
                alerts.unfollow(tripKey);
                messenger.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
              },
              child: Text(I18n.t(context, "reminder_cancel_btn")),
            ),
          ),
        ],
      ),
    );
  }
}

/// The time to leave, with buttons to move it by a minute.
class _LeaveRow extends StatelessWidget {
  final TrackedTrip tracked;
  final String lang;
  final DateTime now;

  const _LeaveRow({required this.tracked, required this.lang, required this.now});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final departure = TripReminders.departure(tracked.trip, now);
    if (departure == null || !departure.isAfter(now)) return const SizedBox.shrink();
    final prefs = tracked.prefs;
    final alerts = context.read<TripAlertsStore>();
    final leave = departure.subtract(Duration(minutes: prefs.lead));
    void move(int minutes) =>
        alerts.setPrefs(tracked.key, prefs.copyWith(lead: prefs.lead + minutes, auto: false), lang);

    return GroupedSection(
      color: theme.colorScheme.surfaceContainer,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "${I18n.t(context, "reminder_leave_at")} ${TripReminders.clock(leave)}",
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      I18n.t(context, prefs.walk == null ? "reminder_leave_fixed" : "reminder_leave_walk", {
                        "walk": "${prefs.walk ?? 0}",
                        "min": "${prefs.lead}",
                      }),
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.remove_rounded),
                tooltip: I18n.t(context, "reminder_leave_earlier"),
                onPressed: prefs.lead < ReminderPrefs.maxLead ? () => move(1) : null,
              ),
              IconButton(
                icon: const Icon(Icons.add_rounded),
                tooltip: I18n.t(context, "reminder_leave_later"),
                onPressed: prefs.lead > ReminderPrefs.minLead ? () => move(-1) : null,
              ),
            ],
          ),
        ),
        if (!prefs.auto)
          GroupedRow(
            title: Text(I18n.t(context, "reminder_leave_reset"), style: TextStyle(color: theme.colorScheme.primary)),
            onTap: () => alerts.setPrefs(
              tracked.key,
              prefs.copyWith(
                lead: prefs.walk == null ? ReminderPrefs.defaultLead : prefs.walk! + ReminderPrefs.spare,
                auto: true,
              ),
              lang,
            ),
          ),
      ],
    );
  }
}

class _ProblemBox extends StatelessWidget {
  final TrackedTrip tracked;
  final TripProblem problem;
  final String lang;

  const _ProblemBox({required this.tracked, required this.problem, required this.lang});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = StatusPalette.of(context);
    final alt = problem.breaksTrip ? tracked.alternative : null;
    final altRide = alt == null ? null : TripReminders.rides(alt).elementAtOrNull(problem.ride);
    String time(TripStop stop) => stop.rtTime.isNotEmpty ? stop.rtTime : stop.time;

    return GroupedSection(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                problemText(context, tracked, problem),
                style: theme.textTheme.titleMedium?.copyWith(color: problem.breaksTrip ? palette.bad : palette.warn),
              ),
              if (alt != null && altRide != null) ...[
                const SizedBox(height: 4),
                Text(
                  I18n.t(context, "reminder_alt", {
                    "line": altRide.name,
                    "time": time(altRide.origin),
                    "arrive": time(alt.legs.last.destination),
                  }),
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: () => _use(context), child: Text(I18n.t(context, "reminder_alt_use"))),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _use(BuildContext context) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await context.read<TripAlertsStore>().useAlternative(tracked.key, lang);
    if (navigator.mounted) navigator.pop();
    messenger.showSnackBar(
      SnackBar(content: Text(I18n.tr("reminder_alt_used", lang)), duration: const Duration(seconds: 2)),
    );
  }
}

/// One line on what is wrong with a followed trip.
String problemText(BuildContext context, TrackedTrip tracked, TripProblem problem) => I18n.t(
  context,
  switch (problem.kind) {
    ProblemKind.cancelled => "reminder_problem_cancelled",
    ProblemKind.missed => "reminder_problem_missed",
    ProblemKind.tight => "reminder_problem_tight",
  },
  {"line": TripReminders.rides(tracked.trip)[problem.ride].name, "gap": "${problem.gap}"},
);
