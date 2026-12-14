import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/theme/status_palette.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('status colours reach 4.5:1 ($brightness)', (tester) async {
      late StatusPalette p;
      late ColorScheme scheme;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFC72027), brightness: brightness),
          ),
          home: Builder(
            builder: (context) {
              p = StatusPalette.of(context);
              scheme = Theme.of(context).colorScheme;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final c in [p.good, p.warn, p.bad]) {
        expect(_contrast(c, scheme.surface), greaterThanOrEqualTo(4.5), reason: '$c on surface');
      }
      expect(_contrast(p.good, p.goodContainer), greaterThanOrEqualTo(4.5));
      expect(_contrast(p.warn, p.warnContainer), greaterThanOrEqualTo(4.5));
      expect(_contrast(p.bad, p.badContainer), greaterThanOrEqualTo(4.5));
    });
  }
}
