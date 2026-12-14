import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Small building blocks in the style of iOS grouped lists and toolbars, so
/// screens share one look instead of styling cards one by one.

/// App bar for a main tab: a large, left-aligned title with round toolbar
/// buttons on the right.
class LargeTitleAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget title;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;

  const LargeTitleAppBar({super.key, required this.title, this.actions = const [], this.bottom});

  @override
  Size get preferredSize => Size.fromHeight(60 + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppBar(
      toolbarHeight: 60,
      titleSpacing: 20,
      title: DefaultTextStyle.merge(
        style: theme.textTheme.headlineLarge,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: title,
      ),
      actions: [
        for (final a in actions) Padding(padding: const EdgeInsets.only(left: 8), child: a),
        const SizedBox(width: 16),
      ],
      bottom: bottom,
    );
  }
}

/// Round toolbar button with a light fill, as in iOS 26+ navigation bars.
class CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;
  final double size;

  const CircleIconButton({super.key, required this.icon, this.onPressed, this.tooltip, this.color, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final button = Material(
      color: ios.fill,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: size * 0.5, color: onPressed == null ? ios.tertiaryLabel : (color ?? ios.label)),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Bold section title above a group, like "Favourites" in Apple Maps.
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A rounded white section holding rows separated by inset hairlines.
class GroupedSection extends StatelessWidget {
  final List<Widget> children;

  /// Where the separator starts, measured from the leading edge.
  final double separatorIndent;
  final EdgeInsetsGeometry margin;

  const GroupedSection({
    super.key,
    required this.children,
    this.separatorIndent = 16,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
  });

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: ios.secondaryGroupedBackground,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(indent: separatorIndent, height: 0.5),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// One row in a [GroupedSection].
class GroupedRow extends StatelessWidget {
  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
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
    final ios = IosColors.of(context);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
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
                    if (subtitle != null) ...[
                      const SizedBox(height: 1),
                      DefaultTextStyle.merge(
                        style: theme.textTheme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        child: subtitle!,
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              if (chevron) ...[
                const SizedBox(width: 6),
                Icon(Icons.chevron_right_rounded, size: 22, color: ios.tertiaryLabel),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Round icon at the start of a row: a glyph on a light grey disc.
class RowIcon extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final Color? background;
  final double size;

  const RowIcon(this.icon, {super.key, this.color, this.background, this.size = 32});

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: background ?? ios.fill, shape: BoxShape.circle),
      child: Icon(icon, size: size * 0.53, color: color ?? ios.secondaryLabel),
    );
  }
}

/// Compact pill button with a light fill, for options such as "Leave now".
class PillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  const PillButton({super.key, required this.label, this.icon, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    return Material(
      color: ios.fill,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 15, color: ios.label), const SizedBox(width: 5)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
                ),
              ),
              const SizedBox(width: 3),
              Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: ios.secondaryLabel),
            ],
          ),
        ),
      ),
    );
  }
}

/// A settings group: small grey header, a [GroupedSection] and an optional
/// footnote, as in the iOS Settings app.
class SettingsGroup extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;

  const SettingsGroup({super.key, this.header, this.footer, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 8, 36, 2),
              child: Text(header!, style: theme.textTheme.bodySmall?.copyWith(color: ios.secondaryLabel)),
            ),
          GroupedSection(margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: children),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 2, 36, 0),
              child: Text(footer!, style: theme.textTheme.bodySmall?.copyWith(color: ios.secondaryLabel)),
            ),
        ],
      ),
    );
  }
}

/// A row showing the current choice on the right; tapping opens a menu of
/// the options (an iOS pull-down menu).
class MenuRow<T> extends StatelessWidget {
  final String title;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onSelected;

  const MenuRow({super.key, required this.title, required this.value, required this.options, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final current = options.firstWhere((o) => o.$1 == value, orElse: () => options.first).$2;
    return PopupMenuButton<T>(
      initialValue: value,
      tooltip: title,
      position: PopupMenuPosition.under,
      offset: const Offset(1000, 0),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final o in options) CheckedPopupMenuItem<T>(value: o.$1, checked: o.$1 == value, child: Text(o.$2)),
      ],
      child: GroupedRow(
        title: Text(title),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(current, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: ios.secondaryLabel)),
            const SizedBox(width: 4),
            Icon(Icons.unfold_more_rounded, size: 18, color: ios.tertiaryLabel),
          ],
        ),
      ),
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
        trailing: Switch.adaptive(value: value, onChanged: onChanged),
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
