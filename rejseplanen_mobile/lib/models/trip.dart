class TripStop {
  final String name;
  final String time;
  final String date;
  final String track;
  final String rtTime;

  /// Real-time date, when it differs from [date] (e.g. a delay past midnight).
  final String rtDate;
  final bool cancelled;

  /// Position, when the source gives one; used to draw the trip on the map.
  final double? lat;
  final double? lon;

  TripStop({
    required this.name,
    required this.time,
    required this.date,
    required this.track,
    required this.rtTime,
    this.rtDate = '',
    this.cancelled = false,
    this.lat,
    this.lon,
  });

  factory TripStop.fromJson(Map<String, dynamic> json) {
    return TripStop(
      name: json['name']?.toString() ?? '',
      time: json['time']?.toString() ?? '',
      date: json['date']?.toString() ?? '',
      track: json['track']?.toString() ?? '-',
      rtTime: json['rtTime']?.toString() ?? json['time']?.toString() ?? '',
      rtDate: json['rtDate']?.toString() ?? '',
      cancelled: json['cancelled'] == true,
      lat: (json['lat'] as num?)?.toDouble(),
      lon: (json['lon'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'time': time,
    'date': date,
    'track': track,
    'rtTime': rtTime,
    if (rtDate.isNotEmpty) 'rtDate': rtDate,
    if (cancelled) 'cancelled': true,
    if (lat != null) 'lat': lat,
    if (lon != null) 'lon': lon,
  };
}

class TripLeg {
  /// Product category (e.g. 'IC', 'S-Tog', 'MET', 'Bus') or 'WALK'.
  final String type;
  final String name;
  final String direction;
  final TripStop origin;
  final TripStop destination;

  /// User-facing notes and service messages for this leg, one per line.
  final String notes;
  final String? journeyDetailRef;
  final List<TripStop>? stops;
  final bool cancelled;

  TripLeg({
    required this.type,
    required this.name,
    required this.direction,
    required this.origin,
    required this.destination,
    required this.notes,
    this.journeyDetailRef,
    this.stops,
    this.cancelled = false,
  });

  factory TripLeg.fromJson(Map<String, dynamic> json) {
    List<TripStop>? parsedStops;
    if (json['stops'] is List) {
      parsedStops = (json['stops'] as List)
          .whereType<Map<dynamic, dynamic>>()
          .map((s) => TripStop.fromJson(Map<String, dynamic>.from(s)))
          .toList();
    }

    Map<String, dynamic> asMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

    return TripLeg(
      type: json['type']?.toString() ?? 'TOG',
      name: json['name']?.toString() ?? 'Leg',
      direction: json['direction']?.toString() ?? '',
      origin: TripStop.fromJson(asMap(json['origin'])),
      destination: TripStop.fromJson(asMap(json['destination'])),
      notes: json['notes']?.toString() ?? '',
      journeyDetailRef: json['journeyDetailRef']?.toString(),
      stops: parsedStops,
      cancelled: json['cancelled'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': type,
    'name': name,
    'direction': direction,
    'origin': origin.toJson(),
    'destination': destination.toJson(),
    'notes': notes,
    if (journeyDetailRef != null) 'journeyDetailRef': journeyDetailRef,
    if (stops != null) 'stops': stops!.map((s) => s.toJson()).toList(),
    if (cancelled) 'cancelled': true,
  };

  static const Set<String> walkTypes = {'WALK', 'TRSF'};

  bool get isWalk => walkTypes.contains(type.toUpperCase());
}

class TripProposal {
  final String idx;
  final int durationMin;
  final String depTime;
  final String arrTime;
  final int changes;
  final List<TripLeg> legs;

  TripProposal({
    required this.idx,
    required this.durationMin,
    required this.depTime,
    required this.arrTime,
    required this.changes,
    required this.legs,
  });

  factory TripProposal.fromJson(Map<String, dynamic> json) {
    List<TripLeg> parsedLegs = [];
    if (json['legs'] is List) {
      parsedLegs = (json['legs'] as List)
          .whereType<Map<dynamic, dynamic>>()
          .map((item) => TripLeg.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    }
    return TripProposal(
      idx: json['idx']?.toString() ?? '1',
      durationMin: (json['duration_min'] is num) ? (json['duration_min'] as num).toInt() : 0,
      depTime: json['dep_time']?.toString() ?? '',
      arrTime: json['arr_time']?.toString() ?? '',
      changes: (json['changes'] is num) ? (json['changes'] as num).toInt() : 0,
      legs: parsedLegs,
    );
  }

  Map<String, dynamic> toJson() => {
    'idx': idx,
    'duration_min': durationMin,
    'dep_time': depTime,
    'arr_time': arrTime,
    'changes': changes,
    'legs': legs.map((l) => l.toJson()).toList(),
  };

  bool get hasCancelledLeg => legs.any((l) => l.cancelled);
}
