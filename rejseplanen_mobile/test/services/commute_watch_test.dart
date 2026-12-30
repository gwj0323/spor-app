import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/services/api_client.dart';
import 'package:mobile/services/commute_watch.dart';
import 'package:mobile/services/notification_service.dart';
import 'package:mobile/services/smart_transit_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestCredentials implements ApiCredentials {
  const TestCredentials();
  @override
  String get apiKey => 'k';
  @override
  String get baseUrl => 'https://example.test/api';
  @override
  bool get mockFallback => false;
}

class _Recorder extends Fake implements NotificationService {
  final List<String> titles = [];
  @override
  Future<void> init({String lang = 'en_US'}) async {}
  @override
  Future<void> showInstantNotification({
    int id = 999,
    required String title,
    required String body,
    String? payload,
  }) async => titles.add(title);
}

void main() {
  final now = DateTime(2026, 12, 30, 7, 30);

  Map<String, Object> stop(String name, String time) => {
    'name': name,
    'type': 'ST',
    'date': '2026-12-30',
    'time': '$time:00',
  };
  Map<String, Object> trip(String dep, String arr, {bool cancelled = false}) => {
    'LegList': {
      'Leg': [
        {
          'type': 'JNY',
          'name': 'S-tog C',
          'Product': [
            {'catOut': 'S-Tog'},
          ],
          'Origin': stop('A', dep),
          'Destination': stop('B', arr),
          if (cancelled) 'cancelled': true,
        },
      ],
    },
  };

  Future<void> learn(List<int> days) async {
    SharedPreferences.setMockInitialValues({});
    final s = SmartTransitService();
    for (final d in days) {
      s.recordCommuteAction(
        Station(id: '1', name: 'A'),
        Station(id: '2', name: 'B'),
        timestamp: DateTime(2026, 12, d, 8),
      );
    }
    await s.saveToPrefs(await SharedPreferences.getInstance());
  }

  test('tells once about a cancelled usual trip, asking the API at its time', () async {
    await learn([21, 22, 28]);
    final asked = <Uri>[];
    final client = RejseplanenApiClient(
      const TestCredentials(),
      httpClient: MockClient((r) async {
        asked.add(r.url);
        return http.Response(
          jsonEncode({
            'Trip': [trip('08:00', '08:20', cancelled: true), trip('08:10', '08:30')],
          }),
          200,
        );
      }),
    );
    final notes = _Recorder();
    final watch = CommuteWatch(client: client, notifications: notes);
    expect(await watch.run(now, 'zh_CN'), 1);
    expect(await watch.run(now, 'zh_CN'), 0);
    expect(notes.titles, ['08:00 去 B 的 S-tog C 取消了']);
    expect(asked.first.queryParameters['time'], '07:50');
  });

  test('calls no API without a regular trip', () async {
    await learn([28]);
    final client = RejseplanenApiClient(
      const TestCredentials(),
      httpClient: MockClient((r) async => fail('no request expected')),
    );
    expect(await CommuteWatch(client: client, notifications: _Recorder()).run(now, 'zh_CN'), 0);
  });
}
