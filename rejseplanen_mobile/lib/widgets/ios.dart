import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Small building blocks for lists, toolbars and settings, sized to the
/// Material 3 specs (56 dp rows, 16 sp body text, 48 dp touch targets), so
/// screens share one look instead of styling cards one by one.

/// Top app bar of a main tab: Material's small top app bar (64 dp, 22 sp
/// title), with icon buttons on the right.
class LargeTitleAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget title;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;
  final Color? backgroundColor;

  const LargeTitleAppBar({super.key, required this.title, this.actions = const [], this.bottom, this.backgroundColor});

  @override
  Size get preferredSize => Size.fromHeight(64 + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppBar(
      toolbarHeight: 64,
      titleSpacing: 20,
      backgroundColor: backgroundColor,
      title: DefaultTextStyle.merge(
        style: theme.textTheme.titleLarge,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: title,
      ),
      actions: [...actions, const SizedBox(width: 4)],
      bottom: bottom,
    );
  }
}

/// Standard icon button: a 24 dp icon in a 48 dp touch target.
class CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;

  /// Kept for older call sites; the Material size is always used.
  final double size;

  const CircleIconButton({super.key, required this.icon, this.onPressed, this.tooltip, this.color, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon),
      color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      tooltip: tooltip,
      onPressed: onPressed,
    );
  }
}

/// List subheader above a group: small and quiet above a card, bold in the
/// edge-to-edge lists, where nothing else sets the parts apart.
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = FlatLists.of(context) ? 20.0 : 32.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        left,
        FlatLists.of(context) ? 20 : 16,
        trailing == null ? 16 : 8,
        trailing == null ? 8 : 0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: FlatLists.of(context)
                  ? theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)
                  : theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Marks a part of the screen where lists run edge to edge instead of
/// sitting in cards: the map sheet, departures and favourites.
class FlatLists extends InheritedWidget {
  const FlatLists({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FlatLists>() != null;

  @override
  bool updateShouldNotify(FlatLists oldWidget) => false;
}

/// A rounded section holding rows separated by inset dividers.
class GroupedSection extends StatelessWidget {
  final List<Widget> children;

  /// Where the separator starts, measured from the leading edge.
  final double separatorIndent;
  final EdgeInsetsGeometry margin;

  /// Fill of the card, for one that sits on a white sheet.
  final Color? color;

  const GroupedSection({
    super.key,
    required this.children,
    this.separatorIndent = 16,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    if (FlatLists.of(context)) {
      return Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final child in children) ...[child, const Divider(indent: 20, endIndent: 20)],
          ],
        ),
      );
    }
    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color ?? ios.secondaryGroupedBackground,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        // A faint outline in light mode keeps white sections distinct.
        border: color == null && Theme.of(context).brightness == Brightness.light
            ? Border.all(color: ios.separator.withValues(alpha: 0.6))
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(indent: separatorIndent, height: 1),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// One row in a [GroupedSection]: a Material list item, 56 dp high with one
/// line and 72 dp with two.
class GroupedRow extends StatelessWidget {
  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Android lists do not show disclosure arrows; kept for call sites.
  final bool chevron;

  const GroupedRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.chevron = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: subtitle == null ? AppTheme.rowHeight : 72),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: FlatLists.of(context) ? 20 : 16, vertical: 8),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 16)],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DefaultTextStyle.merge(
                      style: theme.textTheme.bodyLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: title,
                    ),
                    if (subtitle != null)
                      DefaultTextStyle.merge(
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        child: subtitle!,
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 16), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Round icon at the start of a row: a glyph on a tonal disc.
class RowIcon extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final Color? background;
  final double size;

  const RowIcon(this.icon, {super.key, this.color, this.background, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: background ?? cs.surfaceContainerHighest, shape: BoxShape.circle),
      child: Icon(icon, size: 22, color: color ?? cs.onSurface),
    );
  }
}

/// Compact option button such as "Leave now": a filled chip with a drop-down
/// arrow, 32 dp high.
class PillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  const PillButton({super.key, required this.label, this.icon, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 32,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: cs.onSurface,
          backgroundColor: cs.surfaceContainer,
          side: BorderSide.none,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          padding: const EdgeInsets.only(left: 12, right: 8),
          minimumSize: const Size(0, 32),
          tapTargetSize: MaterialTapTargetSize.padded,
          textStyle: Theme.of(context).textTheme.labelLarge,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 4),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }
}

/// A settings group: a subheader, a [GroupedSection]
/// and an optional note under it.
class SettingsGroup extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;

  const SettingsGroup({super.key, this.header, this.footer, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null) SectionTitle(header!),
          GroupedSection(margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: children),
          if (footer != null && footer!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 4, 32, 8),
              child: Text(
                footer!,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

/// A setting with a fixed set of choices: the current one under the title,
/// as Android settings show it; tapping opens a menu.
class MenuRow<T> extends StatelessWidget {
  final String title;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onSelected;

  const MenuRow({super.key, required this.title, required this.value, required this.options, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final current = options.firstWhere((o) => o.$1 == value, orElse: () => options.first).$2;
    return PopupMenuButton<T>(
      initialValue: value,
      tooltip: title,
      position: PopupMenuPosition.under,
      offset: const Offset(16, 0),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final o in options) CheckedPopupMenuItem<T>(value: o.$1, checked: o.$1 == value, child: Text(o.$2)),
      ],
      child: GroupedRow(title: Text(title), subtitle: Text(current)),
    );
  }
}

/// A row with a switch on the right.
class SwitchRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const SwitchRow({super.key, required this.title, this.subtitle, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: GroupedRow(
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: Switch(value: value, onChanged: onChanged),
        onTap: onChanged == null ? null : () => onChanged!(!value),
      ),
    );
  }
}

/// Fades and lifts its child into place when it first appears; items of a
/// list arrive one after another by [index]. Uses an ease-out curve, as
/// iOS does for content that appears.
class EntranceTransition extends StatefulWidget {
  final int index;
  final Widget child;

  const EntranceTransition({super.key, this.index = 0, required this.child});

  @override
  State<EntranceTransition> createState() => _EntranceTransitionState();
}

class _EntranceTransitionState extends State<EntranceTransition> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;

  @override
  void initState() {
    super.initState();
    // Later items wait a little longer, up to a short limit.
    final delay = 40 * widget.index.clamp(0, 6);
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 380 + delay),
    );
    final start = delay / (380 + delay);
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _curve,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(_curve),
        child: widget.child,
      ),
    );
  }
}

/// Cross-fades between two versions of a part of a page (for example the
/// lists behind a segmented control), with a small sideways shift in the
/// direction of travel.
class SwitchTransition extends StatelessWidget {
  final Object valueKey;
  final Widget child;

  /// 1 when moving to a later segment, -1 to an earlier one.
  final int direction;

  const SwitchTransition({super.key, required this.valueKey, required this.child, this.direction = 1});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final incoming = child.key == ValueKey(valueKey);
        final dx = 0.04 * direction * (incoming ? 1 : -1);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(begin: Offset(dx, 0), end: Offset.zero).animate(animation),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey(valueKey), child: child),
    );
  }
}

/// A Material 3 segmented button for two to five choices (40 dp high).
class Segmented<T> extends StatelessWidget {
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  const Segmented({super.key, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<T>(
      segments: [
        for (final o in options)
          ButtonSegment<T>(
            value: o.$1,
            label: Text(o.$2, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
          ),
      ],
      selected: {value},
      showSelectedIcon: false,
      onSelectionChanged: (s) => onChanged(s.first),
      style: const ButtonStyle(visualDensity: VisualDensity.standard),
    );
  }
}
