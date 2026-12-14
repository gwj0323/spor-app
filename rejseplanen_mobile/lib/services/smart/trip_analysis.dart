import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../i18n/translations.dart';
import '../../models/station.dart';
import '../../models/trip.dart';
import '../../widgets/transit_badge.dart';
import 'smart_models.dart';

/// Pure, stateless analysis of a single trip: transfer risk, how the time
/// is split between legs, and the share text.
class TripAnalysis {
  TripAnalysis._();

  /// Analyze transfer buffers, delays, and platform changes across all legs of a trip
  static TransferRiskSummary analyzeTransferRisk(TripProposal trip) {
    final transitIndices = <int>[];
    for (int i = 0; i < trip.legs.length; i++) {
      if (!trip.legs[i].isWalk) {
        transitIndices.add(i);
      }
    }

    if (transitIndices.length <= 1) {
      return TransferRiskSummary(
        overallLevel: TransferRiskLevel.none,
        minEffectiveBufferMin: 99,
        maxIncomingDelayMin: 0,
        transfers: const [],
      );
    }

    final List<LegTransferRisk> transfers = [];
    int minBuffer = 999;
    int maxDelay = 0;
    TransferRiskLevel worstLevel = TransferRiskLevel.low;

    for (int k = 0; k < transitIndices.length - 1; k++) {
      final fromIdx = transitIndices[k];
      final toIdx = transitIndices[k + 1];
      final fromLeg = trip.legs[fromIdx];
      final toLeg = trip.legs[toIdx];

      int walkMin = 0;
      for (int w = fromIdx + 1; w < toIdx; w++) {
        walkMin += estimateLegDurationMin(trip.legs[w]);
      }

      final schedArr = parseMinutesOfDay(fromLeg.destination.time);
      final rtArr = parseMinutesOfDay(
        fromLeg.destination.rtTime.isNotEmpty ? fromLeg.destination.rtTime : fromLeg.destination.time,
      );
      final schedDep = parseMinutesOfDay(toLeg.origin.time);
      final rtDep = parseMinutesOfDay(toLeg.origin.rtTime.isNotEmpty ? toLeg.origin.rtTime : toLeg.origin.time);

      int incomingDelay = 0;
      if (schedArr != null && rtArr != null) {
        incomingDelay = diffMinutes(schedArr, rtArr);
        if (incomingDelay < 0) incomingDelay = 0;
      }

      int schedBuffer = 5;
      if (schedArr != null && schedDep != null) {
        schedBuffer = math.max(0, diffMinutes(schedArr, schedDep));
      }

      int effectiveBuffer = schedBuffer;
      if (rtArr != null && rtDep != null) {
        effectiveBuffer = math.max(0, diffMinutes(rtArr, rtDep) - walkMin);
      } else {
        effectiveBuffer = math.max(0, schedBuffer - incomingDelay - walkMin);
      }

      final samePlatform =
          fromLeg.destination.track.isNotEmpty &&
          fromLeg.destination.track != '-' &&
          fromLeg.destination.track == toLeg.origin.track;

      TransferRiskLevel level = TransferRiskLevel.low;
      if (effectiveBuffer < 2 || (incomingDelay >= 2 && effectiveBuffer <= 3 && !samePlatform)) {
        level = TransferRiskLevel.high;
      } else if (effectiveBuffer <= 4 || (walkMin > 0 && effectiveBuffer <= 5)) {
        level = TransferRiskLevel.medium;
      }

      if (effectiveBuffer < minBuffer) minBuffer = effectiveBuffer;
      if (incomingDelay > maxDelay) maxDelay = incomingDelay;
      if (level.index > worstLevel.index) worstLevel = level;

      transfers.add(
        LegTransferRisk(
          fromLegIndex: fromIdx,
          toLegIndex: toIdx,
          stationName: fromLeg.destination.name,
          scheduledBufferMin: schedBuffer,
          effectiveBufferMin: effectiveBuffer,
          incomingDelayMin: incomingDelay,
          walkMin: walkMin,
          samePlatform: samePlatform,
          level: level,
        ),
      );
    }

    return TransferRiskSummary(
      overallLevel: worstLevel,
      minEffectiveBufferMin: minBuffer == 999 ? 0 : minBuffer,
      maxIncomingDelayMin: maxDelay,
      transfers: transfers,
    );
  }

  /// Compute visual leg proportion segments for TripCard's proportion bar
  static List<LegSegmentShare> computeLegSegments(TripProposal trip) {
    if (trip.legs.isEmpty) return [];

    final List<int> durations = [];
    int sumDurations = 0;
    for (final leg in trip.legs) {
      final d = math.max(2, estimateLegDurationMin(leg));
      durations.add(d);
      sumDurations += d;
    }
    if (sumDurations <= 0) sumDurations = 1;

    final List<LegSegmentShare> segments = [];
    for (int i = 0; i < trip.legs.length; i++) {
      final leg = trip.legs[i];
      final d = durations[i];
      final ratio = d / sumDurations;

      if (leg.isWalk) {
        segments.add(
          LegSegmentShare(
            leg: leg,
            durationMin: d,
            ratio: ratio,
            color: const Color(0xFF94A3B8),
            textColor: Colors.white,
            label: '${d}m',
            isWalk: true,
          ),
        );
      } else {
        final info = TransitBadgeHelper.parse(leg.name, leg.type);
        segments.add(
          LegSegmentShare(
            leg: leg,
            durationMin: d,
            ratio: ratio,
            color: info.bg,
            textColor: info.fg,
            label: '${info.display} (${d}m)',
            isWalk: false,
          ),
        );
      }
    }
    return segments;
  }

  /// Format a trip proposal into a clean shareable text summary
  static String formatTripShareText({
    required BuildContext context,
    required TripProposal trip,
    required Station origin,
    required Station destination,
  }) {
    final sb = StringBuffer();
    sb.writeln('🚆 ${origin.name} ➔ ${destination.name} (${trip.depTime} - ${trip.arrTime}, ${trip.durationMin} min)');
    for (final leg in trip.legs) {
      if (leg.isWalk) {
        final dur = estimateLegDurationMin(leg);
        sb.writeln('  🚶 ${I18n.t(context, "trip_walk")}: ${leg.origin.name} ➔ ${leg.destination.name} (~${dur}m)');
      } else {
        final origTrack = (leg.origin.track.isNotEmpty && leg.origin.track != '-')
            ? ' (${I18n.t(context, "board_col_track")} ${leg.origin.track})'
            : '';
        final destTrack = (leg.destination.track.isNotEmpty && leg.destination.track != '-')
            ? ' (${I18n.t(context, "board_col_track")} ${leg.destination.track})'
            : '';
        sb.writeln(
          '  • ${leg.origin.time} ${leg.origin.name}$origTrack ➔ [${leg.name}] ➔ ${leg.destination.time} ${leg.destination.name}$destTrack',
        );
      }
    }
    return sb.toString().trimRight();
  }

  static int estimateLegDurationMin(TripLeg leg) {
    final start = parseMinutesOfDay(leg.origin.rtTime.isNotEmpty ? leg.origin.rtTime : leg.origin.time);
    final end = parseMinutesOfDay(leg.destination.rtTime.isNotEmpty ? leg.destination.rtTime : leg.destination.time);
    if (start != null && end != null) {
      final diff = diffMinutes(start, end);
      if (diff > 0 && diff < 720) return diff;
    }
    return leg.isWalk ? 4 : 10;
  }

  static int? parseMinutesOfDay(String timeStr) {
    final s = timeStr.trim();
    if (s.isEmpty) return null;
    final parts = s.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return h * 60 + m;
  }

  static int diffMinutes(int startMin, int endMin) {
    int diff = endMin - startMin;
    if (diff < -180) {
      // Crossed midnight
      diff += 1440;
    }
    return diff;
  }
}
