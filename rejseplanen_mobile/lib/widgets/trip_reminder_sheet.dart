import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';
import '../models/trip.dart';
import '../models/station.dart';
import '../config/app_config.dart';
import '../state/trip_alerts_store.dart';
import '../i18n/translations.dart';
import '../services/notification_service.dart';
import '../theme/status_palette.dart';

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
    _checkPermission();
    // Prompt for notification permission as soon as user opens reminder sheet
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final enabled = await NotificationService().areNotificationsEnabled();
      if (!enabled) {
        await NotificationService().requestPermission();
        await _checkPermission();
      }
    });
  }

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
    final config = Provider.of<AppConfig>(context);
    final alerts = context.watch<TripAlertsStore>();
    final isAlreadyActive = alerts.isTripReminderActive(widget.trip.idx);

    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(top: 16, left: 20, right: 20, bottom: MediaQuery.of(context).viewInsets.bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.notifications_active, color: theme.colorScheme.primary, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        I18n.t(context, "trip_reminder_sheet_title"),
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        "${widget.origin.name} → ${widget.destination.name} (${widget.trip.depTime} - ${widget.trip.arrTime})",
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (isAlreadyActive)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: StatusPalette.of(context).goodContainer,
                      border: Border.all(color: Colors.green.shade300),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle, size: 14, color: StatusPalette.of(context).good),
                        const SizedBox(width: 4),
                        Text(
                          I18n.t(context, "trip_reminder_active"),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: StatusPalette.of(context).good,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Notification Permission Warning Banner (if permission is not granted)
            if (!_hasPermission) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: StatusPalette.of(context).warnContainer,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber.shade300),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: StatusPalette.of(context).warn, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            I18n.t(context, "reminder_perm_banner_title"),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: StatusPalette.of(context).warn,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            I18n.t(context, "reminder_perm_banner_desc"),
                            style: TextStyle(fontSize: 11, color: StatusPalette.of(context).warn),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: StatusPalette.of(context).warnContainer,
                        foregroundColor: StatusPalette.of(context).warn,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () async {
                        final granted = await NotificationService().requestPermission();
                        if (!granted) {
                          await Geolocator.openAppSettings();
                        }
                        await _checkPermission();
                      },
                      child: Text(
                        I18n.t(context, "reminder_perm_enable_btn"),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Card 1: Departure Reminder (出发提醒)
            _buildReminderCard(
              context: context,
              icon: Icons.directions_transit,
              iconColor: theme.colorScheme.primary,
              title: I18n.t(context, "reminder_dep_title"),
              subtitle: I18n.t(context, "reminder_dep_desc"),
              enabled: _enableDep,
              onToggle: (v) => setState(() => _enableDep = v),
              child: Wrap(
                spacing: 8,
                children: [5, 10, 15].map((mins) {
                  final selected = _depMinutes == mins;
                  return ChoiceChip(
                    label: Text(I18n.t(context, "reminder_min_$mins")),
                    selected: selected,
                    onSelected: (val) {
                      if (val) setState(() => _depMinutes = mins);
                    },
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),

            // Card 2: Transfer Reminder (换乘提醒 - 仅当有换乘时展示)
            if (widget.trip.changes > 0) ...[
              _buildReminderCard(
                context: context,
                icon: Icons.transfer_within_a_station,
                iconColor: Colors.deepOrange,
                title:
                    "${I18n.t(context, "reminder_transfer_title")} (${I18n.t(context, "reminder_transfer_count", {"count": "${widget.trip.changes}"})})",
                subtitle: I18n.t(context, "reminder_transfer_desc"),
                enabled: _enableTransfer,
                onToggle: (v) => setState(() => _enableTransfer = v),
              ),
              const SizedBox(height: 12),
            ],

            // Card 3: Arrival / Get-off Reminder (下车提醒)
            _buildReminderCard(
              context: context,
              icon: Icons.pin_drop,
              iconColor: Colors.teal,
              title: I18n.t(context, "reminder_arr_title"),
              subtitle: I18n.t(context, "reminder_arr_desc"),
              enabled: _enableArr,
              onToggle: (v) => setState(() => _enableArr = v),
              child: Wrap(
                spacing: 8,
                children: [3, 5, 10].map((mins) {
                  final selected = _arrMinutes == mins;
                  return ChoiceChip(
                    label: Text(I18n.t(context, "reminder_min_$mins")),
                    selected: selected,
                    onSelected: (val) {
                      if (val) setState(() => _arrMinutes = mins);
                    },
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),

            // Card 4: Ongoing Trip Live Notification Card (行程常驻后台动态卡片)
            _buildReminderCard(
              context: context,
              icon: Icons.radar,
              iconColor: Colors.blue.shade700,
              title: I18n.t(context, "trip_ongoing_start"),
              subtitle: I18n.t(context, "trip_ongoing_banner_desc"),
              enabled: _enableOngoingCard,
              onToggle: (v) => setState(() => _enableOngoingCard = v),
            ),

            // Battery Optimization / Background Notification Hint
            Container(
              margin: const EdgeInsets.symmetric(vertical: 14),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: StatusPalette.of(context).warnContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: StatusPalette.of(context).warnContainer),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.battery_alert_outlined, size: 16, color: StatusPalette.of(context).warn),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      I18n.t(context, "reminder_battery_tips"),
                      style: TextStyle(fontSize: 11, color: StatusPalette.of(context).warn, height: 1.3),
                    ),
                  ),
                ],
              ),
            ),

            // Bottom Action Buttons
            Row(
              children: [
                // Test Notification Button
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _testing ? null : _handleTestNotification,
                    icon: _testing
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send_outlined, size: 18),
                    label: Text(I18n.t(context, "reminder_test_btn")),
                  ),
                ),
                const SizedBox(width: 12),

                // Enable Reminders Button
                Expanded(
                  flex: 3,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => _handleConfirmReminders(config, alerts),
                    icon: const Icon(Icons.notifications_active, size: 18),
                    label: Text(I18n.t(context, "reminder_enable_btn")),
                  ),
                ),
              ],
            ),

            if (isAlreadyActive) ...[
              const SizedBox(height: 10),
              Center(
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: StatusPalette.of(context).bad),
                  icon: const Icon(Icons.notifications_off_outlined, size: 18),
                  label: Text(I18n.t(context, "reminder_cancel_btn")),
                  onPressed: () => _handleCancelReminders(alerts),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReminderCard({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool enabled,
    required ValueChanged<bool> onToggle,
    Widget? child,
  }) {
    return Card(
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: enabled ? iconColor.withValues(alpha: 0.3) : Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: iconColor, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Switch(value: enabled, onChanged: onToggle, activeThumbColor: iconColor),
              ],
            ),
            if (enabled && child != null) ...[const Divider(height: 16), child],
          ],
        ),
      ),
    );
  }

  void _showPermissionDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.notifications_off, color: Colors.amber),
            const SizedBox(width: 8),
            Expanded(child: Text(I18n.t(ctx, "reminder_perm_dialog_title"))),
          ],
        ),
        content: Text(I18n.t(ctx, "reminder_perm_dialog_body")),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(I18n.t(ctx, "common_cancel"))),
          FilledButton.icon(
            icon: const Icon(Icons.settings, size: 16),
            onPressed: () async {
              Navigator.pop(ctx);
              await Geolocator.openAppSettings();
            },
            label: Text(I18n.t(ctx, "reminder_perm_open_settings")),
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
    }

    if (mounted && !ongoingStarted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(I18n.t(context, "trip_ongoing_over_snack")), behavior: SnackBarBehavior.floating),
      );
    }

    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.notifications_active, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(I18n.t(context, "reminder_enabled_snack"))),
            ],
          ),
          backgroundColor: StatusPalette.of(context).good,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          duration: const Duration(seconds: 3),
        ),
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
