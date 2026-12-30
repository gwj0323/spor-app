import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../i18n/translations.dart';
import '../models/station.dart';
import '../services/notification_service.dart';
import '../services/trip_reminders.dart';
import '../state/navigation_controller.dart';
import '../state/trip_alerts_store.dart';
import '../theme/app_theme.dart';
import '../widgets/trip_reminder_sheet.dart';
import 'trip_screen.dart';
import 'board_screen.dart';
import 'favorites_screen.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  static const List<Widget> _screens = [TripScreen(), BoardScreen(), FavoritesScreen()];

  @override
  void initState() {
    super.initState();
    NotificationService().tapped.addListener(_onNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onNotificationTap());
  }

  @override
  void dispose() {
    NotificationService().tapped.removeListener(_onNotificationTap);
    super.dispose();
  }

  /// Opens the trip whose notification was tapped, or does what its button
  /// says.
  Future<void> _onNotificationTap() async {
    final tapped = NotificationService().tapped;
    final tap = tapped.value;
    if (tap == null || !mounted) return;
    tapped.value = null;
    final alerts = context.read<TripAlertsStore>();
    final nav = context.read<NavigationController>();
    final lang = context.read<AppConfig>().effectiveLanguage;
    // A background check may have found the alternative.
    await alerts.load();
    var trip = alerts.byKey(tap.tripKey);
    if (trip == null || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    nav.select(AppTab.trip);

    if (tap.action == NotificationService.useAlternativeAction) {
      trip = await alerts.useAlternative(tap.tripKey, lang) ?? trip;
    } else if (tap.action == NotificationService.showNextAction) {
      final ride = trip.problem(DateTime.now())?.ride;
      if (ride != null) {
        final stop = TripReminders.rides(trip.trip)[ride].origin.name;
        nav.openTrip(Station(id: stop, name: stop), trip.destination);
        return;
      }
    }
    if (mounted) await TripReminderSheet.show(context, trip.key);
  }

  static const _tabs = [
    (icon: Icons.route_outlined, activeIcon: Icons.route_rounded, label: "nav_trip"),
    (icon: Icons.departure_board_outlined, activeIcon: Icons.departure_board_rounded, label: "nav_board"),
    (icon: Icons.star_border_rounded, activeIcon: Icons.star_rounded, label: "nav_favorites"),
  ];

  @override
  Widget build(BuildContext context) {
    // The selected tab lives in NavigationController so other screens can
    // switch tabs and know whether they are visible.
    final nav = context.watch<NavigationController>();
    return PopScope(
      canPop: nav.index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && nav.index != 0) nav.selectIndex(0);
      },
      child: Scaffold(
        body: _TabStack(index: nav.index, children: _screens),
        bottomNavigationBar: DecoratedBox(
          // In front, or the bar would paint over the line.
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: IosColors.of(context).separator)),
          ),
          child: NavigationBar(
            height: 68,
            selectedIndex: nav.index,
            onDestinationSelected: (i) {
              if (i != nav.index) HapticFeedback.lightImpact();
              nav.selectIndex(i);
            },
            destinations: [
              for (final t in _tabs)
                NavigationDestination(
                  icon: Icon(t.icon),
                  selectedIcon: Icon(t.activeIcon),
                  label: I18n.t(context, t.label),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keeps every tab alive like an IndexedStack, and moves between them the
/// way iOS moves between related views: the new tab fades in while sliding a
/// short way in from the side of its button, on an ease-out curve, and the
/// old one fades away a little faster.
class _TabStack extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const _TabStack({required this.index, required this.children});

  @override
  State<_TabStack> createState() => _TabStackState();
}

class _TabStackState extends State<_TabStack> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
    value: 1,
  );
  late final Animation<double> _in = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  late final Animation<double> _out = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.55, curve: Curves.easeInCubic),
  );
  int? _previous;
  int _direction = 1;

  @override
  void didUpdateWidget(_TabStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _previous = old.index;
      _direction = widget.index > old.index ? 1 : -1;
      _controller.forward(from: 0).whenCompleteOrCancel(() {
        if (mounted) setState(() => _previous = null);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Stack(
      fit: StackFit.expand,
      children: [for (var i = 0; i < widget.children.length; i++) _layer(i, reduceMotion)],
    );
  }

  Widget _layer(int i, bool reduceMotion) {
    final current = i == widget.index;
    final leaving = i == _previous && _controller.isAnimating;
    final Animation<double> opacity;
    final Animation<Offset> offset;
    if (reduceMotion || (!current && !leaving)) {
      opacity = kAlwaysCompleteAnimation;
      offset = const AlwaysStoppedAnimation(Offset.zero);
    } else if (current) {
      opacity = _in;
      offset = Tween(begin: Offset(0.05 * _direction, 0), end: Offset.zero).animate(_in);
    } else {
      opacity = ReverseAnimation(_out);
      offset = Tween(begin: Offset.zero, end: Offset(-0.03 * _direction, 0)).animate(_out);
    }
    // The same widget structure for every state keeps each tab's state.
    return KeyedSubtree(
      key: ValueKey(i),
      child: Offstage(
        offstage: !current && !leaving,
        child: TickerMode(
          enabled: current || leaving,
          child: IgnorePointer(
            ignoring: !current,
            child: FadeTransition(
              opacity: opacity,
              child: SlideTransition(position: offset, child: widget.children[i]),
            ),
          ),
        ),
      ),
    );
  }
}
