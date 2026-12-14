import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n/translations.dart';
import '../theme/app_theme.dart';
import '../widgets/ios.dart';
import '../models/station.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../state/favorites_store.dart';
import '../state/navigation_controller.dart';

/// Map of the stops around a point (the user, or a station). Tap a stop to
/// open its board or get walking directions.
class StationMapScreen extends StatefulWidget {
  /// Where to start. Null centres on the user's location.
  final Station? center;

  const StationMapScreen({super.key, this.center});

  static Future<void> show(BuildContext context, {Station? center}) {
    return Navigator.of(context).push(MaterialPageRoute(builder: (_) => StationMapScreen(center: center)));
  }

  @override
  State<StationMapScreen> createState() => _StationMapScreenState();
}

class _StationMapScreenState extends State<StationMapScreen> {
  static const _copenhagen = LatLng(55.673063, 12.565562);

  final MapController _map = MapController();
  List<Station> _stops = [];
  LatLng? _user;
  bool _loading = false;

  /// True after the user pans away from the area the stops were loaded for.
  bool _moved = false;
  LatLng? _loadedFor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final c = widget.center;
    if (c != null && c.lat != 0) {
      await _loadAround(LatLng(c.lat, c.lon));
      return;
    }
    await _locate();
  }

  Future<void> _locate() async {
    setState(() => _loading = true);
    final loc = await LocationService.getCurrentPosition();
    if (!mounted) return;
    if (loc.isSuccess && loc.lat != null && loc.lon != null) {
      final here = LatLng(loc.lat!, loc.lon!);
      setState(() => _user = here);
      _map.move(here, 15.5);
      await _loadAround(here);
    } else {
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(I18n.t(context, loc.errorKey ?? "location_error"))));
      await _loadAround(_map.camera.center);
    }
  }

  Future<void> _loadAround(LatLng p) async {
    setState(() => _loading = true);
    final client = context.read<RejseplanenApiClient>();
    final res = await client.nearbyStops(p.latitude, p.longitude, maxNo: 30, radiusMeters: 1500);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _moved = false;
      _loadedFor = p;
      if (res.data.isNotEmpty || !res.hasFailure) _stops = res.data.where((s) => s.lat != 0).toList();
    });
    if (res.hasFailure && res.data.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(I18n.t(context, res.failure!.messageKey))));
    }
  }

  void _onMoved(MapCamera camera, bool hasGesture) {
    if (!hasGesture || _loadedFor == null) return;
    final metres = const Distance().as(LengthUnit.Meter, _loadedFor!, camera.center);
    final moved = metres > 600;
    if (moved != _moved) setState(() => _moved = moved);
  }

  void _openStop(Station s) {
    final favorites = context.read<FavoritesStore>();
    showModalBottomSheet<void>(
      sheetAnimationStyle: AppTheme.sheetAnimation,
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              if (s.distance != null) Text(s.distance!, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: Text(I18n.t(context, "map_show_board")),
                onPressed: () {
                  Navigator.of(sheet).pop();
                  context.read<NavigationController>().openBoard(s);
                  Navigator.of(context).popUntil((r) => r.isFirst);
                },
              ),
              const SizedBox(height: 12),
              SettingsGroup(
                children: [
                  GroupedRow(
                    leading: const RowIcon(CupertinoIcons.map),
                    title: Text(I18n.t(context, "station_open_in_maps")),
                    chevron: true,
                    onTap: () => LocationService.openInMaps(s.lat, s.lon, name: s.name),
                  ),
                  GroupedRow(
                    leading: RowIcon(
                      favorites.isFavoriteStation(s.id) ? CupertinoIcons.star_fill : CupertinoIcons.star,
                    ),
                    title: Text(I18n.t(context, favorites.isFavoriteStation(s.id) ? "saved_to_fav" : "board_add_fav")),
                    onTap: favorites.isFavoriteStation(s.id)
                        ? null
                        : () {
                            favorites.addFavoriteStation(s);
                            Navigator.of(sheet).pop();
                          },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.center;
    final start = (c != null && c.lat != 0) ? LatLng(c.lat, c.lon) : _copenhagen;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(I18n.t(context, "map_title")),
        bottom: _loading
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: start,
              initialZoom: 15.5,
              minZoom: 6,
              maxZoom: 18.5,
              onPositionChanged: _onMoved,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.spor.mobile',
              ),
              MarkerLayer(
                markers: [
                  for (final s in _stops)
                    Marker(
                      point: LatLng(s.lat, s.lon),
                      width: 44,
                      height: 44,
                      child: Semantics(
                        button: true,
                        label: s.name,
                        child: GestureDetector(
                          onTap: () => _openStop(s),
                          child: _StopPin(highlighted: c != null && s.id == c.id),
                        ),
                      ),
                    ),
                  if (_user != null)
                    Marker(
                      point: _user!,
                      width: 22,
                      height: 22,
                      child: Container(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
                        ),
                      ),
                    ),
                ],
              ),
              SimpleAttributionLayer.singleLink(
                text: '© OpenStreetMap contributors',
                alignment: Alignment.bottomLeft,
                onTap: () => launchUrl(Uri.parse('https://openstreetmap.org/copyright')),
              ),
            ],
          ),
          // Reload the stops after panning to a new area.
          if (_moved && !_loading)
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: Material(
                  color: IosColors.of(context).secondaryGroupedBackground,
                  elevation: 3,
                  shadowColor: Colors.black26,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => _loadAround(_map.camera.center),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                      child: Text(
                        I18n.t(context, "map_search_here"),
                        style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.small(
        tooltip: I18n.t(context, "station_get_current_location"),
        backgroundColor: IosColors.of(context).secondaryGroupedBackground,
        foregroundColor: theme.colorScheme.primary,
        shape: const CircleBorder(),
        onPressed: _loading ? null : () => unawaited(_locate()),
        child: const Icon(CupertinoIcons.location_fill, size: 20),
      ),
    );
  }
}

class _StopPin extends StatelessWidget {
  final bool highlighted;

  const _StopPin({required this.highlighted});

  @override
  Widget build(BuildContext context) {
    final tint = Theme.of(context).colorScheme.primary;
    // Ordinary stops are quiet white pins; the station you came from is
    // filled with the app tint.
    final bg = highlighted ? tint : Colors.white;
    final fg = highlighted ? Colors.white : const Color(0xFF3C3C43);
    final size = highlighted ? 32.0 : 26.0;
    return Center(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26, offset: Offset(0, 1))],
        ),
        child: Icon(CupertinoIcons.tram_fill, size: size * 0.5, color: fg),
      ),
    );
  }
}
