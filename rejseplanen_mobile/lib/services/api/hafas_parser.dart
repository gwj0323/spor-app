import '../../models/departure.dart';
import '../../models/station.dart';
import '../../models/trip.dart';
import '../location_service.dart';
import '../smart/crowding.dart';
import '../smart/notice_filter.dart';

/// Pure parsing of Rejseplanen REST API 2.0 (HAFAS) JSON responses.
///
/// Kept free of I/O so every function can be tested against the recorded
/// fixtures in test/fixtures/rejseplanen/.
class HafasParser {
  HafasParser._();

  // ---------------------------------------------------------------------------
  // Generic helpers
  // ---------------------------------------------------------------------------

  /// HAFAS maps a single element to an object and several to an array.
  static List<dynamic> asList(dynamic item) {
    if (item == null) return const [];
    if (item is List) return item;
    return [item];
  }

  static Map<String, dynamic> asMap(dynamic item) {
    if (item is Map<String, dynamic>) return item;
    if (item is Map) return Map<String, dynamic>.from(item);
    return const {};
  }

  static String _str(dynamic v) => v == null ? '' : v.toString();

  /// '16:35:00' or '16:35' -> '16:35'.
  static String formatTime(dynamic t) {
    final s = _str(t).trim();
    if (s.isEmpty) return '';
    final parts = s.split(':');
    if (parts.length >= 2) {
      return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
    }
    return s;
  }

  /// Accepts 'YYYY-MM-DD' (API 2.0) as well as the legacy 'dd.mm.yy[yy]'.
  static String? normalizeDate(String? d) {
    if (d == null) return null;
    final s = d.trim();
    if (s.isEmpty) return null;
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return s;
    final m = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{2,4})$').firstMatch(s);
    if (m != null) {
      var year = m.group(3)!;
      if (year.length == 2) year = '20$year';
      return '$year-${m.group(2)!.padLeft(2, '0')}-${m.group(1)!.padLeft(2, '0')}';
    }
    return s;
  }

  /// Combines a HAFAS date and time into a local DateTime, or null.
  static DateTime? dateTimeOf(String? date, String? time) {
    final d = normalizeDate(date);
    final t = formatTime(time);
    if (d == null || t.isEmpty) return null;
    return DateTime.tryParse('${d}T$t:00');
  }

  /// Parses an ISO 8601 duration such as 'PT1H30M' or 'P1DT2H5M' into minutes.
  /// Returns null for empty or unparseable input.
  static int? parseIsoDurationMinutes(dynamic value) {
    final s = _str(value).trim().toUpperCase();
    if (s.isEmpty) return null;
    final m = RegExp(r'^P(?!$)(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$').firstMatch(s);
    if (m == null) return null;
    int g(int i) => int.tryParse(m.group(i) ?? '') ?? 0;
    return g(1) * 1440 + g(2) * 60 + g(3) + (g(4) >= 30 ? 1 : 0);
  }

  /// Minutes between two times, using the dates when both are known so that
  /// midnight and multi-day spans are handled. Without dates, a span is
  /// assumed to be shorter than 24 hours.
  static int minutesBetween({required String fromTime, required String toTime, String? fromDate, String? toDate}) {
    final a = dateTimeOf(fromDate, fromTime);
    final b = dateTimeOf(toDate ?? fromDate, toTime);
    if (a != null && b != null) return b.difference(a).inMinutes;
    final p1 = formatTime(fromTime).split(':');
    final p2 = formatTime(toTime).split(':');
    if (p1.length < 2 || p2.length < 2) return 0;
    final m1 = (int.tryParse(p1[0]) ?? 0) * 60 + (int.tryParse(p1[1]) ?? 0);
    final m2 = (int.tryParse(p2[0]) ?? 0) * 60 + (int.tryParse(p2[1]) ?? 0);
    var diff = m2 - m1;
    if (diff < 0) diff += 1440;
    return diff;
  }

  /// Delay in minutes (never negative). Early running counts as on time.
  static int delayMinutes({
    required String time,
    required String date,
    required String rtTime,
    required String rtDate,
  }) {
    if (rtTime.isEmpty) return 0;
    final a = dateTimeOf(date, time);
    final b = dateTimeOf(rtDate.isNotEmpty ? rtDate : date, rtTime);
    int diff;
    if (a != null && b != null) {
      diff = b.difference(a).inMinutes;
    } else {
      diff = minutesBetween(fromTime: time, toTime: rtTime);
      if (diff > 720) diff -= 1440;
    }
    return diff > 0 ? diff : 0;
  }

  /// User-facing texts from a `Notes` object. Only type 'A' notes are meant
  /// for passengers; type 'I' notes carry internal data such as line colours.
  static List<String> noteTexts(dynamic notes) {
    final raw = notes is Map ? notes['Note'] : notes;
    final out = <String>[];
    for (final n in asList(raw)) {
      if (n is! Map) continue;
      final type = _str(n['type']).toUpperCase();
      if (type.isNotEmpty && type != 'A') continue;
      final text = _str(n['value'] ?? n['txtN'] ?? n['text']).trim();
      if (text.isNotEmpty) out.add(text);
    }
    return out;
  }

  /// Head + text of every active message in a `Messages` object, or only of
  /// those that pass [where].
  static List<String> messageTexts(dynamic messages, {bool Function(Map<String, dynamic> message)? where}) {
    final raw = messages is Map ? messages['Message'] : messages;
    final out = <String>[];
    for (final m in asList(raw)) {
      if (m is String) {
        if (m.trim().isNotEmpty) out.add(m.trim());
        continue;
      }
      if (m is! Map) continue;
      if (m['act'] == false) continue;
      if (where != null && !where(asMap(m))) continue;
      final head = _str(m['head']).trim();
      final text = _str(m['text']).trim();
      if (head.isNotEmpty && text.isNotEmpty && !text.startsWith(head)) {
        out.add('$head $text');
      } else if (head.isNotEmpty || text.isNotEmpty) {
        out.add(head.isNotEmpty ? head : text);
      }
    }
    return out;
  }

  static List<String> _dedupe(Iterable<String> items) {
    final seen = <String>{};
    return [
      for (final i in items)
        if (seen.add(i)) i,
    ];
  }

  static String? _journeyRef(Map<String, dynamic> obj) {
    final j = obj['JourneyDetailRef'] ?? obj['journeyDetailRef'];
    if (j is Map) return j['ref']?.toString();
    if (j is String && j.isNotEmpty) return j;
    return null;
  }

  static String _platformText(dynamic p) => p is Map ? _str(p['text']) : '';

  /// The first non-empty track among the given keys and platform objects.
  static String _track(Map<String, dynamic> s, List<String> keys) {
    for (final k in keys) {
      final v = s[k];
      final t = v is Map ? _platformText(v) : _str(v);
      if (t.trim().isNotEmpty) return t.trim();
    }
    return '-';
  }

  // ---------------------------------------------------------------------------
  // Errors
  // ---------------------------------------------------------------------------

  /// Extracts `errorCode`/`errorText` from an API error body, if any.
  static ({String code, String text})? parseErrorBody(dynamic json) {
    if (json is! Map) return null;
    final code = _str(json['errorCode']);
    final text = _str(json['errorText']);
    if (code.isEmpty && text.isEmpty) return null;
    return (code: code, text: text);
  }

  // ---------------------------------------------------------------------------
  // Locations
  // ---------------------------------------------------------------------------

  /// Two stops with the same name within this distance are the same place.
  static const double _samePlaceMetres = 1000;

  /// With [mergeSameName], stops of one station that share its name become
  /// one entry (the main one, where the API marks it), and stations in
  /// different towns that share a name get their lines as [Station.desc].
  static List<Station> parseLocations(dynamic json, {bool mergeSameName = false}) {
    final out = <Station>[];
    final main = <Station>{};
    final lines = <Station, String>{};
    for (final item in asList(asMap(json)['stopLocationOrCoordLocation'])) {
      if (item is! Map) continue;
      final isStop = item['StopLocation'] != null;
      final loc = asMap(item['StopLocation'] ?? item['CoordLocation']);
      if (loc.isEmpty) continue;
      final id = _str(loc['id']);
      final extId = _str(loc['extId']);
      final name = _str(loc['name']);
      if (name.isEmpty || (id.isEmpty && extId.isEmpty)) continue;
      final type = isStop ? 'ST' : (_str(loc['type']).isNotEmpty ? _str(loc['type']) : 'ADR');
      final dist = loc['dist'];
      out.add(
        Station(
          id: id.isNotEmpty ? id : extId,
          extId: extId,
          name: name,
          lat: (loc['lat'] is num) ? (loc['lat'] as num).toDouble() : 0.0,
          lon: (loc['lon'] is num) ? (loc['lon'] as num).toDouble() : 0.0,
          types: [type],
          distance: dist is num ? '${dist.round()} m' : null,
        ),
      );
      if (loc['isMainMast'] == true) main.add(out.last);
      lines[out.last] = _dedupe([
        for (final p in asList(loc['productAtStop']))
          if (p is Map && _str(p['name']).isNotEmpty) _str(p['name']),
      ]).take(4).join(', ');
    }
    return mergeSameName ? _mergeSameName(out, main, lines) : out;
  }

  static List<Station> _mergeSameName(List<Station> found, Set<Station> main, Map<Station, String> lines) {
    String key(Station s) => '${s.types.first}|${s.name.trim().toLowerCase()}';
    final out = <Station>[];
    for (final s in found) {
      final i = out.indexWhere(
        (o) =>
            key(o) == key(s) &&
            (o.id == s.id || LocationService.metresBetween(o.lat, o.lon, s.lat, s.lon) <= _samePlaceMetres),
      );
      if (i < 0) {
        out.add(s);
      } else if (main.contains(s) && !main.contains(out[i])) {
        out[i] = s;
      }
    }
    return [
      for (final s in out)
        if (out.where((o) => key(o) == key(s)).length > 1 && (lines[s] ?? '').isNotEmpty)
          Station(
            id: s.id,
            extId: s.extId,
            name: s.name,
            lat: s.lat,
            lon: s.lon,
            types: s.types,
            desc: lines[s],
            distance: s.distance,
          )
        else
          s,
    ];
  }

  // ---------------------------------------------------------------------------
  // Departure / arrival boards
  // ---------------------------------------------------------------------------

  static List<Departure> parseBoard(dynamic json, {required bool arrival}) {
    final root = asMap(json);
    final key = arrival ? 'Arrival' : 'Departure';
    var raw = root[key];
    if (raw == null) {
      final board = asMap(root[arrival ? 'ArrivalBoard' : 'DepartureBoard']);
      raw = board[key];
    }

    final out = <Departure>[];
    for (final item in asList(raw)) {
      if (item is! Map) continue;
      final d = asMap(item);
      final product = asMap(d['ProductAtStop'] ?? asList(d['Product']).firstOrNull);

      final time = formatTime(d['time']);
      final date = normalizeDate(_str(d['date'])) ?? '';
      final hasRealtime = _str(d['rtTime']).isNotEmpty;
      final rtTime = hasRealtime ? formatTime(d['rtTime']) : time;
      final rtDate = normalizeDate(_str(d['rtDate'])) ?? date;
      final delay = hasRealtime ? delayMinutes(time: time, date: date, rtTime: rtTime, rtDate: rtDate) : 0;

      String status;
      if (d['cancelled'] == true || _str(d['cancelled']) == 'true') {
        status = 'cancelled';
      } else if (d['partCancelled'] == true) {
        status = 'part_cancelled';
      } else if (delay >= 5) {
        status = 'delayed';
      } else if (delay > 0) {
        status = 'minor_delay';
      } else {
        status = 'normal';
      }

      // Only service messages (disruptions) go on the board row. Notes are
      // amenities such as "Mulighed for internet" and would drown them out.
      // A lift out of order at some other station is left out.
      final texts = _dedupe(messageTexts(d['Messages'], where: (m) => NoticeFilter.matters(m, from: _str(d['stop']))));

      out.add(
        Departure(
          name: _str(d['name']).isNotEmpty ? _str(d['name']) : _str(product['name']),
          type: _str(product['catOut']).isNotEmpty ? _str(product['catOut']) : 'TOG',
          stop: _str(d['stop']),
          direction: arrival
              ? (_str(d['origin']).isNotEmpty ? _str(d['origin']) : _str(d['stop']))
              : (_str(d['direction']).isNotEmpty ? _str(d['direction']) : _str(d['stop'])),
          time: time,
          date: date,
          rtTime: rtTime,
          rtDate: rtDate,
          track: _track(d, const ['rtTrack', 'track', 'rtPlatform', 'platform']),
          delay: delay,
          status: status,
          messages: texts.join(' · '),
          journeyDetailRef: _journeyRef(d),
          hasRealtime: hasRealtime,
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Trips
  // ---------------------------------------------------------------------------

  static double? _coord(dynamic v) => v is num && v != 0 ? v.toDouble() : null;

  static TripStop _legEnd(Map<String, dynamic> s) {
    final time = formatTime(s['time']);
    final hasRt = _str(s['rtTime']).isNotEmpty;
    return TripStop(
      name: _str(s['name']),
      time: time,
      date: normalizeDate(_str(s['date'])) ?? '',
      track: _track(s, const ['rtTrack', 'track', 'rtPlatform', 'platform']),
      rtTime: hasRt ? formatTime(s['rtTime']) : time,
      rtDate: normalizeDate(_str(s['rtDate'])) ?? '',
      cancelled: s['cancelled'] == true,
      hasRealtime: hasRt,
      lat: _coord(s['lat']),
      lon: _coord(s['lon']),
    );
  }

  /// A stop of a passlist (`trip?passlist=1`) or of `journeyDetail`. These use
  /// dep*/arr* prefixed fields rather than plain time/track.
  static TripStop parsePassStop(Map<String, dynamic> s) {
    final dep = formatTime(s['depTime']);
    final arr = formatTime(s['arrTime']);
    final time = dep.isNotEmpty ? dep : (arr.isNotEmpty ? arr : formatTime(s['time']));
    final rtDep = formatTime(s['rtDepTime']);
    final rtArr = formatTime(s['rtArrTime']);
    final rtTime = dep.isNotEmpty
        ? (rtDep.isNotEmpty ? rtDep : time)
        : (rtArr.isNotEmpty ? rtArr : (formatTime(s['rtTime']).isNotEmpty ? formatTime(s['rtTime']) : time));
    final date =
        normalizeDate(
          _str(s['depDate']).isNotEmpty
              ? _str(s['depDate'])
              : (_str(s['arrDate']).isNotEmpty ? _str(s['arrDate']) : _str(s['date'])),
        ) ??
        '';
    final rtDate = normalizeDate(_str(s['rtDepDate']).isNotEmpty ? _str(s['rtDepDate']) : _str(s['rtArrDate'])) ?? '';
    return TripStop(
      name: _str(s['name']).isNotEmpty ? _str(s['name']) : _str(s['stop']),
      time: time,
      date: date,
      track: _track(s, const [
        'rtDepTrack',
        'depTrack',
        'rtArrTrack',
        'arrTrack',
        'rtTrack',
        'track',
        'rtDepPlatform',
        'depPlatform',
        'rtArrPlatform',
        'arrPlatform',
        'rtPlatform',
        'platform',
      ]),
      rtTime: rtTime,
      rtDate: rtDate,
      cancelled: s['cancelled'] == true || s['depCncl'] == true || s['arrCncl'] == true,
      lat: _coord(s['lat']),
      lon: _coord(s['lon']),
    );
  }

  static List<TripStop> _stops(dynamic stops) {
    final raw = stops is Map ? stops['Stop'] : stops;
    return [
      for (final s in asList(raw))
        if (s is Map && _str(s['name'] ?? s['stop']).trim().isNotEmpty) parsePassStop(asMap(s)),
    ];
  }

  static TripLeg parseLeg(Map<String, dynamic> leg) {
    final legType = _str(leg['type']).toUpperCase();
    final isWalk = TripLeg.walkTypes.contains(legType);
    final product = asMap(asList(leg['Product']).firstOrNull);
    final cat = _str(product['catOut']);
    final stops = _stops(leg['Stops']);

    // Disruption messages first, then passenger notes (reservations, bikes, ...).
    // Of the messages, those about this part of the route come before the rest.
    final from = asMap(leg['Origin']);
    final to = asMap(leg['Destination']);
    int? index(Map<String, dynamic> s) => s['routeIdx'] is num ? (s['routeIdx'] as num).toInt() : null;
    final notices = _dedupe(
      messageTexts(
        leg['Messages'],
        where: (m) => NoticeFilter.matters(
          m,
          from: _str(from['name']),
          to: _str(to['name']),
          fromIdx: index(from),
          toIdx: index(to),
        ),
      ),
    );
    final messages = messageTexts(leg['Messages']);
    final texts = _dedupe([...notices, ...messages, ...noteTexts(leg['Notes'])]);

    return TripLeg(
      type: isWalk ? 'WALK' : (cat.isNotEmpty ? cat : (legType.isNotEmpty ? legType : 'TOG')),
      name: _str(leg['name']).isNotEmpty ? _str(leg['name']) : _str(product['name']),
      direction: _str(leg['direction']),
      origin: _legEnd(asMap(leg['Origin'])),
      destination: _legEnd(asMap(leg['Destination'])),
      notes: texts.join('\n'),
      notices: notices,
      crowding: parseCrowding(leg['Occupancy'] ?? from['Occupancy']),
      fewerCars: messages.any(saysFewerCars),
      journeyDetailRef: _journeyRef(leg),
      stops: stops.isEmpty ? null : stops,
      cancelled: leg['cancelled'] == true || leg['partCancelled'] == true,
    );
  }

  static List<TripProposal> parseTrips(dynamic json, {required String originId, required String destId}) {
    final root = asMap(json);
    var raw = root['Trip'];
    raw ??= asMap(root['TripList'])['Trip'];

    final out = <TripProposal>[];
    var idx = 1;
    for (final item in asList(raw)) {
      if (item is! Map) continue;
      final t = asMap(item);
      final legs = [
        for (final l in asList(asMap(t['LegList'])['Leg']))
          if (l is Map) parseLeg(asMap(l)),
      ];
      if (legs.isEmpty) continue;

      final first = legs.first.origin;
      final last = legs.last.destination;

      final duration =
          parseIsoDurationMinutes(t['rtDuration']) ??
          parseIsoDurationMinutes(t['duration']) ??
          minutesBetween(
            fromTime: first.time,
            toTime: last.time,
            fromDate: first.date,
            toDate: last.date.isNotEmpty ? last.date : null,
          );

      final rides = legs.where((l) => !l.isWalk).length;
      final transfers = t['transferCount'] is num ? (t['transferCount'] as num).toInt() : (rides > 0 ? rides - 1 : 0);

      out.add(
        TripProposal(
          idx: '${originId}_${destId}_${first.date}_${first.time}_${last.time}_${idx++}',
          durationMin: duration < 0 ? 0 : duration,
          depTime: first.time,
          arrTime: last.time,
          changes: transfers,
          legs: legs,
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Journey detail
  // ---------------------------------------------------------------------------

  static List<TripStop> parseJourneyStops(dynamic json) {
    final root = asMap(json);
    final journey = root['JourneyDetail'] is Map ? asMap(root['JourneyDetail']) : root;
    return _stops(journey['Stops'] ?? journey['Stop']);
  }
}
