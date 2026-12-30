import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/services/api/response_cache.dart';
import 'package:mobile/services/api_client.dart';

import 'fixtures.dart';

class FakeCredentials implements ApiCredentials {
  @override
  String apiKey;
  @override
  String baseUrl = 'https://www.rejseplanen.dk/api';
  @override
  bool mockFallback;
  FakeCredentials({this.apiKey = 'test-key', this.mockFallback = true});
}

List<int> _utf8(String s) => utf8.encode(s);

void main() {
  test('a search that only finds one station looks for longer names too', () async {
    Map<String, dynamic> stop(String id, String name) => {
      'StopLocation': {'id': id, 'name': name, 'lat': 55.6, 'lon': 12.0},
    };
    final asked = <String>[];
    final client = RejseplanenApiClient(
      FakeCredentials(),
      httpClient: MockClient((r) async {
        final input = r.url.queryParameters['input']!;
        asked.add(input);
        return http.Response.bytes(
          _utf8(
            jsonEncode({
              'stopLocationOrCoordLocation': [
                for (var i = 0; i < 10; i++) stop('$i', 'Roskilde St.'),
                if (input.endsWith('?')) stop('u', 'Roskilde Universitet St.'),
              ],
            }),
          ),
          200,
        );
      }),
    );
    final res = await client.searchLocations('Roskilde');
    expect(asked, ['Roskilde', 'Roskilde?']);
    expect(res.data.map((s) => s.name), ['Roskilde St.', 'Roskilde Universitet St.']);
  });

  group('demo data policy', () {
    test('no key + demo on -> demo data, clearly marked', () async {
      final client = RejseplanenApiClient(
        FakeCredentials(apiKey: '', mockFallback: true),
        httpClient: MockClient((_) async => fail('must not hit the network')),
      );
      final res = await client.getDepartureBoard('8600626');
      expect(res.source, DataSource.demo);
      expect(res.isMock, isTrue);
      expect(res.data, isNotEmpty);
    });

    test('no key + demo off -> noApiKey failure', () async {
      final client = RejseplanenApiClient(
        FakeCredentials(apiKey: '', mockFallback: false),
        httpClient: MockClient((_) async => fail('must not hit the network')),
      );
      final res = await client.getTrips('8600626', '8600512');
      expect(res.failure?.kind, ApiFailureKind.noApiKey);
      expect(res.data, isEmpty);
    });

    test('with a key, a failed request never falls back to demo data', () async {
      final client = RejseplanenApiClient(
        FakeCredentials(mockFallback: true),
        httpClient: MockClient((_) async => http.Response('{"errorCode":"API_AUTH"}', 401)),
      );
      final res = await client.getDepartureBoard('8600626');
      expect(res.source, DataSource.live);
      expect(res.failure?.kind, ApiFailureKind.invalidKey);
      expect(res.data, isEmpty);
    });

    test('an empty live board is a valid answer, not a failure', () async {
      final client = RejseplanenApiClient(
        FakeCredentials(),
        httpClient: MockClient((_) async => http.Response('{"Departure":[]}', 200)),
      );
      final res = await client.getDepartureBoard('8600626');
      expect(res.source, DataSource.live);
      expect(res.hasFailure, isFalse);
      expect(res.data, isEmpty);
    });
  });

  group('requests', () {
    test('numeric stop ids are sent as-is and accessId is attached', () async {
      late Uri seen;
      final client = RejseplanenApiClient(
        FakeCredentials(),
        httpClient: MockClient((req) async {
          seen = req.url;
          return http.Response.bytes(_utf8(fixtureBody('departure_board.json')), 200);
        }),
      );
      final res = await client.getDepartureBoard('8600626');
      expect(seen.path, '/api/departureBoard');
      expect(seen.queryParameters['id'], '8600626');
      expect(seen.queryParameters['accessId'], 'test-key');
      expect(seen.queryParameters['format'], 'json');
      expect(seen.queryParameters.containsKey('products'), isFalse);
      expect(res.data, hasLength(6));
    });

    test('mode filters become a products bitmask', () async {
      late Uri seen;
      final client = RejseplanenApiClient(
        FakeCredentials(),
        httpClient: MockClient((req) async {
          seen = req.url;
          return http.Response('{"Trip":[]}', 200);
        }),
      );
      await client.getTrips('8600626', '8600512', useBus: false);
      final mask = int.parse(seen.queryParameters['products']!);
      expect(mask & TransitProducts.bus, 0);
      expect(mask & TransitProducts.train, TransitProducts.train);
      expect(mask & TransitProducts.metro, TransitProducts.metro);
    });

    test('a station saved by name only is resolved once', () async {
      var lookups = 0;
      final client = RejseplanenApiClient(
        FakeCredentials(),
        httpClient: MockClient((req) async {
          if (req.url.path.endsWith('location.name')) {
            lookups++;
            return http.Response.bytes(_utf8(fixtureBody('location_name_station.json')), 200);
          }
          expect(req.url.queryParameters['id'], startsWith('A=1@O=Nørreport'));
          return http.Response('{"Departure":[]}', 200);
        }),
      );
      await client.getDepartureBoard('Nørreport St.');
      await client.getDepartureBoard('Nørreport St.');
      expect(lookups, 1);
    });

    test('HTTP 400 with an API error body is an invalid request', () async {
      final client = RejseplanenApiClient(
        FakeCredentials(),
        httpClient: MockClient((_) async => http.Response(fixtureBody('error_invalid_location.json'), 400)),
      );
      final res = await client.getDepartureBoard('1');
      expect(res.failure?.kind, ApiFailureKind.invalidRequest);
      expect(res.failure?.detail, contains('SVC_LOC'));
    });

    test('quota and server errors are classified', () async {
      for (final (status, kind) in [
        (429, ApiFailureKind.quotaExceeded),
        (503, ApiFailureKind.server),
        (403, ApiFailureKind.invalidKey),
      ]) {
        final client = RejseplanenApiClient(
          FakeCredentials(),
          httpClient: MockClient((_) async => http.Response('', status)),
        );
        final res = await client.getDepartureBoard('8600626');
        expect(res.failure?.kind, kind, reason: 'HTTP $status');
      }
    });

    test('network errors are classified and redact the key', () async {
      final client = RejseplanenApiClient(
        FakeCredentials(apiKey: 'secret'),
        httpClient: MockClient((req) async => throw http.ClientException('Failed host lookup', req.url)),
      );
      final res = await client.getDepartureBoard('8600626');
      expect(res.failure?.kind, ApiFailureKind.network);
      expect(res.failure.toString(), isNot(contains('secret')));
    });
  });

  group('offline cache', () {
    test('a failed refresh shows the last good result, marked as cached', () async {
      final cache = InMemoryResponseCache();
      var online = true;
      final client = RejseplanenApiClient(
        FakeCredentials(),
        cache: cache,
        httpClient: MockClient((req) async {
          if (!online) throw http.ClientException('offline', req.url);
          return http.Response.bytes(_utf8(fixtureBody('departure_board.json')), 200);
        }),
      );

      final first = await client.getDepartureBoard('8600626');
      expect(first.source, DataSource.live);
      await Future<void>.delayed(Duration.zero); // let the cache write finish

      online = false;
      final second = await client.getDepartureBoard('8600626');
      expect(second.source, DataSource.cache);
      expect(second.failure?.kind, ApiFailureKind.network);
      expect(second.data, hasLength(6));
      expect(second.fetchedAt, isNotNull);
    });

    test('cache keys never contain the accessId', () {
      final key = RejseplanenApiClient.cacheKey('trip', {'accessId': 'secret', 'originId': '1'});
      expect(key, 'trip?originId=1');
    });

    test('an invalid key is not hidden behind cached data', () async {
      final cache = InMemoryResponseCache();
      await cache.write(
        RejseplanenApiClient.cacheKey('departureBoard', {'id': '8600626'}),
        fixtureBody('departure_board.json'),
      );
      final client = RejseplanenApiClient(
        FakeCredentials(),
        cache: cache,
        httpClient: MockClient((_) async => http.Response('', 401)),
      );
      final res = await client.getDepartureBoard('8600626');
      expect(res.source, DataSource.live);
      expect(res.failure?.kind, ApiFailureKind.invalidKey);
    });
  });

  test('testConnection reports a sample station or the failure', () async {
    final ok = RejseplanenApiClient(
      FakeCredentials(),
      httpClient: MockClient((_) async => http.Response.bytes(_utf8(fixtureBody('location_name_station.json')), 200)),
    );
    final res = await ok.testConnection();
    expect(res.success, isTrue);
    expect(res.sampleName, 'Nørreport St.');

    final bad = RejseplanenApiClient(FakeCredentials(), httpClient: MockClient((_) async => http.Response('', 401)));
    final res2 = await bad.testConnection(apiKey: 'wrong');
    expect(res2.success, isFalse);
    expect(res2.failure?.kind, ApiFailureKind.invalidKey);
  });

  test('extractJourneyRef handles URLs, params and bare refs', () {
    expect(RejseplanenApiClient.extractJourneyRef('https://x/api/journeyDetail?id=2%7C%23VN&x=1'), '2|#VN');
    expect(RejseplanenApiClient.extractJourneyRef('ref=abc'), 'abc');
    expect(RejseplanenApiClient.extractJourneyRef('2|#VN#1'), '2|#VN#1');
  });
}
