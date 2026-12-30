import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Splits a station name such as "Nørreport St. (Nørre Voldgade)" into the
/// name and what stands in brackets after it.
(String, String?) splitStationName(String name) {
  final i = name.indexOf(' (');
  if (i <= 0) return (name, null);
  final rest = name.substring(i + 2);
  return (name.substring(0, i), rest.endsWith(')') ? rest.substring(0, rest.length - 1) : rest);
}

/// "From → To" on one line. When there is no room, the origin gives way
/// first, as the destination is what tells routes apart: brackets go, then
/// the end of the origin is cut off.
class RouteTitle extends StatelessWidget {
  final String origin;
  final String destination;
  final TextStyle? style;

  const RouteTitle(this.origin, this.destination, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double widthOf(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textScaler: scaler,
        textDirection: direction,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    Text line(String text, {String? label}) =>
        Text(text, style: style, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, semanticsLabel: label);

    return LayoutBuilder(
      builder: (context, box) {
        var from = splitStationName(origin).$1;
        var to = splitStationName(destination).$1;
        // Between two stops of one station, the brackets are what matters.
        String? short;
        if (from == to) {
          final (a, b) = (splitStationName(origin).$2, splitStationName(destination).$2);
          if (a != null && b != null) short = '$from ($a → $b)';
          (from, to) = (origin, destination);
        }
        final full = '$origin → $destination';
        for (final text in [full, '$from → $destination', '$from → $to', ?short]) {
          if (widthOf(text) <= box.maxWidth) return line(text, label: full);
        }
        // Both names are long: the origin keeps at least a third.
        final toWidth = math.min(widthOf(' → $to') + 1, box.maxWidth * 2 / 3);
        return Semantics(
          label: full,
          excludeSemantics: true,
          child: Row(
            children: [
              Flexible(child: line(from)),
              SizedBox(width: toWidth, child: line(' → $to')),
            ],
          ),
        );
      },
    );
  }
}
