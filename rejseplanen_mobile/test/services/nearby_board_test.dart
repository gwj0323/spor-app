import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/departure.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/services/nearby_board.dart';

Departure _d(String name, String dir, String time, {String? rt}) => Departure(
  name: name,
  type: 'BUS',
  stop: '',
  direction: dir,
  time: time,
  date: '2026-12-14',
  rtTime: rt ?? time,
  rtDate: '2026-12-14',
  track: '',
  delay: 0,
  status: 'normal',
  messages: '',
);

void main() {
  final near = Station(id: '1', name: 'Near');
  final far = Station(id: '2', name: 'Far');

  test('sorts by expected time across stops', () {
    final rows = mergeNearbyBoards([
      (near, [_d('5C', 'Herlev', '10:20')]),
      (far, [_d('M2', 'Lufthavnen', '10:05'), _d('A', 'Hundige', '10:00', rt: '10:30')]),
    ]);
    expect(rows.map((r) => r.departure.name), ['M2', '5C', 'A']);
    expect(rows.first.stop.name, 'Far');
  });

  test('keeps the nearer stop when a service passes both', () {
    final rows = mergeNearbyBoards([
      (near, [_d('5C', 'Herlev', '10:20')]),
      (far, [_d('5C', 'Herlev', '10:20')]),
    ]);
    expect(rows, hasLength(1));
    expect(rows.single.stop.name, 'Near');
  });

  test('limits the number of rows', () {
    final many = [for (var i = 0; i < 10; i++) _d('$i', 'X', '10:0$i')];
    expect(mergeNearbyBoards([(near, many)], limit: 3), hasLength(3));
  });
}
