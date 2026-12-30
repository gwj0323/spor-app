import 'package:material_ui/material_ui.dart';

import '../i18n/translations.dart';
import '../models/trip.dart';
import '../theme/status_palette.dart';

/// Messages of one ride: those that affect it are shown, everything else
/// (bikes, reservations, problems elsewhere on the line) opens on a tap.
class LegNotices extends StatefulWidget {
  final TripLeg leg;

  const LegNotices({super.key, required this.leg});

  @override
  State<LegNotices> createState() => _LegNoticesState();
}

class _LegNoticesState extends State<LegNotices> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    List<String> lines(String s) => [
      for (final l in s.split('\n'))
        if (l.trim().isNotEmpty) l.trim(),
    ];
    final main = {for (final n in widget.leg.notices) ...lines(n)};
    final rest = lines(widget.leg.notes).where((l) => !main.contains(l)).toList();
    if (main.isEmpty && rest.isEmpty) return const SizedBox.shrink();

    Widget line(String text, Color? color) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(text, style: theme.textTheme.bodySmall?.copyWith(color: color)),
    );

    return Padding(
      padding: const EdgeInsets.only(left: 50),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final n in main) line(n, StatusPalette.of(context).warn),
          if (rest.isNotEmpty)
            InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      I18n.t(context, 'notices_other', {'n': '${rest.length}'}),
                      style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    Icon(
                      _open ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          if (_open)
            for (final n in rest) line(n, theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}
