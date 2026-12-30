import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/departure.dart';
import '../models/station.dart';
import '../models/trip.dart';
import 'api/api_result.dart';
import 'api/hafas_parser.dart';
import 'api/response_cache.dart';
import 'location_service.dart';
import 'mock_data.dart';
import 'smart/delay_history.dart';

export 'api/api_result.dart';

/// What the client needs from the app settings.
abstract class ApiCredentials {
  String get apiKey;
  String get baseUrl;

  /// Show built-in sample data when no API key is set.
  bool get mockFallback;
}

/// Result of [RejseplanenApiClient.testConnection].
class ConnectionTestResult {
  final bool success;
  final ApiFailure? failure;
  final int stationCount;
  final String? sampleName;
  const ConnectionTestResult({required this.success, this.failure, this.stationCount = 0, this.sampleName});
}

/// Transit modes the user can filter on, mapped to the HAFAS `products`
/// bitmask. The API ignores useBus/useTrain/useMetro, so the bitmask is the
/// only filter that works.
class TransitProducts {
  TransitProducts._();

  // Train classes: IC, ICL, Re, other trains (DSB-U, ECE, train bus), S-tog.
  static const int train = 1 | 2 | 4 | 8 | 16;
  // Bus classes: city/regional bus and other buses (express, night).
  static const int bus = 32 | 64;
  static const int metro = 1024;

  /// Classes that are not covered by any filter (e.g. ferries, light rail).
  /// They are always included so filtering on one mode never hides them.
  static const int other = 128 | 256 | 512 | 2048 | 4096 | 8192;

  /// Bitmask for the selected modes, or null when all are selected and the
  /// parameter can be left out.
  static int? mask({required bool train, required bool bus, required bool metro}) {
    if (train && bus && metro) return null;
    var m = other;
    if (train) m |= TransitProducts.train;
    if (bus) m |= TransitProducts.bus;
    if (metro) m |= TransitProducts.metro;
    return m;
  }
}

class RejseplanenApiClient {
  static const String defaultBaseUrl = 'https://www.rejseplanen.dk/api';

  final ApiCredentials credentials;
  final http.Client _http;
  final ResponseCache _cache;

  /// Station name -> HAFAS id, for stations saved by name only.
  final Map<String, String> _resolvedIds = {};
  static const int _maxResolvedIds = 200;

  /// Learns from live responses how late departures usually are.
  final DelayHistory? _delays;

  RejseplanenApiClient(this.credentials, {http.Client? httpClient, ResponseCache? cache, DelayHistory? delays})
    : _delays = delays,
      _http = httpClient ?? http.Client(),
      _cache = cache ?? const NoResponseCache();

  String get _apiKey => credentials.apiKey.trim();
  bool get _demoMode => _apiKey.isEmpty && credentials.mockFallback;

  static String _redact(Object e) => e.toString().replaceAll(RegExp(r'accessId=[^&\s)"]+'), 'accessId=***');

  static String sanitizeBaseUrl(String? url) {
    final raw = (url ?? '').trim().replaceAll(RegExp(r'/+$'), '');
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.scheme.toLowerCase() != 'https' || parsed.host.isEmpty) {
      return defaultBaseUrl;
    }
    return raw;
  }

  // ---------------------------------------------------------------------------
  // Transport
  // ---------------------------------------------------------------------------

  /// Cache key for a request: endpoint + sorted params, without the key.
  static String cacheKey(String endpoint, Map<String, String> params) {
    final entries = params.entries.where((e) => e.key != 'accessId').toList()..sort((a, b) => a.key.compareTo(b.key));
    return '$endpoint?${entries.map((e) => '${e.key}=${e.value}').join('&')}';
  }

  ApiFailure _failureForStatus(int status, String body) {
    String? detail;
    try {
      final parsed = HafasParser.parseErrorBody(jsonDecode(body));
      if (parsed != null) detail = '${parsed.code}: ${parsed.text}';
    } catch (_) {}
    final code = detail?.toUpperCase() ?? '';
    if (status == 401 || status == 403 || code.contains('API_AUTH') || code.contains('AUTH')) {
      return ApiFailure(ApiFailureKind.invalidKey, statusCode: status, detail: detail);
    }
    if (status == 429 || code.contains('QUOTA')) {
      return ApiFailure(ApiFailureKind.quotaExceeded, statusCode: status, detail: detail);
    }
    if (status >= 500) {
      return ApiFailure(ApiFailureKind.server, statusCode: status, detail: detail);
    }
    return ApiFailure(ApiFailureKind.invalidRequest, statusCode: status, detail: detail);
  }

  /// GETs [endpoint] and returns the decoded JSON body and the raw body.
  /// Throws [ApiException] with a classified failure.
  Future<(dynamic, String)> _getJson(
    String endpoint,
    Map<String, String> params, {
    Duration timeout = const Duration(seconds: 10),
    String? apiKeyOverride,
    String? baseUrlOverride,
  }) async {
    final key = apiKeyOverride?.trim() ?? _apiKey;
    if (key.isEmpty) throw const ApiException(ApiFailure(ApiFailureKind.noApiKey));
    final base = sanitizeBaseUrl(baseUrlOverride ?? credentials.baseUrl);
    final uri = Uri.parse('$base/$endpoint').replace(queryParameters: {...params, 'accessId': key, 'format': 'json'});

    http.Response resp;
    try {
      resp = await _http.get(uri, headers: const {'Accept': 'application/json'}).timeout(timeout);
    } on TimeoutException {
      throw const ApiException(ApiFailure(ApiFailureKind.timeout));
    } on SocketException catch (e) {
      throw ApiException(ApiFailure(ApiFailureKind.network, detail: _redact(e.message)));
    } on http.ClientException catch (e) {
      throw ApiException(ApiFailure(ApiFailureKind.network, detail: _redact(e.message)));
    } on HandshakeException catch (e) {
      throw ApiException(ApiFailure(ApiFailureKind.network, detail: _redact(e.message)));
    }

    final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (resp.statusCode != 200) {
      throw ApiException(_failureForStatus(resp.statusCode, body));
    }
    try {
      final decoded = jsonDecode(body);
      // Some errors come back as 200 with an error object.
      final err = HafasParser.parseErrorBody(decoded);
      if (err != null) {
        throw ApiException(_failureForStatus(400, body));
      }
      return (decoded, body);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException(ApiFailure(ApiFailureKind.badResponse, detail: _redact(e)));
    }
  }

  /// Runs a live request, caching successful bodies. When the request fails
  /// for a transient reason and a cached body exists, returns the cached
  /// data with [DataSource.cache] and the failure.
  Future<ApiResult<T>> _cachedRequest<T>(
    String endpoint,
    Map<String, String> params,
    T Function(dynamic json) parse,
    T empty, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final key = cacheKey(endpoint, params);
    try {
      final (json, body) = await _getJson(endpoint, params, timeout: timeout);
      final data = parse(json);
      unawaited(_cache.write(key, body));
      return ApiResult(data);
    } on ApiException catch (e) {
      debugPrint('[ApiClient] $endpoint failed: ${e.failure}');
      if (e.failure.isTransient) {
        final cached = await _cache.read(key);
        if (cached != null) {
          try {
            final data = parse(jsonDecode(cached.body));
            return ApiResult(data, source: DataSource.cache, failure: e.failure, fetchedAt: cached.fetchedAt);
          } catch (_) {}
        }
      }
      return ApiResult.failed(empty, e.failure);
    }
  }

  /// Accepts HAFAS ids ('A=1@...'), numeric stop ids and coordinates as-is.
  /// Older saved entries may only carry a station name; those are resolved
  /// with one location lookup and remembered.
  Future<String> _resolveStationId(String idOrName) async {
    final q = idOrName.trim();
    if (q.isEmpty || q.startsWith('A=') || RegExp(r'^\d+$').hasMatch(q)) return q;
    final known = _resolvedIds[q];
    if (known != null) return known;
    try {
      final (json, _) = await _getJson('location.name', {
        'input': q,
        'maxNo': '1',
      }, timeout: const Duration(seconds: 6));
      final found = HafasParser.parseLocations(json);
      if (found.isNotEmpty) {
        if (_resolvedIds.length >= _maxResolvedIds) _resolvedIds.remove(_resolvedIds.keys.first);
        _resolvedIds[q] = found.first.id;
        return found.first.id;
      }
    } on ApiException catch (e) {
      debugPrint('[ApiClient] resolve "$q" failed: ${e.failure}');
    }
    return q;
  }

  // ---------------------------------------------------------------------------
  // Endpoints
  // ---------------------------------------------------------------------------

  Future<ConnectionTestResult> testConnection({String? apiKey, String? baseUrl}) async {
    final key = (apiKey ?? _apiKey).trim();
    if (key.isEmpty) {
      return const ConnectionTestResult(success: false, failure: ApiFailure(ApiFailureKind.noApiKey));
    }
    try {
      final (json, _) = await _getJson(
        'location.name',
        {'input': 'København H'},
        apiKeyOverride: key,
        baseUrlOverride: baseUrl,
        timeout: const Duration(seconds: 8),
      );
      final stations = HafasParser.parseLocations(json);
      return ConnectionTestResult(
        success: true,
        stationCount: stations.length,
        sampleName: stations.isNotEmpty ? stations.first.name : null,
      );
    } on ApiException catch (e) {
      return ConnectionTestResult(success: false, failure: e.failure);
    }
  }

  static const int _fewResults = 5;

  Future<ApiResult<List<Station>>> searchLocations(String query) async {
    if (_demoMode) return ApiResult(MockData.searchStations(query), source: DataSource.demo);
    if (_apiKey.isEmpty) return const ApiResult.failed([], ApiFailure(ApiFailureKind.noApiKey));
    if (query.trim().isEmpty) return const ApiResult([]);

    try {
      // Ask for more than are shown: one station can come back many times.
      Future<List<dynamic>> find(String input) async {
        final (json, _) = await _getJson('location.name', {
          'input': input,
          'maxNo': '30',
        }, timeout: const Duration(seconds: 7));
        return HafasParser.asList(HafasParser.asMap(json)['stopLocationOrCoordLocation']);
      }

      List<Station> merge(List<dynamic> found) =>
          HafasParser.parseLocations({'stopLocationOrCoordLocation': found}, mergeSameName: true);

      final name = query.trim();
      final found = await find(name);
      var results = merge(found);
      // A name that fits a station exactly ("Roskilde") can bring back only
      // that station; the question mark makes HAFAS look for longer names too.
      if (results.length < _fewResults && !name.endsWith('?')) {
        try {
          results = merge([...found, ...await find('$name?')]);
        } on ApiException catch (e) {
          debugPrint('[ApiClient] wider search failed: ${e.failure}');
        }
      }
      results = results.take(15).toList();
      for (final s in results) {
        if (s.types.contains('ST') && _resolvedIds.length < _maxResolvedIds) _resolvedIds[s.name] = s.id;
      }
      return ApiResult(results);
    } on ApiException catch (e) {
      return ApiResult.failed(const [], e.failure);
    }
  }

  List<Station> _demoNearby(double lat, double lon, int maxNo) {
    final mock = List<Station>.from(MockData.stations);
    double d2(Station s) => (s.lat - lat) * (s.lat - lat) + (s.lon - lon) * (s.lon - lon);
    mock.sort((a, b) => d2(a).compareTo(d2(b)));
    return mock
        .take(maxNo)
        .map(
          (s) => Station(
            id: s.id,
            extId: s.extId,
            name: s.name,
            lat: s.lat,
            lon: s.lon,
            types: s.types,
            desc: s.desc,
            distance: LocationService.formatDistance(lat, lon, s.lat, s.lon),
          ),
        )
        .toList();
  }

  Future<ApiResult<List<Station>>> nearbyStops(
    double lat,
    double lon, {
    int maxNo = 15,
    int radiusMeters = 10000,
  }) async {
    if (!LocationService.isInDenmark(lat, lon)) {
      if (_demoMode) {
        return ApiResult(
          _demoNearby(lat, lon, maxNo),
          source: DataSource.demo,
          failure: const ApiFailure(ApiFailureKind.outsideDenmark),
        );
      }
      return const ApiResult.failed([], ApiFailure(ApiFailureKind.outsideDenmark));
    }
    if (_demoMode) return ApiResult(_demoNearby(lat, lon, maxNo), source: DataSource.demo);
    if (_apiKey.isEmpty) return const ApiResult.failed([], ApiFailure(ApiFailureKind.noApiKey));

    try {
      final (json, _) = await _getJson('location.nearbystops', {
        'originCoordLat': lat.toStringAsFixed(6),
        'originCoordLong': lon.toStringAsFixed(6),
        'maxNo': '$maxNo',
        'r': '$radiusMeters',
      }, timeout: const Duration(seconds: 7));
      final results = HafasParser.parseLocations(json).map((s) {
        if (s.distance != null || s.lat == 0.0) return s;
        return Station(
          id: s.id,
          extId: s.extId,
          name: s.name,
          lat: s.lat,
          lon: s.lon,
          types: s.types,
          distance: LocationService.formatDistance(lat, lon, s.lat, s.lon),
        );
      }).toList();
      return ApiResult(results);
    } on ApiException catch (e) {
      return ApiResult.failed(const [], e.failure);
    }
  }

  Future<ApiResult<List<Departure>>> _board(
    String endpoint,
    String stationId, {
    required bool arrival,
    String? dateStr,
    String? timeStr,
    bool useBus = true,
    bool useTrain = true,
    bool useMetro = true,
  }) async {
    if (_demoMode) {
      return ApiResult(
        arrival ? MockData.getArrivals(stationId) : MockData.getDepartures(stationId),
        source: DataSource.demo,
      );
    }
    if (_apiKey.isEmpty) return const ApiResult.failed([], ApiFailure(ApiFailureKind.noApiKey));

    final params = <String, String>{'id': await _resolveStationId(stationId)};
    final products = TransitProducts.mask(train: useTrain, bus: useBus, metro: useMetro);
    if (products != null) params['products'] = '$products';
    final date = HafasParser.normalizeDate(dateStr);
    if (date != null) params['date'] = date;
    if (timeStr != null && timeStr.isNotEmpty) params['time'] = HafasParser.formatTime(timeStr);

    final res = await _cachedRequest(
      endpoint,
      params,
      (json) => HafasParser.parseBoard(json, arrival: arrival),
      const <Departure>[],
    );
    if (!arrival && !res.hasFailure) unawaited(_delays?.recordBoard(res.data));
    return res;
  }

  Future<ApiResult<List<Departure>>> getDepartureBoard(
    String stationId, {
    String? dateStr,
    String? timeStr,
    bool useBus = true,
    bool useTrain = true,
    bool useMetro = true,
  }) => _board(
    'departureBoard',
    stationId,
    arrival: false,
    dateStr: dateStr,
    timeStr: timeStr,
    useBus: useBus,
    useTrain: useTrain,
    useMetro: useMetro,
  );

  Future<ApiResult<List<Departure>>> getArrivalBoard(
    String stationId, {
    String? dateStr,
    String? timeStr,
    bool useBus = true,
    bool useTrain = true,
    bool useMetro = true,
  }) => _board(
    'arrivalBoard',
    stationId,
    arrival: true,
    dateStr: dateStr,
    timeStr: timeStr,
    useBus: useBus,
    useTrain: useTrain,
    useMetro: useMetro,
  );

  /// Trips from [originId], or from the point [originLat], [originLon] when
  /// both are given. With [passlist] every ride also lists the stops on the
  /// way, which the map needs to draw it.
  Future<ApiResult<List<TripProposal>>> getTrips(
    String originId,
    String destId, {
    double? originLat,
    double? originLon,
    String? dateStr,
    String? timeStr,
    bool searchForArrival = false,
    bool passlist = false,
    bool useBus = true,
    bool useTrain = true,
    bool useMetro = true,
  }) async {
    if (_demoMode) return ApiResult(MockData.getTrips(originId, destId), source: DataSource.demo);
    if (_apiKey.isEmpty) return const ApiResult.failed([], ApiFailure(ApiFailureKind.noApiKey));

    final fromPoint = originLat != null && originLon != null;
    final ids = await Future.wait([
      fromPoint ? Future.value('') : _resolveStationId(originId),
      _resolveStationId(destId),
    ]);
    final params = <String, String>{
      if (fromPoint) ...{
        'originCoordLat': originLat.toStringAsFixed(6),
        'originCoordLong': originLon.toStringAsFixed(6),
      } else
        'originId': ids[0],
      'destId': ids[1],
      'searchForArrival': searchForArrival ? '1' : '0',
      if (passlist) 'passlist': '1',
    };
    final products = TransitProducts.mask(train: useTrain, bus: useBus, metro: useMetro);
    if (products != null) params['products'] = '$products';
    final date = HafasParser.normalizeDate(dateStr);
    if (date != null) params['date'] = date;
    if (timeStr != null && timeStr.isNotEmpty) params['time'] = HafasParser.formatTime(timeStr);

    final res = await _cachedRequest(
      'trip',
      params,
      (json) => HafasParser.parseTrips(json, originId: originId, destId: destId),
      const <TripProposal>[],
      timeout: const Duration(seconds: 15),
    );
    if (!res.hasFailure) unawaited(_delays?.recordTrips(res.data));
    return res;
  }

  /// Extracts the raw journey reference from a full URL, a 'ref=' / 'id='
  /// parameter string or a bare reference token.
  static String extractJourneyRef(String refUrlOrParam) {
    var ref = refUrlOrParam.trim();
    final m = RegExp(r'(?:^|[?&])(?:id|ref)=([^&]+)').firstMatch(ref);
    if (m != null) ref = m.group(1)!;
    if (ref.contains('%')) {
      try {
        ref = Uri.decodeQueryComponent(ref);
      } catch (_) {}
    }
    return ref;
  }

  /// Intermediate stops of one vehicle journey.
  Future<ApiResult<List<TripStop>>> getJourneyDetail(
    String refUrlOrParam, {
    String? legName,
    String? originName,
    String? destName,
    String? timeStr,
    String? dateStr,
  }) async {
    if (_demoMode || refUrlOrParam.startsWith('mock')) {
      if (!_demoMode) return const ApiResult([]);
      return ApiResult(
        MockData.getJourneyStops(
          legName: legName,
          originName: originName,
          destName: destName,
          timeStr: timeStr,
          dateStr: dateStr,
        ),
        source: DataSource.demo,
      );
    }
    if (_apiKey.isEmpty) return const ApiResult.failed([], ApiFailure(ApiFailureKind.noApiKey));
    if (refUrlOrParam.trim().isEmpty) return const ApiResult([]);

    return _cachedRequest(
      'journeyDetail',
      {'id': extractJourneyRef(refUrlOrParam)},
      HafasParser.parseJourneyStops,
      const <TripStop>[],
    );
  }
}
