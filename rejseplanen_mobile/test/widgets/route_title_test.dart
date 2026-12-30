import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/widgets/app_map.dart';
import 'package:mobile/widgets/route_title.dart';

void main() {
  test('brackets are split off a station name', () {
    expect(splitStationName('Nørreport St. (Nørre Voldgade)'), ('Nørreport St.', 'Nørre Voldgade'));
    expect(splitStationName('Helsingør St. (togbus) (Jernbanevej)').$1, 'Helsingør St.');
    expect(splitStationName('Valby St.'), ('Valby St.', null));
  });

  Future<void> show(WidgetTester tester, double width, String from, String to) => tester.pumpWidget(
    MaterialApp(
      home: Center(
        // The test font is as wide as it is high: 10 px a letter.
        child: SizedBox(
          width: width,
          child: RouteTitle(from, to, style: const TextStyle(fontSize: 10, letterSpacing: 0)),
        ),
      ),
    ),
  );

  testWidgets('the origin gives way before the destination', (tester) async {
    const from = 'Nørreport St. (Nørre Voldgade)';
    await show(tester, 600, from, 'CPH Lufthavn');
    expect(find.text('$from → CPH Lufthavn'), findsOneWidget);
    await show(tester, 300, from, 'CPH Lufthavn');
    expect(find.text('Nørreport St. → CPH Lufthavn'), findsOneWidget);
    await show(tester, 240, from, 'CPH Lufthavn');
    expect(tester.takeException(), isNull);
    // The destination is whole: 15 letters with the arrow.
    expect(tester.getSize(find.text(' → CPH Lufthavn')).width, greaterThanOrEqualTo(150));
  });

  testWidgets('brackets stay between two stops of one station', (tester) async {
    await show(tester, 400, 'Nørreport St. (Metro)', 'Nørreport St. (Nørre Voldgade)');
    expect(find.text('Nørreport St. (Metro → Nørre Voldgade)'), findsOneWidget);
  });

  test('a name goes beside a stop that the route passes above and below', () {
    // As at Helsingør: the line comes from the south and leaves to the
    // north-west, then turns south again.
    const route = [Offset(200, 300), Offset(190, 200), Offset(200, 100), Offset(150, 80), Offset(120, 150)];
    const stops = [Offset(200, 300), Offset(200, 100), Offset(120, 150)];
    const widths = [100.0, 130.0, 100.0];
    final centres = const LabelPlacer(
      stops: stops,
      names: ['A', 'B', 'C'],
      widths: widths,
      routes: [route],
      viewWidth: 400,
    ).place();
    for (final (i, c) in centres.indexed) {
      final rect = Rect.fromCenter(center: stops[i] + c!, width: widths[i], height: LabelPlacer.height);
      for (var k = 1; k < route.length; k++) {
        for (var t = 0.0; t <= 1; t += .02) {
          expect(rect.contains(Offset.lerp(route[k - 1], route[k], t)!), isFalse, reason: 'name $i covers the route');
        }
      }
    }
  });

  test('two stops of one station in the same place get one name', () {
    final centres = const LabelPlacer(
      stops: [Offset(100, 100), Offset(104, 102)],
      names: ['Helsingør St.', 'Helsingør St.'],
      widths: [100, 100],
      routes: [],
      viewWidth: 400,
    ).place();
    expect(centres.first, isNotNull);
    expect(centres.last, isNull);
  });
}
