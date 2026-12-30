import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../i18n/translations.dart';
import 'ios.dart';
import 'route_title.dart';
import '../models/station.dart';
import '../state/favorites_store.dart';
import '../state/habits_store.dart';

/// Routes offered before the first search: saved routes first, then
/// predictions, and fixed popular routes only when there is no history.
class SuggestedRoutes extends StatelessWidget {
  final double? currentLat;
  final double? currentLon;

  /// Called with the chosen route; [resetTime] asks to search from now.
  final void Function(Station origin, Station destination, bool resetTime) onSelect;

  const SuggestedRoutes({super.key, this.currentLat, this.currentLon, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final favorites = context.watch<FavoritesStore>();
    final habits = context.watch<HabitsStore>();

    final predictedRoutes = habits.smartService.predictRoutes(
      favoriteTrips: favorites.favoriteTrips,
      currentLat: currentLat,
      currentLon: currentLon,
      limit: 3,
    );

    final popularTrips = [
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600858", name: "CPH Lufthavn", lat: 55.6294, lon: 12.6492),
        "title": "København H → CPH Lufthavn",
        "desc": "Metro M2 / Øresundstog",
      },
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600646", name: "Nørreport St.", lat: 55.6831, lon: 12.5714),
        "title": "København H → Nørreport St.",
        "desc": "S-tog (A/B/C/E/H) / Metro M3",
      },
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600053", name: "Aarhus H", lat: 56.1504, lon: 10.2047),
        "title": "København H → Aarhus H",
        "desc": "DSB InterCityLyn / IC",
      },
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600100", name: "Odense St.", lat: 55.4017, lon: 10.3892),
        "title": "København H → Odense St.",
        "desc": "DSB InterCity / Regionaltog",
      },
    ];

    // SmartHomeSection already shows this one with its departures.
    final usual = habits.smartService.usualRoute(
      favoriteTrips: favorites.favoriteTrips,
      currentLat: currentLat,
      currentLon: currentLon,
    );

    // Saved routes come first; predictions skip routes already listed there.
    String key(Station o, Station d) => "${o.id}>${d.id}";
    final savedRoutes = favorites.favoriteTrips.take(4).toList();
    final savedKeys = {for (final t in savedRoutes) key(t['origin']!, t['dest']!)};
    if (usual != null) savedKeys.add(key(usual.origin, usual.dest));
    final predicted = predictedRoutes.where((p) => !savedKeys.contains(key(p.origin, p.dest))).toList();
    // Fixed Copenhagen examples only help a brand-new user with no history.
    final showPopular = savedRoutes.isEmpty && predicted.isEmpty && usual == null;

    Widget routeRow({required Widget title, String? subtitle, required VoidCallback onTap}) =>
        GroupedRow(title: title, subtitle: subtitle == null ? null : Text(subtitle), onTap: onTap);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. The user's saved routes, one tap to search from now.
        if (savedRoutes.isNotEmpty) ...[
          SectionTitle(I18n.t(context, "home_saved_routes")),
          GroupedSection(
            children: [
              for (final t in savedRoutes)
                routeRow(
                  title: RouteTitle(t['origin']!.name, t['dest']!.name),
                  onTap: () => onSelect(t['origin']!, t['dest']!, true),
                ),
            ],
          ),
        ],

        // 2. Predicted / frequent commute routes.
        if (predicted.isNotEmpty) ...[
          SectionTitle(I18n.t(context, "smart_commute_title")),
          GroupedSection(
            children: [
              for (final pred in predicted)
                routeRow(
                  title: RouteTitle(pred.origin.name, pred.dest.name),
                  subtitle: I18n.t(context, pred.reasonKey, pred.reasonParams),
                  onTap: () => onSelect(pred.origin, pred.dest, true),
                ),
            ],
          ),
        ],

        // 3. Popular routes, only as a fallback for a new user.
        if (showPopular) ...[
          SectionTitle(I18n.t(context, "station_suggested")),
          GroupedSection(
            children: [
              for (final item in popularTrips)
                routeRow(
                  title: Text(item["title"] as String),
                  subtitle: item["desc"] as String,
                  onTap: () => onSelect(item["orig"] as Station, item["dest"] as Station, false),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
