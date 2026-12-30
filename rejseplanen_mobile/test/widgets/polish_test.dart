import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:mobile/widgets/ios.dart';
import 'package:mobile/widgets/transit_badge.dart';

void main() {
  testWidgets('page titles have the size of the type scale', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(const Color(0xFFC8102E), Brightness.light),
        home: Scaffold(appBar: AppBar(title: const Text('Settings'))),
      ),
    );
    final text = tester.widget<RichText>(find.descendant(of: find.text('Settings'), matching: find.byType(RichText)));
    expect(text.text.style?.fontSize, 22);
  });

  testWidgets('badges in a list are equally wide, whatever the line name', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(const Color(0xFFC8102E), Brightness.light),
        home: const Scaffold(
          body: FlatLists(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TransitBadge(text: 'A', typeCode: 'S', width: TransitBadge.column),
                TransitBadge(text: 'TOGBUS 940R', typeCode: 'BUS', width: TransitBadge.column),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final badges = find.byType(TransitBadge);
    expect(tester.getSize(badges.at(0)).width, TransitBadge.column);
    expect(tester.getSize(badges.at(1)).width, TransitBadge.column);
    // The long name is scaled down rather than cut off.
    final name = tester.getRect(find.text('TOGBUS 940R'));
    expect(name.width, lessThanOrEqualTo(TransitBadge.column));
  });
}
