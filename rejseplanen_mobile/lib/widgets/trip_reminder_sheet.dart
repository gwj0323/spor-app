import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';
import '../models/trip.dart';
import '../models/station.dart';
import '../config/app_config.dart';
import '../state/trip_alerts_store.dart';
import '../i18n/translations.dart';
import '../services/notification_service.dart';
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
  bool _enableDep = true;
  int _depMinutes = 10;

  bool _enableTransfer = true;

  bool _enableArr = true;
  int _arrMinutes = 5;

  bool _enableOngoingCard = true;

  bool _testing = false;
  bool _hasPermission = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Show what was saved before; otherwise start from the defaults. The
    // system permission prompt waits until the user actually saves.
    final alerts = context.read<TripAlertsStore>();
    final saved = alerts.reminderPrefs(widget.trip.idx);
    if (saved != null) {
      _enableDep = saved.departure;
      _depMinutes = saved.departureMinutes;
      _enableTransfer = saved.transfer;
      _enableArr = saved.arrival;
      _arrMinutes = saved.arrivalMinutes;
    }
    // The live card is on by default only for a trip that leaves soon.
    _enableOngoingCard = alerts.isOngoingTripActive(widget.trip.idx) || (saved == null && _leavesWithin(60));
    _checkPermission();
  }

  bool _leavesWithin(int minutes) {
    if (widget.trip.legs.isEmpty) return false;
    final now = DateTime.now();
    final dep = NotificationService.stopDateTime(widget.trip.legs.first.origin, now);
    return dep != null && dep.difference(now).inMinutes <= minutes;
  }

  bool get _anyReminder => _enableDep || (_enableTransfer && widget.trip.changes > 0) || _enableArr;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermission();
    }
  }

  Future<void> _checkPermission() async {
    final enabled = await NotificationService().areNotificationsEnabled();
    if (mounted) {
      setState(() {
        _hasPermission = enabled;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    final config = Provider.of<AppConfig>(context);
    final alerts = context.watch<TripAlertsStore>();
    final isAlreadyActive = alerts.isTripReminderActive(widget.trip.idx);

    List<(int, String)> minuteOptions(List<int> values) => [
      for (final m in values) (m, I18n.t(context, "reminder_min_$m")),
    ];

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: ios.groupedBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom + 24),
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
                              style: theme.textTheme.bodySmall,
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

                if (!_hasPermission)
                  SettingsGroup(
                    footer: I18n.t(context, "reminder_perm_banner_desc"),
                    children: [
                      GroupedRow(
                        leading: Icon(
                          CupertinoIcons.exclamationmark_triangle_fill,
                          size: 20,
                          color: StatusPalette.of(context).warn,
                        ),
                        title: Text(I18n.t(context, "reminder_perm_banner_title")),
                        trailing: Text(
                          I18n.t(context, "reminder_perm_enable_btn"),
                          style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.primary),
                        ),
                        onTap: () async {
                          final granted = await NotificationService().requestPermission();
                          if (!granted) {
                            await Geolocator.openAppSettings();
                          }
                          await _checkPermission();
                        },
                      ),
                    ],
                  ),

                SettingsGroup(
                  footer: I18n.t(context, "reminder_dep_desc"),
                  children: [
                    SwitchRow(
                      title: I18n.t(context, "reminder_dep_title"),
                      value: _enableDep,
                      onChanged: (v) => setState(() => _enableDep = v),
                    ),
                    if (_enableDep)
                      MenuRow<int>(
                        title: I18n.t(context, "reminder_when"),
                        value: _depMinutes,
                        options: minuteOptions([5, 10, 15]),
                        onSelected: (m) => setState(() => _depMinutes = m),
                      ),
                  ],
                ),

                if (widget.trip.changes > 0)
                  SettingsGroup(
                    footer: I18n.t(context, "reminder_transfer_desc"),
                    children: [
                      SwitchRow(
                        title:
                            "${I18n.t(context, "reminder_transfer_title")} · ${I18n.t(context, "reminder_transfer_count", {"count": "${widget.trip.changes}"})}",
                        value: _enableTransfer,
                        onChanged: (v) => setState(() => _enableTransfer = v),
                      ),
                    ],
                  ),

                SettingsGroup(
                  footer: I18n.t(context, "reminder_arr_desc"),
                  children: [
                    SwitchRow(
                      title: I18n.t(context, "reminder_arr_title"),
                      value: _enableArr,
                      onChanged: (v) => setState(() => _enableArr = v),
                    ),
                    if (_enableArr)
                      MenuRow<int>(
                        title: I18n.t(context, "reminder_when"),
                        value: _arrMinutes,
                        options: minuteOptions([3, 5, 10]),
                        onSelected: (m) => setState(() => _arrMinutes = m),
                      ),
                  ],
                ),

                SettingsGroup(
                  footer:
                      "${I18n.t(context, "trip_ongoing_banner_desc")}\n\n${I18n.t(context, "reminder_battery_tips")}",
                  children: [
                    SwitchRow(
                      title: I18n.t(context, "trip_ongoing_start"),
                      value: _enableOngoingCard,
                      onChanged: (v) => setState(() => _enableOngoingCard = v),
                    ),
                  ],
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: (_anyReminder || _enableOngoingCard) || isAlreadyActive
                        ? () => _handleConfirmReminders(config, alerts)
                        : null,
                    child: Text(I18n.t(context, isAlreadyActive ? "reminder_update_btn" : "reminder_enable_btn")),
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: TextButton(
                    onPressed: _testing ? null : _handleTestNotification,
                    child: Text(I18n.t(context, "reminder_test_btn")),
                  ),
                ),
                if (isAlreadyActive)
                  Center(
                    child: TextButton(
                      style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                      onPressed: () => _handleCancelReminders(alerts),
                      child: Text(I18n.t(context, "reminder_cancel_btn")),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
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

  Future<void> _handleTestNotification() async {
    setState(() => _testing = true);
    final notificationService = NotificationService();
    final testTitle = I18n.t(context, "reminder_test_title");
    final testBody = I18n.t(context, "reminder_test_body");

    // 1. Verify or prompt permission first
    bool granted = await notificationService.areNotificationsEnabled();
    if (!granted) {
      granted = await notificationService.requestPermission();
    }
    await _checkPermission();

    if (!granted) {
      if (mounted) {
        setState(() => _testing = false);
        _showPermissionDialog();
      }
      return;
    }

    await notificationService.showInstantNotification(id: 999, title: testTitle, body: testBody);
    if (mounted) {
      setState(() => _testing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(I18n.t(context, "reminder_test_sent")),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _handleConfirmReminders(AppConfig config, TripAlertsStore alerts) async {
    final notificationService = NotificationService();

    // Verify or prompt permission first
    bool granted = await notificationService.areNotificationsEnabled();
    if (!granted) {
      granted = await notificationService.requestPermission();
    }
    await _checkPermission();

    if (!granted) {
      if (mounted) {
        _showPermissionDialog();
      }
      return;
    }

    final lang = config.effectiveLanguage;
    if (!_anyReminder && !_enableOngoingCard) {
      await _handleCancelReminders(alerts);
      return;
    }
    await alerts.enableReminders(
      trip: widget.trip,
      origin: widget.origin,
      destination: widget.destination,
      lang: lang,
      departure: _enableDep,
      departureAdvanceMinutes: _depMinutes,
      transfer: _enableTransfer,
      arrival: _enableArr,
      arrivalAdvanceMinutes: _arrMinutes,
    );

    var ongoingStarted = true;
    if (_enableOngoingCard) {
      ongoingStarted = await alerts.startOngoingTrip(widget.trip, widget.origin, widget.destination, lang);
    } else if (alerts.isOngoingTripActive(widget.trip.idx)) {
      await alerts.stopOngoingTrip();
    }

    if (mounted && !ongoingStarted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(I18n.t(context, "trip_ongoing_over_snack")), behavior: SnackBarBehavior.floating),
      );
    }

    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(I18n.t(context, "reminder_enabled_snack")), duration: const Duration(seconds: 3)),
      );
    }
  }

  Future<void> _handleCancelReminders(TripAlertsStore alerts) async {
    await alerts.cancelReminders(widget.trip, origin: widget.origin, destination: widget.destination);

    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(I18n.t(context, "reminder_cancelled_snack")),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }
}
