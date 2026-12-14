import 'package:material_ui/material_ui.dart';

/// Status colours (on time / warning / problem) that keep at least 4.5:1
/// contrast on both light and dark surfaces, unlike raw Material swatches.
class StatusPalette {
  final Color good;
  final Color warn;
  final Color bad;
  final Color goodContainer;
  final Color warnContainer;
  final Color badContainer;

  const StatusPalette._({
    required this.good,
    required this.warn,
    required this.bad,
    required this.goodContainer,
    required this.warnContainer,
    required this.badContainer,
  });

  static const _light = StatusPalette._(
    good: Color(0xFF1B5E20), // green 900
    warn: Color(0xFF9A4A00),
    bad: Color(0xFFB71C1C), // red 900
    goodContainer: Color(0xFFE8F5E9),
    warnContainer: Color(0xFFFFF3E0),
    badContainer: Color(0xFFFFEBEE),
  );

  static const _dark = StatusPalette._(
    good: Color(0xFF81C784), // green 300
    warn: Color(0xFFFFB74D), // orange 300
    bad: Color(0xFFEF9A9A), // red 200
    goodContainer: Color(0xFF1E3A22),
    warnContainer: Color(0xFF3E2A10),
    badContainer: Color(0xFF4A1C1C),
  );

  static StatusPalette of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? _dark : _light;
}
