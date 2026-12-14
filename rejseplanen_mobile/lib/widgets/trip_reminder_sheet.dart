import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons, CupertinoSlidingSegmentedControl;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';
import '../models/trip.dart';
import '../models/station.dart';
import '../config/app_config.dart';
import '../state/trip_alerts_store.dart';
import '../i18n/translations.dart';
import '../services/notification_service.dart';
import '../services/trip_reminders.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';
import 'ios.dart';

class TripReminderSheet extends StatefulWidget {
  final TripProposal trip;
  final Station origin;
  final Station destination;

  const TripReminderSheet({super.key, required this.trip, required this.origin, required this.destination});

  static Future<void> show(
    BuildContext context, {
    required TripProposal trip,
    required Station origin,
    required Station destination,
  }) {
    return showModalBottomSheet(
      sheetAnimationStyle: AppTheme.sheetAnimation,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TripReminderSheet(trip: trip, origin: origin, destination: destination),
    );
  }

  @override
  State<TripReminderSheet> createState() => _TripReminderSheetState();
}

class _TripReminderSheetState extends State<TripReminderSheet> with WidgetsBindingObserver {
  late ReminderPrefs _prefs;
  bool _hasPermission = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Show what was saved before. A new reminder starts with a reminder to
    // leave and get-off alerts; the live card only for a trip leaving soon.
    // The system permission prompt waits until the user actually saves.
    final saved = context.read<TripAlertsStore>().reminderPrefs(widget.trip.idx);
    _prefs = saved ?? ReminderPrefs(live: _leavesWithin(60));
    _checkPermission();
  }

  bool _leavesWithin(int minutes) {
    if (widget.trip.legs.isEmpty) return false;
    final now = DateTime.now();
    final dep = NotificationService.stopDateTime(widget.trip.legs.first.origin, now);
    return dep != null && dep.difference(now).inMinutes <= minutes;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermission();
  }

  Future<void> _checkPermission() async {
    final enabled = await NotificationService().areNotificationsEnabled();
    if (mounted) setState(() => _hasPermission = enabled);
  }

  static String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    final config = Provider.of<AppConfig>(context);
    final alerts = context.watch<TripAlertsStore>();
    final isActive = alerts.isTripReminderActive(widget.trip.idx);
    final saved = alerts.reminderPrefs(widget.trip.idx);
    final lang = config.effectiveLanguage;
    final now = DateTime.now();
    final plan = TripReminders.plan(
      trip: widget.trip,
      origin: widget.origin,
      destination: widget.destination,
      prefs: _prefs,
      now: now,
      lang: lang,
    );
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    // Nothing to save when the choice is what is already set.
    final unchanged = isActive && saved == _prefs;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: ios.groupedBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                padding: const EdgeInsets.fromLTRB(20, 0, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            I18n.t(context, "trip_reminder_sheet_title"),
                            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "${widget.origin.name} → ${widget.destination.name} · ${widget.trip.depTime} – ${widget.trip.arrTime}",
                            style: theme.textTheme.bodySmall?.copyWith(color: ios.secondaryLabel),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    CircleIconButton(
                      icon: CupertinoIcons.xmark,
                      size: 30,
                      tooltip: I18n.t(context, "a11y_close"),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_hasPermission) _permissionGroup(context),
                      SettingsGroup(
                        footer: I18n.t(context, "reminder_leave_desc"),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(I18n.t(context, "reminder_leave_title"), style: theme.textTheme.bodyLarge),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                            child: CupertinoSlidingSegmentedControl<int>(
                              groupValue: _prefs.leaveMinutes,
                              children: {
                                for (final m in ReminderPrefs.leaveOptions)
                                  m: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Text(
                                      m == 0
                                          ? I18n.t(context, "reminder_leave_off")
                                          : I18n.t(context, "reminder_leave_min", {"min": "$m"}),
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                                    ),
                                  ),
                              },
                              onValueChanged: (v) => setState(() => _prefs = _prefs.copyWith(leaveMinutes: v ?? 0)),
                            ),
                          ),
                        ],
                      ),
                      SettingsGroup(
                        footer: I18n.t(context, "reminder_alight_desc"),
                        children: [
                          SwitchRow(
                            title: I18n.t(context, "reminder_alight_title"),
                            value: _prefs.alight,
                            onChanged: (v) => setState(() => _prefs = _prefs.copyWith(alight: v)),
                          ),
                        ],
                      ),
                      SettingsGroup(
                        footer: [
                          I18n.t(context, "reminder_live_desc"),
                          if (isAndroid) I18n.t(context, "reminder_battery_tips"),
                        ].join(" "),
                        children: [
                          SwitchRow(
                            title: I18n.t(context, "reminder_live_title"),
                            value: _prefs.live,
                            onChanged: (v) => setState(() => _prefs = _prefs.copyWith(live: v)),
                          ),
                        ],
                      ),
                      SettingsGroup(
                        header: I18n.t(context, "reminder_plan_title"),
                        footer: I18n.t(context, "reminder_follow_delays"),
                        children: [
                          AnimatedSize(
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: Column(
                              children: [
                                if (plan.isEmpty)
                                  GroupedRow(
                                    title: Text(
                                      I18n.t(context, "reminder_plan_empty"),
                                      style: TextStyle(color: ios.secondaryLabel),
                                    ),
                                  ),
                                for (var i = 0; i < plan.length; i++) ...[
                                  if (i > 0) Divider(height: 0.5, indent: 74, color: ios.separator),
                                  _PlanRow(
                                    time: plan[i].isDue(now)
                                        ? I18n.t(context, "reminder_plan_now")
                                        : _clock(plan[i].at),
                                    title: plan[i].title,
                                    body: plan[i].body,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: _saving || unchanged || (!_prefs.any && !isActive) ? null : () => _save(config, alerts),
                  child: Text(
                    I18n.t(
                      context,
                      !_prefs.any && isActive
                          ? "reminder_cancel_btn"
                          : (isActive ? "reminder_update_btn" : "reminder_enable_btn"),
                    ),
                  ),
                ),
              ),
              if (isActive && _prefs.any)
                Center(
                  child: TextButton(
                    style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                    onPressed: _saving ? null : () => _cancel(alerts),
                    child: Text(I18n.t(context, "reminder_cancel_btn")),
                  ),
                )
              else
                const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget _permissionGroup(BuildContext context) {
    final theme = Theme.of(context);
    return SettingsGroup(
      footer: I18n.t(context, "reminder_perm_banner_desc"),
      children: [
        GroupedRow(
          leading: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 20, color: StatusPalette.of(context).warn),
          title: Text(I18n.t(context, "reminder_perm_banner_title")),
          trailing: Text(
            I18n.t(context, "reminder_perm_enable_btn"),
            style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.primary),
          ),
          onTap: () async {
            final granted = await NotificationService().requestPermission();
            if (!granted) await Geolocator.openAppSettings();
            await _checkPermission();
          },
        ),
      ],
    );
  }

  void _showPermissionDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(I18n.t(ctx, "reminder_perm_dialog_title")),
        content: Text(I18n.t(ctx, "reminder_perm_dialog_body")),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(I18n.t(ctx, "common_cancel"))),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await Geolocator.openAppSettings();
            },
            child: Text(I18n.t(ctx, "reminder_perm_open_settings")),
          ),
        ],
      ),
    );
  }

  Future<void> _save(AppConfig config, TripAlertsStore alerts) async {
    if (!_prefs.any) return _cancel(alerts);
    setState(() => _saving = true);
    final notifications = NotificationService();
    var granted = await notifications.areNotificationsEnabled();
    if (!granted) granted = await notifications.requestPermission();
    await _checkPermission();
    if (!granted) {
      if (mounted) {
        setState(() => _saving = false);
        _showPermissionDialog();
      }
      return;
    }

    final liveOk = await alerts.setReminders(
      trip: widget.trip,
      origin: widget.origin,
      destination: widget.destination,
      prefs: _prefs,
      lang: config.effectiveLanguage,
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final text = I18n.t(context, liveOk ? "reminder_enabled_snack" : "trip_ongoing_over_snack");
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  Future<void> _cancel(TripAlertsStore alerts) async {
    setState(() => _saving = true);
    await alerts.cancelReminders(widget.trip, origin: widget.origin, destination: widget.destination);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final text = I18n.t(context, "reminder_cancelled_snack");
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }
}

/// One notification in the preview: when it comes, and what it says.
class _PlanRow extends StatelessWidget {
  final String time;
  final String title;
  final String body;

  const _PlanRow({required this.time, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 46,
            child: Text(
              time,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(body, style: theme.textTheme.bodySmall?.copyWith(color: ios.secondaryLabel)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
