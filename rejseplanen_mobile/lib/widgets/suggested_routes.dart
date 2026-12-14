import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../i18n/translations.dart';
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
        "title": "København H → CPH Lufthavn",
        "desc": "Metro M2 / Øresundstog",
        "icon": Icons.flight_takeoff,
      },
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600646", name: "Nørreport St.", lat: 55.6831, lon: 12.5714),
        "title": "København H → Nørreport St.",
        "desc": "S-tog (A/B/C/E/H) / Metro M3",
        "icon": Icons.train,
      },
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600053", name: "Aarhus H", lat: 56.1504, lon: 10.2047),
        "title": "København H → Aarhus H",
        "desc": "DSB InterCityLyn / IC",
        "icon": Icons.directions_railway,
      },
      {
        "orig": Station(id: "8600626", name: "København H", lat: 55.673063, lon: 12.565562),
        "dest": Station(id: "8600100", name: "Odense St.", lat: 55.4017, lon: 10.3892),
        "title": "København H → Odense St.",
        "desc": "DSB InterCity / Regionaltog",
        "icon": Icons.speed,
      },
    ];

    // Saved routes come first; predictions skip routes already listed there.
    String key(Station o, Station d) => "${o.id}>${d.id}";
    final savedRoutes = favorites.favoriteTrips.take(4).toList();
    final savedKeys = {for (final t in savedRoutes) key(t['origin']!, t['dest']!)};
    final predicted = predictedRoutes.where((p) => !savedKeys.contains(key(p.origin, p.dest))).toList();
    // Fixed Copenhagen examples only help a brand-new user with no history.
    final showPopular = savedRoutes.isEmpty && predicted.isEmpty;

    Widget header(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            text,
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
          ),
        ],
      ),
    );

    Widget routeTile({
      required IconData icon,
      required String title,
      String? subtitle,
      required VoidCallback onTap,
      bool highlighted = false,
    }) {
      return Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: highlighted
                ? theme.colorScheme.primary.withValues(alpha: isDark ? 0.30 : 0.22)
                : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.2),
          ),
        ),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: CircleAvatar(
            backgroundColor: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
            child: Icon(icon, color: theme.colorScheme.primary, size: 20),
          ),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: subtitle == null
              ? null
              : Text(subtitle, style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
          trailing: Icon(Icons.arrow_forward_ios, size: 14, color: theme.colorScheme.onSurfaceVariant),
          onTap: onTap,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. The user's saved routes, one tap to search from now.
          if (savedRoutes.isNotEmpty) ...[
            header(Icons.star, I18n.t(context, "fav_trips_title")),
            for (final t in savedRoutes)
              routeTile(
                icon: Icons.route,
                title: "${t['origin']!.name} → ${t['dest']!.name}",
                highlighted: true,
                onTap: () => onSelect(t['origin']!, t['dest']!, true),
              ),
            const SizedBox(height: 8),
          ],

          // 2. Predicted / frequent commute routes.
          if (predicted.isNotEmpty) ...[
            header(Icons.history_toggle_off, I18n.t(context, "smart_commute_title")),
            for (final pred in predicted)
              routeTile(
                icon: Icons.directions_transit,
                title: "${pred.origin.name} → ${pred.dest.name}",
                subtitle: I18n.t(context, pred.reasonKey, pred.reasonParams),
                highlighted: true,
                onTap: () => onSelect(pred.origin, pred.dest, true),
              ),
            const SizedBox(height: 8),
          ],

          // 3. Popular routes, only as a fallback for a new user.
          if (showPopular) ...[
            header(Icons.explore_outlined, I18n.t(context, "station_suggested")),
            for (final item in popularTrips)
              routeTile(
                icon: item["icon"] as IconData,
                title: item["title"] as String,
                subtitle: item["desc"] as String,
                onTap: () => onSelect(item["orig"] as Station, item["dest"] as Station, false),
              ),
          ],
        ],
      ),
    );
  }
}
