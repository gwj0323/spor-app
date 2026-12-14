import 'package:material_ui/material_ui.dart';

import '../../models/station.dart';
import '../../models/trip.dart';

/// Represents a recorded route search or trip selection event for on-device ML
class CommuteEvent {
  final Station origin;
  final Station dest;
  final int timestampMs;
  final double hourOfDay; // 0.0 .. 24.0
  final int weekday; // 1 (Mon) .. 7 (Sun)
  final double weight; // 1.0 = search, 2.5 = selected/reminded/tracked

  CommuteEvent({
    required this.origin,
    required this.dest,
    required this.timestampMs,
    required this.hourOfDay,
    required this.weekday,
    this.weight = 1.0,
  });

  Map<String, dynamic> toJson() => {
    'origin': origin.toJson(),
    'dest': dest.toJson(),
    'timestampMs': timestampMs,
    'hourOfDay': hourOfDay,
    'weekday': weekday,
    'weight': weight,
  };

  factory CommuteEvent.fromJson(Map<String, dynamic> json) {
    return CommuteEvent(
      origin: Station.fromJson(Map<String, dynamic>.from(json['origin'] ?? {})),
      dest: Station.fromJson(Map<String, dynamic>.from(json['dest'] ?? {})),
      timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
      hourOfDay: (json['hourOfDay'] as num?)?.toDouble() ?? 8.0,
      weekday: (json['weekday'] as num?)?.toInt() ?? 1,
      weight: (json['weight'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

/// Represents a recorded station board view for Smart Station Board prediction
class BoardViewEvent {
  final Station station;
  final int timestampMs;
  final double hourOfDay;
  final int weekday;

  BoardViewEvent({required this.station, required this.timestampMs, required this.hourOfDay, required this.weekday});

  Map<String, dynamic> toJson() => {
    'station': station.toJson(),
    'timestampMs': timestampMs,
    'hourOfDay': hourOfDay,
    'weekday': weekday,
  };

  factory BoardViewEvent.fromJson(Map<String, dynamic> json) {
    return BoardViewEvent(
      station: Station.fromJson(Map<String, dynamic>.from(json['station'] ?? {})),
      timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
      hourOfDay: (json['hourOfDay'] as num?)?.toDouble() ?? 8.0,
      weekday: (json['weekday'] as num?)?.toInt() ?? 1,
    );
  }
}

/// Predicted route with confidence and contextual explanation key
class RoutePrediction {
  final Station origin;
  final Station dest;
  final double score;
  final double confidence; // 0.0 .. 1.0
  final String reasonKey;
  final Map<String, String> reasonParams;

  RoutePrediction({
    required this.origin,
    required this.dest,
    required this.score,
    required this.confidence,
    required this.reasonKey,
    this.reasonParams = const {},
  });
}

/// Predicted station for Smart Board switching
class StationPrediction {
  final Station station;
  final double confidence;
  final String reasonKey;

  StationPrediction({required this.station, required this.confidence, required this.reasonKey});
}

enum TransferRiskLevel { none, low, medium, high }

class LegTransferRisk {
  final int fromLegIndex;
  final int toLegIndex;
  final String stationName;
  final int scheduledBufferMin;
  final int effectiveBufferMin;
  final int incomingDelayMin;
  final int walkMin;
  final bool samePlatform;
  final TransferRiskLevel level;

  LegTransferRisk({
    required this.fromLegIndex,
    required this.toLegIndex,
    required this.stationName,
    required this.scheduledBufferMin,
    required this.effectiveBufferMin,
    required this.incomingDelayMin,
    required this.walkMin,
    required this.samePlatform,
    required this.level,
  });
}

class TransferRiskSummary {
  final TransferRiskLevel overallLevel;
  final int minEffectiveBufferMin;
  final int maxIncomingDelayMin;
  final List<LegTransferRisk> transfers;

  TransferRiskSummary({
    required this.overallLevel,
    required this.minEffectiveBufferMin,
    required this.maxIncomingDelayMin,
    required this.transfers,
  });
}

class ScoredTripProposal {
  final TripProposal trip;
  final double score;
  final double confidence;
  final bool isSmartPick;
  final String? reasonKey;
  final TransferRiskSummary transferRisk;

  ScoredTripProposal({
    required this.trip,
    required this.score,
    this.confidence = 0.5,
    required this.isSmartPick,
    this.reasonKey,
    required this.transferRisk,
  });
}

class LegSegmentShare {
  final TripLeg leg;
  final int durationMin;
  final double ratio;
  final Color color;
  final Color textColor;
  final String label;
  final bool isWalk;

  LegSegmentShare({
    required this.leg,
    required this.durationMin,
    required this.ratio,
    required this.color,
    required this.textColor,
    required this.label,
    required this.isWalk,
  });
}
