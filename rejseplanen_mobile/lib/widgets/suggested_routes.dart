import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../i18n/translations.dart';
import '../models/station.dart';
import '../state/favorites_store.dart';
import '../state/habits_store.dart';

/// Predicted and popular routes shown before the first search.
class SuggestedRoutes extends StatelessWidget {
  final double? currentLat;
  final double? currentLon;

  /// Called with the chosen route; [resetTime] asks to search from now.
  final void Function(Station origin, Station destination, bool resetTime) onSelect;

  const SuggestedRoutes({super.key, this.currentLat, this.currentLon, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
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
        "title": "København H ➔ CPH Lufthavn",
        "desc": "Metro M2 / Øresundstog",
        "icon": Icons.flight_takeoff,
      },
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600646", name: "Nørreport St.", lat: 55.6831, lon: 12.5714),
        "title": "København H ➔ Nørreport St.",
        "desc": "S-tog (A/B/C/E/H) / Metro M3",
        "icon": Icons.train,
      },
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600053", name: "Aarhus H", lat: 56.1504, lon: 10.2047),
        "title": "København H ➔ Aarhus H",
        "desc": "DSB InterCityLyn / IC",
        "icon": Icons.directions_railway,
      },
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600100", name: "Odense St.", lat: 55.4017, lon: 10.3892),
        "title": "København H ➔ Odense St.",
        "desc": "DSB InterCity / Regionaltog",
        "icon": Icons.speed,
      },
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Predicted / Frequent Commute Routes
          if (predictedRoutes.isNotEmpty) ...[
            Row(
              children: [
                Icon(Icons.history_toggle_off, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text(
                  I18n.t(context, "smart_commute_title"),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final pred in predictedRoutes)
              Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: theme.colorScheme.primary.withValues(alpha: isDark ? 0.30 : 0.22)),
                ),
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  leading: CircleAvatar(
                    backgroundColor: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                    child: Icon(Icons.directions_transit, color: theme.colorScheme.primary, size: 20),
                  ),
                  title: Text(
                    "${pred.origin.name} ➔ ${pred.dest.name}",
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    I18n.t(context, pred.reasonKey, pred.reasonParams),
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  trailing: Icon(
                    Icons.arrow_forward_ios,
                    size: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  onTap: () {
                    onSelect(pred.origin, pred.dest, true);
                  },
                ),
              ),
            const SizedBox(height: 12),
          ],

          // 2. Popular Routes Section
          Row(
            children: [
              Icon(Icons.explore_outlined, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Text(
                I18n.t(context, "station_suggested"),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final item in popularTrips)
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.2)),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                  child: Icon(item["icon"] as IconData, color: theme.colorScheme.primary, size: 20),
                ),
                title: Text(item["title"] as String, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: Text(
                  item["desc"] as String,
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                trailing: Icon(
                  Icons.arrow_forward_ios,
                  size: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                onTap: () {
                  onSelect(item["orig"] as Station, item["dest"] as Station, false);
                },
              ),
            ),
        ],
      ),
    );
  }
}
