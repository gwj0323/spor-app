import 'dart:math' as math;
import 'dart:ui' as ui;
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

class _MainNavigationState extends State<MainNavigation> with SingleTickerProviderStateMixin {
  late final NavigationController _nav;

  // The selected tab lives in NavigationController so other screens can
  // switch tabs and know whether they are visible.
  int get _currentIndex => _nav.index;
  set _currentIndex(int value) => _nav.selectIndex(value);

  late final AnimationController _dropletController;
  double _fromIndex = 0.0;
  double _toIndex = 0.0;
  double? _dragIndex;

  final List<Widget> _screens = const [TripScreen(), BoardScreen(), FavoritesScreen()];

  @override
  void initState() {
    super.initState();
    _nav = context.read<NavigationController>();
    _nav.addListener(_onExternalTabChange);
    _dropletController = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
    NotificationService().tapped.addListener(_onNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onNotificationTap());
  }

  /// Opens the trip whose notification was tapped, or does what its button
  /// says.
  Future<void> _onNotificationTap() async {
    final tapped = NotificationService().tapped;
    final tap = tapped.value;
    if (tap == null || !mounted) return;
    tapped.value = null;
    final alerts = context.read<TripAlertsStore>();
    final lang = context.read<AppConfig>().effectiveLanguage;
    // A background check may have found the alternative.
    await alerts.load();
    var trip = alerts.byKey(tap.tripKey);
    if (trip == null || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    _nav.select(AppTab.trip);

    if (tap.action == NotificationService.useAlternativeAction) {
      trip = await alerts.useAlternative(tap.tripKey, lang) ?? trip;
    } else if (tap.action == NotificationService.showNextAction) {
      final ride = trip.problem(DateTime.now())?.ride;
      if (ride != null) {
        final stop = TripReminders.rides(trip.trip)[ride].origin.name;
        _nav.openTrip(Station(id: stop, name: stop), trip.destination);
        return;
      }
    }
    if (mounted) await TripReminderSheet.show(context, trip.key);
  }

  @override
  void dispose() {
    _nav.removeListener(_onExternalTabChange);
    NotificationService().tapped.removeListener(_onNotificationTap);
    _dropletController.dispose();
    super.dispose();
  }

  void _selectTab(int idx) {
    if (idx == _currentIndex && _dragIndex == null) return;
    HapticFeedback.lightImpact();
    setState(() {
      _fromIndex = _currentAnimatedIndex;
      _toIndex = idx.toDouble();
      _currentIndex = idx;
      _dragIndex = null;
    });
    _dropletController.forward(from: 0.0);
  }

  /// Animates the indicator when another screen switches tabs.
  void _onExternalTabChange() {
    if (!mounted) return;
    if (_dragIndex == null && _toIndex != _nav.index.toDouble()) {
      setState(() {
        _fromIndex = _currentAnimatedIndex;
        _toIndex = _nav.index.toDouble();
      });
      _dropletController.forward(from: 0.0);
    } else {
      setState(() {});
    }
  }

  double get _currentAnimatedIndex {
    if (_dragIndex != null) return _dragIndex!;
    final t = Curves.easeOutCubic.transform(_dropletController.value);
    return ui.lerpDouble(_fromIndex, _toIndex, t) ?? _currentIndex.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final config = Provider.of<AppConfig>(context);
    final isLiquidGlass = config.navBarStyle != 'material3';

    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_currentIndex != 0) {
          _selectTab(0);
        }
      },
      child: Scaffold(
        extendBody: isLiquidGlass,
        body: _TabStack(index: _currentIndex, children: _screens),
        bottomNavigationBar: isLiquidGlass ? _buildLiquidGlassBar(context) : _buildMaterial3Bar(context),
      ),
    );
  }

  static const _tabs = [
    (icon: Icons.map_outlined, activeIcon: Icons.map_rounded, label: "nav_trip"),
    (icon: Icons.schedule_outlined, activeIcon: Icons.schedule_rounded, label: "nav_board"),
    (icon: Icons.star_border_rounded, activeIcon: Icons.star_rounded, label: "nav_favorites"),
  ];

  Widget _buildMaterial3Bar(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: IosColors.of(context).separator, width: 0.5)),
      ),
      child: NavigationBar(
        height: 64,
        selectedIndex: _currentIndex,
        onDestinationSelected: _selectTab,
        destinations: [
          for (final t in _tabs)
            NavigationDestination(
              icon: Icon(t.icon),
              selectedIcon: Icon(t.activeIcon),
              label: I18n.t(context, t.label),
            ),
        ],
      ),
    );
  }

  /// Floating tab bar in the style of iOS 26/27: one capsule of frosted
  /// material over the content, a soft lens behind the selected tab,
  /// tinted selected item and plain label-coloured others.
  Widget _buildLiquidGlassBar(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tint = theme.colorScheme.primary;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    const double barHeight = 62;
    const double inset = 4;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset > 0 ? math.max(bottomInset - 12, 10) : 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(barHeight / 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.40 : 0.10),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(barHeight / 2),
          child: BackdropFilter(
            // Blur plus a saturation boost, as the system material does, so
            // colours under the bar stay alive instead of turning grey.
            filter: ui.ImageFilter.compose(outer: _saturate(1.8), inner: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12)),
            child: CustomPaint(
              painter: _GlassPainter(isDark: isDark),
              child: SizedBox(
                height: barHeight,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth - inset * 2;
                    final tabWidth = width / _tabs.length;
                    double indexAt(double dx) =>
                        ((dx - inset).clamp(0.0, width) / tabWidth - 0.5).clamp(0.0, _tabs.length - 1.0);

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (d) {
                        _dropletController.stop();
                        setState(() => _dragIndex = indexAt(d.localPosition.dx));
                      },
                      onHorizontalDragUpdate: (d) {
                        final idx = indexAt(d.localPosition.dx);
                        if (idx.round() != _currentIndex) {
                          HapticFeedback.selectionClick();
                          _currentIndex = idx.round();
                        }
                        setState(() => _dragIndex = idx);
                      },
                      onHorizontalDragEnd: (_) {
                        final from = _dragIndex ?? _currentIndex.toDouble();
                        setState(() {
                          _fromIndex = from;
                          _toIndex = from.roundToDouble();
                          _currentIndex = from.round();
                          _dragIndex = null;
                        });
                        _dropletController.forward(from: 0.0);
                      },
                      child: AnimatedBuilder(
                        animation: _dropletController,
                        builder: (context, _) {
                          final pos = _currentAnimatedIndex;
                          // The lens grows a little while it is being dragged.
                          final lift = _dragIndex != null ? 1.06 : 1.0;
                          return Stack(
                            children: [
                              Positioned(
                                left: inset + pos * tabWidth,
                                top: inset,
                                bottom: inset,
                                width: tabWidth,
                                child: Transform.scale(
                                  scale: lift,
                                  child: DecoratedBox(
                                    decoration: ShapeDecoration(
                                      shape: const StadiumBorder(),
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.12)
                                          : Colors.black.withValues(alpha: 0.06),
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: inset),
                                child: Row(
                                  children: [
                                    for (var i = 0; i < _tabs.length; i++)
                                      Expanded(
                                        child: _TabItem(
                                          icon: (1 - (pos - i).abs()) > 0.5 ? _tabs[i].activeIcon : _tabs[i].icon,
                                          label: I18n.t(context, _tabs[i].label),
                                          color: Color.lerp(ios.label, tint, (1 - (pos - i).abs()).clamp(0.0, 1.0))!,
                                          selected: i == _currentIndex,
                                          onTap: () => _selectTab(i),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static ui.ColorFilter _saturate(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    return ui.ColorFilter.matrix([
      r * (1 - s) + s, g * (1 - s), b * (1 - s), 0, 0, //
      r * (1 - s), g * (1 - s) + s, b * (1 - s), 0, 0, //
      r * (1 - s), g * (1 - s), b * (1 - s) + s, 0, 0, //
      0, 0, 0, 1, 0,
    ]);
  }
}

class _TabItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _TabItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 24, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color, letterSpacing: 0.1),
            ),
          ],
        ),
      ),
    );
  }
}

/// The bar's material: a luminous fill that keeps labels legible over any
/// content, a slightly darker rim and a bright specular line along the top
/// edge (the iOS 27 refinement of Liquid Glass).
class _GlassPainter extends CustomPainter {
  final bool isDark;

  _GlassPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2));

    canvas.drawRRect(
      rrect,
      Paint()..color = isDark ? const Color(0xFF1C1C1E).withValues(alpha: 0.72) : Colors.white.withValues(alpha: 0.72),
    );

    // Darkened edge.
    canvas.drawRRect(
      rrect.deflate(0.25),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..color = isDark ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.10),
    );

    // Specular highlight, strongest at the top and fading down the sides.
    canvas.drawRRect(
      rrect.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = ui.Gradient.linear(rect.topCenter, rect.center, [
          Colors.white.withValues(alpha: isDark ? 0.22 : 0.9),
          Colors.white.withValues(alpha: 0),
        ]),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassPainter oldDelegate) => oldDelegate.isDark != isDark;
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
