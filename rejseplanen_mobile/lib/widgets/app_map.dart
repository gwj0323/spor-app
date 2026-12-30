import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/station.dart';
import '../models/trip.dart';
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

  /// True when the neighbouring stops lie south of stop [i].
  bool _labelAbove(int i) {
    final near = [if (i > 0) stops[i - 1], if (i < stops.length - 1) stops[i + 1]];
    if (near.isEmpty) return true;
    final mean = near.fold(0.0, (s, n) => s + n.$1.latitude) / near.length;
    return stops[i].$1.latitude > mean;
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
        for (final (i, s) in stops.indexed)
          Marker(
            point: s.$1,
            width: 170,
            height: 28,
            // On the side the line does not come from.
            alignment: Alignment(0, _labelAbove(i) ? -1.9 : 1.9),
            child: Center(child: MapLabel(s.$2)),
          ),
      ],
    ),
  ];
}
