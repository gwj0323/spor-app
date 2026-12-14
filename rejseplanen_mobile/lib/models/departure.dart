/// One row of a departure or arrival board.
class Departure {
  final String name;
  final String type;
  final String stop;

  /// Direction for departures, origin for arrivals.
  final String direction;
  final String time;
  final String date;
  final String rtTime;
  final String rtDate;
  final String track;

  /// Minutes late. Only meaningful when [hasRealtime] is true.
  final int delay;

  /// 'normal', 'delayed', 'minor_delay', 'cancelled' or 'part_cancelled'.
  final String status;

  /// User-facing service messages and notes, joined into one line.
  final String messages;
  final String? journeyDetailRef;

  /// False when the API sent no real-time prognosis for this service, in
  /// which case [delay] is 0 because nothing is known, not because it is on time.
  final bool hasRealtime;

  Departure({
    required this.name,
    required this.type,
    required this.stop,
    required this.direction,
    required this.time,
    required this.date,
    required this.rtTime,
    required this.rtDate,
    required this.track,
    required this.delay,
    required this.status,
    required this.messages,
    this.journeyDetailRef,
    this.hasRealtime = true,
  });

  factory Departure.fromJson(Map<String, dynamic> json) {
    return Departure(
      name: json['name']?.toString() ?? 'Transit',
      type: json['type']?.toString() ?? 'TOG',
      stop: json['stop']?.toString() ?? '',
      direction: json['direction']?.toString() ?? json['stop']?.toString() ?? '',
      time: json['time']?.toString() ?? '',
      date: json['date']?.toString() ?? '',
      rtTime: json['rtTime']?.toString() ?? json['time']?.toString() ?? '',
      rtDate: json['rtDate']?.toString() ?? json['date']?.toString() ?? '',
      track: json['track']?.toString() ?? '-',
      delay: (json['delay'] is num) ? (json['delay'] as num).toInt() : 0,
      status: json['status']?.toString() ?? 'normal',
      messages: json['messages']?.toString() ?? '',
      journeyDetailRef: json['journeyDetailRef']?.toString(),
      hasRealtime: json['hasRealtime'] != false,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'type': type,
        'stop': stop,
        'direction': direction,
        'time': time,
        'date': date,
        'rtTime': rtTime,
        'rtDate': rtDate,
        'track': track,
        'delay': delay,
        'status': status,
        'messages': messages,
        if (journeyDetailRef != null) 'journeyDetailRef': journeyDetailRef,
        'hasRealtime': hasRealtime,
      };

  bool get isDelayed => delay >= 5;
  bool get isCancelled => status == 'cancelled';
  bool get isPartCancelled => status == 'part_cancelled';
  bool get isOnTime => hasRealtime && delay <= 0 && !isCancelled;
}
