import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/services/api/hafas_parser.dart';

import 'fixtures.dart';

void main() {
  group('helpers', () {
    test('formatTime trims seconds and pads', () {
      expect(HafasParser.formatTime('16:35:00'), '16:35');
      expect(HafasParser.formatTime('7:5'), '07:05');
      expect(HafasParser.formatTime(null), '');
    });

    test('normalizeDate accepts API 2.0 and legacy formats', () {
      expect(HafasParser.normalizeDate('2026-12-14'), '2026-12-14');
      expect(HafasParser.normalizeDate('14.12.26'), '2026-12-14');
      expect(HafasParser.normalizeDate('4.1.2027'), '2027-01-04');
      expect(HafasParser.normalizeDate(''), isNull);
    });

    test('parseIsoDurationMinutes', () {
      expect(HafasParser.parseIsoDurationMinutes('PT1H10M'), 70);
      expect(HafasParser.parseIsoDurationMinutes('P1DT2H5M'), 1565);
      expect(HafasParser.parseIsoDurationMinutes('PT45S'), 1);
      expect(HafasParser.parseIsoDurationMinutes('garbage'), isNull);
      expect(HafasParser.parseIsoDurationMinutes(null), isNull);
    });

    test('minutesBetween uses dates across midnight and long spans', () {
      expect(
        HafasParser.minutesBetween(fromTime: '23:50', toTime: '00:30', fromDate: '2026-12-14', toDate: '2026-12-15'),
        40,
      );
      // 13 hours: the old HH:MM arithmetic folded this to -11 h.
      expect(
        HafasParser.minutesBetween(fromTime: '08:00', toTime: '21:00', fromDate: '2026-12-14', toDate: '2026-12-14'),
        780,
      );
      expect(HafasParser.minutesBetween(fromTime: '23:50', toTime: '00:30'), 40);
    });

    test('delayMinutes is date aware and never negative', () {
      expect(HafasParser.delayMinutes(time: '23:58', date: '2026-12-14', rtTime: '00:04', rtDate: '2026-12-15'), 6);
      expect(HafasParser.delayMinutes(time: '10:00', date: '2026-12-14', rtTime: '09:59', rtDate: '2026-12-14'), 0);
      expect(HafasParser.delayMinutes(time: '10:00', date: '', rtTime: '', rtDate: ''), 0);
    });

    test('noteTexts keeps only passenger notes (type A) with a value', () {
      final notes = {
        'Note': [
          {'value': 'B8211C', 'key': 'CT', 'type': 'I'},
          {'key': 'FB', 'type': 'A'},
          {'value': 'Cykelreservering kræves', 'key': 'CR', 'type': 'A'},
        ],
      };
      expect(HafasParser.noteTexts(notes), ['Cykelreservering kræves']);
    });

    test('messageTexts joins head and text and skips inactive messages', () {
      final messages = {
        'Message': [
          {'act': true, 'head': 'Ekstra rejsetid.', 'text': 'Afsæt 30 minutter.'},
          {'act': false, 'head': 'Old', 'text': 'Gone'},
          {'act': true, 'head': 'Only head'},
        ],
      };
      expect(HafasParser.messageTexts(messages), ['Ekstra rejsetid. Afsæt 30 minutter.', 'Only head']);
      // A single message is an object, not a list.
      expect(
        HafasParser.messageTexts({
          'Message': {'head': 'One'},
        }),
        ['One'],
      );
    });
  });

  group('locations', () {
    test('stations from location.name', () {
      final list = HafasParser.parseLocations(fixtureJson('location_name_station.json'));
      expect(list, isNotEmpty);
      final first = list.first;
      expect(first.name, 'Nørreport St.');
      expect(first.extId, '8600646');
      expect(first.id, startsWith('A=1@'));
      expect(first.types, ['ST']);
      expect(first.lat, closeTo(55.683, 0.01));
    });

    test('addresses keep their ADR type', () {
      final list = HafasParser.parseLocations(fixtureJson('location_name_address.json'));
      expect(list, isNotEmpty);
      expect(list.first.types, ['ADR']);
      expect(list.first.id, startsWith('A=2@'));
    });

    Map<String, dynamic> stop(String id, String name, double lat, List<String> lines, {bool main = false}) => {
      'StopLocation': {
        'id': id,
        'name': name,
        'lat': lat,
        'lon': 12.31,
        if (main) 'isMainMast': true,
        'productAtStop': [
          for (final l in lines) {'name': l},
        ],
      },
    };

    test('a search lists a station once, and tells namesakes apart', () {
      final json = {
        'stopLocationOrCoordLocation': [
          stop('1', 'Hillerød St.', 55.9270, ['Bus 301']),
          stop('2', 'Hillerød St.', 55.9275, ['A', 'Lokaltog'], main: true),
          stop('3', 'Hillerød St.', 55.9280, ['Bus 302']),
          stop('4', 'Hillerød St. (Carlsbergvej)', 55.9271, ['Bus 305']),
          stop('5', 'Skolen', 55.1, ['Bus 1', 'Bus 1', 'Bus 2']),
          stop('6', 'Skolen', 56.1, ['Bus 9']),
        ],
      };
      final list = HafasParser.parseLocations(json, mergeSameName: true);
      expect(list.map((s) => (s.id, s.desc)), [('2', null), ('4', null), ('5', 'Bus 1, Bus 2'), ('6', 'Bus 9')]);
      expect(HafasParser.parseLocations(json), hasLength(6));
    });

    test('nearby stops carry a distance', () {
      final list = HafasParser.parseLocations(fixtureJson('nearbystops.json'));
      expect(list.first.distance, '17 m');
    });
  });

  group('boards', () {
    final deps = HafasParser.parseBoard(fixtureJson('departure_board.json'), arrival: false);

    test('parses every departure with its product category', () {
      expect(deps, hasLength(6));
      expect(deps.map((d) => d.type).toSet(), containsAll(['Bus', 'IC', 'Re']));
      expect(deps.first.name, 'Bus 2A');
      expect(deps.first.date, '2026-12-14');
    });

    test('service messages reach the board row', () {
      final bus = deps.firstWhere((d) => d.name == 'Bus 2A');
      expect(bus.messages, contains('Ekstra rejsetid på linje 2A.'));
      expect(bus.delay, 5);
      expect(bus.status, 'delayed');
    });

    test('amenity notes do not clutter the board row', () {
      final ic = deps.firstWhere((d) => d.name == 'IC 863');
      expect(ic.messages, isEmpty);
      expect(ic.track, '5');
    });

    test('partCancelled is surfaced', () {
      final bus31 = deps.firstWhere((d) => d.name == 'Bus 31');
      expect(bus31.status, 'part_cancelled');
      expect(bus31.isPartCancelled, isTrue);
    });

    test('a departure without rtTime has no real-time info rather than being on time', () {
      final re = deps.firstWhere((d) => d.name == 'Re 4565');
      expect(re.hasRealtime, isFalse);
      expect(re.isOnTime, isFalse);
      expect(re.delay, 0);
      expect(re.rtTime, re.time);
    });

    test('arrivals use the origin as direction', () {
      final arr = HafasParser.parseBoard(fixtureJson('arrival_board.json'), arrival: true);
      expect(arr, hasLength(4));
      expect(arr.first.direction, 'Tingbjerg, Gavlhusvej (Terrasserne)');
    });
  });

  group('trips', () {
    test('rtDuration wins over the scheduled duration', () {
      final trips = HafasParser.parseTrips(
        fixtureJson('trip_with_messages.json'),
        originId: '8600626',
        destId: '8600512',
      );
      expect(trips, hasLength(2));
      final t = trips.first;
      expect(t.durationMin, 71);
      expect(t.changes, 0);
      expect(t.legs.single.type, 'ICL');
      expect(t.legs.single.origin.track, '4'); // real-time track change 5 -> 4
    });

    test('leg messages and passenger notes are kept, messages first', () {
      final t = HafasParser.parseTrips(
        fixtureJson('trip_with_messages.json'),
        originId: '8600626',
        destId: '8600512',
      ).first;
      final lines = t.legs.single.notes.split('\n');
      expect(lines.first, startsWith('ICL63kører med færre vogne'));
      expect(lines, contains('Cykelreservering kræves'));
      expect(lines.any((l) => l == 'B8211C'), isFalse);
      // Only the message about this train affects the ride; bikes do not.
      expect(t.legs.single.notices.single, startsWith('ICL63kører med færre vogne'));
      expect(t.legs.single.fewerCars, isTrue);
      expect(t.legs.single.crowding, isNull);
    });

    test('walk legs are walks and do not count as transfers', () {
      final trips = HafasParser.parseTrips(fixtureJson('trip_with_walk.json'), originId: '8600646', destId: 'A=2@');
      final metro = trips[0];
      expect(metro.legs.map((l) => l.type), ['MET', 'MET', 'WALK']);
      expect(metro.legs.last.isWalk, isTrue);
      expect(metro.changes, 1);
      expect(metro.durationMin, 9);

      final bus = trips[1];
      expect(bus.legs.where((l) => !l.isWalk), hasLength(1));
      expect(bus.changes, 0);
    });

    test('passlist stops read dep/arr tracks', () {
      final trips = HafasParser.parseTrips(fixtureJson('trip_passlist.json'), originId: 'a', destId: 'b');
      final stops = trips.first.legs.first.stops!;
      expect(stops, hasLength(3));
      expect(stops[0].name, 'Nørreport St.');
      expect(stops[0].time, '16:41');
      expect(stops[0].track, '4');
      expect(stops[2].track, '11-12');
    });

    test('trip ids are unique per proposal', () {
      final trips = HafasParser.parseTrips(fixtureJson('trip_with_walk.json'), originId: 'o', destId: 'd');
      expect(trips.map((t) => t.idx).toSet(), hasLength(trips.length));
    });
  });

  group('journey detail', () {
    test('parses the full stop list', () {
      final stops = HafasParser.parseJourneyStops(fixtureJson('journey_detail.json'));
      expect(stops, hasLength(11));
      expect(stops.first.name, 'Københavns Lufthavn St. (tog)');
      expect(stops.first.time, '16:26');
      expect(stops.first.track, '11');
      expect(stops.last.name, 'Aalborg St.');
      expect(stops.last.time, '20:53');
    });
  });

  test('error bodies are recognised', () {
    final err = HafasParser.parseErrorBody(fixtureJson('error_invalid_location.json'));
    expect(err?.code, 'SVC_LOC');
  });
}
