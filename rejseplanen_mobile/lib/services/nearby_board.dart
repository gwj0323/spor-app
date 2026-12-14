import '../models/departure.dart';
import '../models/station.dart';
import 'api/hafas_parser.dart';

/// A board row from one of several nearby stops.
class NearbyDeparture {
  final Departure departure;
  final Station stop;

  const NearbyDeparture(this.departure, this.stop);
}

/// Merges the boards of several nearby stops into one list, soonest first.
///
/// [boards] must be ordered nearest stop first: when the same service shows
/// up at two stops (same line, direction and planned time), only the row of
/// the nearer stop is kept.
List<NearbyDeparture> mergeNearbyBoards(List<(Station, List<Departure>)> boards, {int limit = 80}) {
  final seen = <String>{};
  final rows = <NearbyDeparture>[];
  for (final (stop, list) in boards) {
    for (final d in list) {
      final key = "${d.name}|${d.direction}|${d.date}|${d.time}";
      if (seen.add(key)) rows.add(NearbyDeparture(d, stop));
    }
  }
  DateTime when(Departure d) =>
      HafasParser.dateTimeOf(d.rtDate.isNotEmpty ? d.rtDate : d.date, d.rtTime.isNotEmpty ? d.rtTime : d.time) ??
      DateTime(9999);
  rows.sort((a, b) => when(a.departure).compareTo(when(b.departure)));
  return rows.length > limit ? rows.sublist(0, limit) : rows;
}
