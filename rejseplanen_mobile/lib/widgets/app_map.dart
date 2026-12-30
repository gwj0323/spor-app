import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/station.dart';
import '../models/trip.dart';
import 'route_title.dart';
import 'transit_badge.dart';

/// The background map: muted OpenStreetMap tiles, so that line colours and
/// stops stand out on it, and the credit OpenStreetMap asks for.
class AppMap extends StatelessWidget {
  /// Tile server. Set SPOR_TILE_URL at build time to use another provider.
  static const String tileUrl = String.fromEnvironment(
    'SPOR_TILE_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );

  /// Lets tests supply tiles without the on-disk cache.
  @visibleForTesting
  static TileProvider Function()? tileProviderOverride;

  final MapController controller;
  final MapOptions options;

  /// Space covered at the bottom (by a sheet), so the credit stays visible.
  final double bottomInset;
  final List<Widget> children;

  const AppMap({
    super.key,
    required this.controller,
    required this.options,
    this.bottomInset = 0,
    this.children = const [],
  });

  static const _light = ColorFilter.matrix([
    0.278, 0.310, 0.031, 0, 93, //
    0.092, 0.496, 0.031, 0, 94, //
    0.092, 0.310, 0.217, 0, 95, //
    0, 0, 0, 1, 0,
  ]);

  // Inverted, nearly grey, with a slight blue cast.
  static const _dark = ColorFilter.matrix([
    -0.17, -0.50, -0.05, 0, 206, //
    -0.17, -0.50, -0.05, 0, 212, //
    -0.17, -0.50, -0.05, 0, 220, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return FlutterMap(
      mapController: controller,
      options: options,
      children: [
        ColorFiltered(
          colorFilter: dark ? _dark : _light,
          child: TileLayer(
            urlTemplate: tileUrl,
            userAgentPackageName: 'com.spor.mobile',
            tileProvider: tileProviderOverride?.call(),
          ),
        ),
        ...children,
        Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.only(left: 8, bottom: bottomInset + 6),
            child: GestureDetector(
              onTap: () => launchUrl(Uri.parse('https://openstreetmap.org/copyright')),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    '© OpenStreetMap',
                    style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Where the user is: a blue dot, the colour maps use for this everywhere.
Marker userMarker(LatLng point) => Marker(
  point: point,
  width: 40,
  height: 40,
  child: IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF1A73E8).withValues(alpha: 0.18)),
      child: Center(
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: const Color(0xFF1A73E8),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
          ),
        ),
      ),
    ),
  ),
);

/// White label with an optional row of line badges, used to name a stop.
class MapLabel extends StatelessWidget {
  final String text;
  final List<(String, String)> lines;

  const MapLabel(this.text, {super.key, this.lines = const []});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [BoxShadow(blurRadius: 4, color: Color(0x4D17212B), offset: Offset(0, 1))],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(lines.isEmpty ? 8 : 5, 4, 8, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final l in lines) ...[TransitBadge(text: l.$1, typeCode: l.$2, height: 20), const SizedBox(width: 4)],
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: cs.onSurface, height: 1.2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A trip as drawn on the map: one coloured line per ride, dots for walking,
/// and the places where the user gets on, changes and gets off.
class TripOnMap {
  final List<Polyline> lines;
  final List<(LatLng, String)> stops;

  const TripOnMap._(this.lines, this.stops);

  List<LatLng> get points => [for (final l in lines) ...l.points, for (final s in stops) s.$1];

  /// Rides are drawn from stop to stop, as the API gives stop positions but
  /// not the track itself. [origin] and [destination] fill in for trips
  /// without positions.
  factory TripOnMap(TripProposal? trip, {required Station origin, required Station destination}) {
    final lines = <Polyline>[];
    final stops = <(LatLng, String)>[];

    LatLng? at(TripStop s) => s.lat == null || s.lon == null ? null : LatLng(s.lat!, s.lon!);
    void addStop(LatLng? p, String name) {
      if (p != null && !stops.any((s) => s.$2 == name)) stops.add((p, name));
    }

    for (final leg in trip?.legs ?? const <TripLeg>[]) {
      final from = at(leg.origin);
      final to = at(leg.destination);
      var path = [for (final s in leg.stops ?? const <TripStop>[]) ?at(s)];
      if (path.length < 2) path = [?from, ?to];
      if (path.length >= 2) {
        lines.add(
          leg.isWalk
              ? Polyline(
                  points: path,
                  color: const Color(0xFF566472),
                  strokeWidth: 5,
                  pattern: const StrokePattern.dotted(),
                )
              : Polyline(
                  points: path,
                  color: TransitBadgeHelper.parse(leg.name, leg.type).bg,
                  strokeWidth: 5.5,
                  borderStrokeWidth: 2,
                  borderColor: Colors.white,
                ),
        );
      }
      if (!leg.isWalk) {
        addStop(from, leg.origin.name);
        addStop(to, leg.destination.name);
      }
    }
    if (stops.isEmpty) {
      if (origin.lat != 0) addStop(LatLng(origin.lat, origin.lon), origin.name);
      if (destination.lat != 0) addStop(LatLng(destination.lat, destination.lon), destination.name);
    }
    return TripOnMap._(lines, stops);
  }

  List<Widget> layers(BuildContext context) => [
    PolylineLayer(polylines: lines),
    MarkerLayer(
      markers: [
        for (final s in stops)
          Marker(
            point: s.$1,
            width: 16,
            height: 16,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF17212B), width: 3),
              ),
            ),
          ),
      ],
    ),
    _StopLabels(this),
  ];
}

/// Names of the stops of a trip, each put where it hides least of the route,
/// the other stops and the other names.
class _StopLabels extends StatelessWidget {
  final TripOnMap trip;

  const _StopLabels(this.trip);

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(height: 1.2);
    final names = [for (final s in trip.stops) splitStationName(s.$2).$1];
    final widths = <double>[];
    for (final name in names) {
      final painter = TextPainter(
        text: TextSpan(text: name, style: style),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      widths.add(math.min(painter.width + 18, LabelPlacer.maxWidth));
      painter.dispose();
    }
    final centres = LabelPlacer(
      stops: [for (final s in trip.stops) camera.projectAtZoom(s.$1)],
      names: names,
      widths: widths,
      routes: [
        for (final l in trip.lines) [for (final p in l.points) camera.projectAtZoom(p)],
      ],
      viewWidth: camera.nonRotatedSize.width,
    ).place();
    return MarkerLayer(
      markers: [
        for (final (i, c) in centres.indexed)
          if (c != null)
            Marker(
              point: trip.stops[i].$1,
              width: widths[i],
              height: LabelPlacer.height,
              alignment: Alignment(c.dx / (widths[i] / 2), c.dy / (LabelPlacer.height / 2)),
              child: Center(child: MapLabel(names[i])),
            ),
      ],
    );
  }
}

/// Chooses where the names of stops go around their dots, in pixels at the
/// current zoom. Panning does not change the result, so names do not jump.
class LabelPlacer {
  static const double maxWidth = 190;
  static const double height = 28;

  /// From a stop to the nearest edge of its name.
  static const double _gap = 12;

  final List<Offset> stops;
  final List<String> names;
  final List<double> widths;
  final List<List<Offset>> routes;
  final double viewWidth;

  const LabelPlacer({
    required this.stops,
    required this.names,
    required this.widths,
    required this.routes,
    required this.viewWidth,
  });

  /// The centre of each name relative to its stop. Null for a stop that is
  /// practically in the same place as one with the same name.
  List<Offset?> place() {
    if (stops.isEmpty) return const [];
    final all = [...stops, for (final r in routes) ...r];
    final left = all.map((p) => p.dx).reduce(math.min);
    final right = all.map((p) => p.dx).reduce(math.max);
    // The map is centred on the trip when it is shown.
    final minX = (left + right - viewWidth) / 2 + 8;
    final maxX = (left + right + viewWidth) / 2 - 8;

    final out = <Offset?>[];
    final placed = <Rect>[];
    for (var i = 0; i < stops.length; i++) {
      final p = stops[i];
      final twin = [
        for (var k = 0; k < i; k++)
          if (names[k] == names[i] && (stops[k] - p).distance < 24) k,
      ].isNotEmpty;
      if (twin) {
        out.add(null);
        continue;
      }
      final w = widths[i];
      final up = _above(i) ? -1.0 : 1.0;
      const dy = _gap + height / 2;
      final slide = math.max(0.0, w / 2 - 14);
      final side = w / 2 + _gap;
      Offset? best;
      Rect? bestRect;
      var bestCost = double.infinity;
      // In order of preference, which decides between equally free places.
      for (final (n, c) in [
        Offset(0, up * dy),
        Offset(0, -up * dy),
        Offset(slide, up * dy),
        Offset(-slide, up * dy),
        Offset(slide, -up * dy),
        Offset(-slide, -up * dy),
        Offset(side, 0),
        Offset(-side, 0),
      ].indexed) {
        final rect = Rect.fromCenter(center: p + c, width: w, height: height);
        var cost = n * 2.0;
        for (final r in routes) {
          for (var k = 1; k < r.length; k++) {
            cost += _lengthInside(r[k - 1], r[k], rect.inflate(3)) * 3;
          }
        }
        for (var k = 0; k < stops.length; k++) {
          if (k != i && rect.inflate(8).contains(stops[k])) cost += 200;
        }
        for (final other in placed) {
          if (other.inflate(2).overlaps(rect)) cost += 400;
        }
        cost += (math.max(0.0, minX - rect.left) + math.max(0.0, rect.right - maxX)) * 6;
        if (cost < bestCost) (best, bestRect, bestCost) = (c, rect, cost);
      }
      out.add(best);
      placed.add(bestRect!);
    }
    return out;
  }

  /// True when the neighbouring stops lie below stop [i].
  bool _above(int i) {
    final near = [if (i > 0) stops[i - 1], if (i < stops.length - 1) stops[i + 1]];
    if (near.isEmpty) return true;
    return stops[i].dy < near.fold(0.0, (s, n) => s + n.dy) / near.length;
  }

  /// How much of the line from [a] to [b] lies inside [r].
  static double _lengthInside(Offset a, Offset b, Rect r) {
    var from = 0.0, to = 1.0;
    final d = b - a;
    for (final (step, room) in [
      (-d.dx, a.dx - r.left),
      (d.dx, r.right - a.dx),
      (-d.dy, a.dy - r.top),
      (d.dy, r.bottom - a.dy),
    ]) {
      if (step == 0) {
        if (room < 0) return 0;
      } else if (step < 0) {
        from = math.max(from, room / step);
      } else {
        to = math.min(to, room / step);
      }
    }
    return to <= from ? 0 : d.distance * (to - from);
  }
}
