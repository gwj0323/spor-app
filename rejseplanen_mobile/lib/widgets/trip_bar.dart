import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../i18n/translations.dart';
import '../models/trip.dart';
import '../services/smart/trip_analysis.dart';
import 'transit_badge.dart';

/// One part of a trip's bar: a ride, or the time between two rides (walking
/// and waiting together).
class TripPart {
  final TripLeg? ride;
  final int minutes;

  /// Walking at the start or end of the trip, rather than a change.
  final bool walk;

  const TripPart({this.ride, required this.minutes, this.walk = false});

  static List<TripPart> of(TripProposal trip) {
    final rides = [
      for (var i = 0; i < trip.legs.length; i++)
        if (!trip.legs[i].isWalk) i,
    ];
    int walkBetween(int from, int to) =>
        trip.legs.sublist(from, to).fold(0, (sum, l) => sum + TripAnalysis.estimateLegDurationMin(l));
    if (rides.isEmpty) return [TripPart(minutes: math.max(1, walkBetween(0, trip.legs.length)), walk: true)];

    String time(TripStop s) => s.rtTime.isNotEmpty ? s.rtTime : s.time;
    final out = <TripPart>[];
    if (rides.first > 0) out.add(TripPart(minutes: walkBetween(0, rides.first), walk: true));
    for (var k = 0; k < rides.length; k++) {
      final leg = trip.legs[rides[k]];
      out.add(TripPart(ride: leg, minutes: TripAnalysis.estimateLegDurationMin(leg)));
      if (k == rides.length - 1) break;
      final arr = TripAnalysis.parseMinutesOfDay(time(leg.destination));
      final dep = TripAnalysis.parseMinutesOfDay(time(trip.legs[rides[k + 1]].origin));
      final gap = arr == null || dep == null ? 0 : math.max(0, TripAnalysis.diffMinutes(arr, dep));
      out.add(TripPart(minutes: gap));
    }
    if (rides.last < trip.legs.length - 1) {
      out.add(TripPart(minutes: walkBetween(rides.last + 1, trip.legs.length), walk: true));
    }
    return out;
  }
}

/// The trip as one bar, split by time: each ride in its line colour with the
/// line name and minutes, and the changes between them.
class TripBar extends StatelessWidget {
  final TripProposal trip;

  const TripBar({super.key, required this.trip});

  static const double _height = 26;

  @override
  Widget build(BuildContext context) {
    final parts = TripPart.of(trip);
    final cs = Theme.of(context).colorScheme;
    final quiet = Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);

    return LayoutBuilder(
      builder: (context, box) {
        const gap = 2.0;
        final width = box.maxWidth - gap * (parts.length - 1);
        double base(TripPart p) {
          if (p.ride == null) return p.walk ? 34 : 20;
          return 20 + 8.5 * TransitBadgeHelper.parse(p.ride!.name, p.ride!.type).display.length;
        }

        // Every part keeps room for its label; the rest is shared by time.
        final fixed = parts.fold(0.0, (s, p) => s + base(p));
        final spare = math.max(0.0, width - fixed);
        final total = math.max(1, parts.fold(0, (s, p) => s + p.minutes));
        final squeeze = fixed > width ? width / fixed : 1.0;

        Widget part(TripPart p) {
          final w = base(p) * squeeze + spare * p.minutes / total;
          final ride = p.ride;
          if (ride == null) {
            final Widget label;
            if (p.walk) {
              label = Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.directions_walk_rounded, size: 16, color: cs.onSurfaceVariant),
                  Text("${p.minutes}", style: quiet),
                ],
              );
            } else {
              final text = w >= 64 ? I18n.t(context, "trip_change_min", {"min": "${p.minutes}"}) : "${p.minutes}";
              label = Center(
                child: Text(text, style: quiet, maxLines: 1, softWrap: false, overflow: TextOverflow.clip),
              );
            }
            return SizedBox(width: w, height: _height, child: label);
          }
          final info = TransitBadgeHelper.parse(ride.name, ride.type);
          return Container(
            width: w,
            height: _height,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(color: info.bg, borderRadius: BorderRadius.circular(_height / 2)),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    info.display,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: TextStyle(color: info.fg, fontSize: 13, fontWeight: FontWeight.w700, height: 1),
                  ),
                ),
                if (w >= base(p) + 22) Text("${p.minutes}", style: TextStyle(color: info.fg, fontSize: 12, height: 1)),
              ],
            ),
          );
        }

        return Semantics(
          label: [
            for (final p in parts)
              if (p.ride != null) TransitBadgeHelper.parse(p.ride!.name, p.ride!.type).fullName,
          ].join(", "),
          excludeSemantics: true,
          child: Row(
            children: [
              for (final (i, p) in parts.indexed) ...[if (i > 0) const SizedBox(width: gap), part(p)],
            ],
          ),
        );
      },
    );
  }
}

/// A translated text such as "in {min} min" with the number set large.
class BigMinutes extends StatelessWidget {
  final String textKey;
  final int minutes;

  /// Added after the text, in the small size.
  final String? more;
  final double size;
  final Color? color;

  const BigMinutes(this.textKey, this.minutes, {super.key, this.more, this.size = 26, this.color});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final parts = I18n.t(context, textKey, {"min": "\u0000"}).split("\u0000");
    final small = TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: color ?? cs.onSurfaceVariant);
    return Text.rich(
      TextSpan(
        style: small,
        children: [
          TextSpan(text: parts.first),
          TextSpan(
            text: "$minutes",
            style: TextStyle(
              fontSize: size,
              height: 1.15,
              fontWeight: FontWeight.w700,
              color: color ?? cs.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          TextSpan(text: more == null ? parts.last : " $more"),
        ],
      ),
      maxLines: 1,
    );
  }
}
