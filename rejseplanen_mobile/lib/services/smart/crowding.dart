/// How full a vehicle is expected to be.
enum Crowding { low, medium, high }

/// The fullest class in a HAFAS `Occupancy` list, preferring the real-time
/// status. Null when Rejseplanen sends none, or says it does not know.
Crowding? parseCrowding(dynamic occupancy) {
  Crowding? worst;
  for (final o in occupancy is List ? occupancy : [occupancy]) {
    if (o is! Map) continue;
    final level = _level(o['sRt']) ?? _level(o['s']);
    if (level != null && (worst == null || level.index > worst.index)) worst = level;
  }
  return worst;
}

Crowding? _level(dynamic s) => switch (s) {
  'L' => Crowding.low,
  'M' => Crowding.medium,
  'H' => Crowding.high,
  _ => null,
};

/// Whether a service message says the train runs with fewer carriages.
bool saysFewerCars(String text) =>
    RegExp(r'færre vogne|uden vogn|kortere tog|kort tog', caseSensitive: false).hasMatch(text);
