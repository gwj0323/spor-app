import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons, CupertinoSlidingSegmentedControl;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/station.dart';
import '../state/favorites_store.dart';
import '../services/location_service.dart';
import '../i18n/translations.dart';
import '../state/navigation_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ios.dart';
import '../widgets/settings_action.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  int _segment = 0;
  int _direction = 1;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FavoritesStore>();

    final body = switch (_segment) {
      0 => _buildStationsList(context, store),
      1 => _buildTripsList(context, store),
      _ => _buildHistoryList(context, store),
    };

    return Scaffold(
      appBar: LargeTitleAppBar(
        title: Text(I18n.t(context, "fav_title")),
        actions: const [SettingsAction()],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: _segment,
                children: {
                  0: Text(I18n.t(context, "fav_stations_title")),
                  1: Text(I18n.t(context, "fav_trips_title")),
                  2: Text(I18n.t(context, "fav_history_title")),
                },
                onValueChanged: (v) => setState(() {
                  final next = v ?? 0;
                  _direction = next >= _segment ? 1 : -1;
                  _segment = next;
                }),
              ),
            ),
          ),
        ),
      ),
      body: SwitchTransition(valueKey: _segment, direction: _direction, child: body),
    );
  }

  Widget _empty(BuildContext context, IconData icon, String text) {
    final ios = IosColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 80),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: ios.tertiaryLabel),
            const SizedBox(height: 10),
            Text(text, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: ios.secondaryLabel)),
          ],
        ),
      ),
    );
  }

  /// Wraps a row so it can be swiped away, as in iOS lists.
  Widget _removable(BuildContext context, {required Key key, required VoidCallback onRemove, required Widget child}) {
    return Dismissible(
      key: key,
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: Container(
        color: Theme.of(context).colorScheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(CupertinoIcons.trash_fill, color: Colors.white, size: 20),
      ),
      child: child,
    );
  }

  Widget _stationMenu(
    BuildContext context,
    Station station, {
    required String removeLabel,
    required VoidCallback onRemove,
  }) {
    final ios = IosColors.of(context);
    return PopupMenuButton<String>(
      tooltip: I18n.t(context, "a11y_more"),
      icon: Icon(CupertinoIcons.ellipsis, size: 20, color: ios.secondaryLabel),
      onSelected: (v) {
        if (v == "map") LocationService.openInMaps(station.lat, station.lon, name: station.name);
        if (v == "remove") onRemove();
      },
      itemBuilder: (ctx) => [
        PopupMenuItem(
          value: "map",
          child: ListTile(
            leading: const Icon(CupertinoIcons.map),
            title: Text(I18n.t(context, "station_open_in_maps")),
          ),
        ),
        PopupMenuItem(
          value: "remove",
          child: ListTile(
            leading: Icon(CupertinoIcons.trash, color: Theme.of(context).colorScheme.error),
            title: Text(removeLabel, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        ),
      ],
    );
  }

  Widget _buildStationsList(BuildContext context, FavoritesStore store) {
    if (store.favoriteStations.isEmpty) {
      return _empty(context, CupertinoIcons.star, I18n.t(context, "fav_empty"));
    }
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 110),
      children: [
        GroupedSection(
          separatorIndent: 60,
          children: [
            for (final station in store.favoriteStations)
              _removable(
                context,
                key: ValueKey("fav_${station.id}"),
                onRemove: () => store.removeFavoriteStation(station.id),
                child: GroupedRow(
                  leading: const RowIcon(CupertinoIcons.tram_fill),
                  title: Text(station.name),
                  trailing: _stationMenu(
                    context,
                    station,
                    removeLabel: I18n.t(context, "a11y_remove_favorite"),
                    onRemove: () => store.removeFavoriteStation(station.id),
                  ),
                  onTap: () => context.read<NavigationController>().openBoard(station),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildTripsList(BuildContext context, FavoritesStore store) {
    if (store.favoriteTrips.isEmpty) {
      return _empty(context, CupertinoIcons.star, I18n.t(context, "fav_empty"));
    }
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 110),
      children: [
        GroupedSection(
          separatorIndent: 60,
          children: [
            for (var i = 0; i < store.favoriteTrips.length; i++)
              _removable(
                context,
                key: ValueKey("trip_${store.favoriteTrips[i]['origin']!.id}_${store.favoriteTrips[i]['dest']!.id}"),
                onRemove: () => store.removeFavoriteTrip(i),
                child: GroupedRow(
                  leading: const RowIcon(CupertinoIcons.arrow_turn_up_right),
                  title: Text("${store.favoriteTrips[i]['origin']!.name} → ${store.favoriteTrips[i]['dest']!.name}"),
                  chevron: true,
                  onTap: () => context.read<NavigationController>().openTrip(
                    store.favoriteTrips[i]['origin']!,
                    store.favoriteTrips[i]['dest']!,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildHistoryList(BuildContext context, FavoritesStore store) {
    if (store.recentStations.isEmpty) {
      return _empty(context, CupertinoIcons.clock, I18n.t(context, "fav_history_empty"));
    }
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 110),
      children: [
        SectionTitle(
          I18n.t(context, "station_recent_searches"),
          trailing: TextButton(onPressed: store.clearRecentStations, child: Text(I18n.t(context, "fav_clear_history"))),
        ),
        GroupedSection(
          separatorIndent: 60,
          children: [
            for (final station in store.recentStations)
              _removable(
                context,
                key: ValueKey("recent_${station.id}"),
                onRemove: () => store.removeRecentStation(station.id),
                child: GroupedRow(
                  leading: const RowIcon(CupertinoIcons.clock),
                  title: Text(station.name),
                  subtitle: station.desc != null || station.distance != null
                      ? Text(station.desc ?? station.distance!)
                      : null,
                  trailing: _stationMenu(
                    context,
                    station,
                    removeLabel: I18n.t(context, "a11y_remove_recent"),
                    onRemove: () => store.removeRecentStation(station.id),
                  ),
                  onTap: () => context.read<NavigationController>().openBoard(station),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
