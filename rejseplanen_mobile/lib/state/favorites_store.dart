import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/station.dart';

/// Favorite stations and routes, plus recently used stations.
class FavoritesStore extends ChangeNotifier {
  static const String storageKey = 'spor_favorites_v1';
  static const int maxRecent = 20;

  List<Station> _favoriteStations = [
    Station(id: '8600626', name: 'København H', types: const ['ST']),
    Station(id: '8600646', name: 'Nørreport St.', types: const ['ST']),
    Station(id: '8600858', name: 'CPH Lufthavn', types: const ['ST']),
    Station(id: '8600053', name: 'Aarhus H', types: const ['ST']),
  ];

  List<Map<String, Station>> _favoriteTrips = [
    {'origin': Station(id: '8600626', name: 'København H'), 'dest': Station(id: '8600646', name: 'Nørreport St.')},
    {'origin': Station(id: '8600626', name: 'København H'), 'dest': Station(id: '8600858', name: 'CPH Lufthavn')},
  ];

  List<Station> _recentStations = [];

  /// Stations for the one-tap "go home" / "go to work" buttons.
  Station? _home;
  Station? _work;

  /// Station shown on the home-screen widget; defaults to the first favourite.
  Station? _widgetStation;

  Station? get widgetStation => _widgetStation ?? _favoriteStations.firstOrNull;
  bool isWidgetStation(String id) => widgetStation?.id == id;

  Station? get home => _home;
  Station? get work => _work;

  List<Station> get favoriteStations => List.unmodifiable(_favoriteStations);
  List<Map<String, Station>> get favoriteTrips => List.unmodifiable(_favoriteTrips);
  List<Station> get recentStations => List.unmodifiable(_recentStations);

  /// Names of recent stations, newest first.
  List<String> get recentSearches => _recentStations.map((s) => s.name).toList();

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = prefs.getString(storageKey);
      Map<String, dynamic> data;
      if (raw != null) {
        data = jsonDecode(raw) as Map<String, dynamic>;
      } else {
        // Before 1.3.0 favorites lived inside the settings blob.
        final legacy = prefs.getString(AppConfig.keySettings);
        if (legacy == null) return;
        data = jsonDecode(legacy) as Map<String, dynamic>;
      }
      _fromJson(data);
      if (raw == null) await _save(prefs);
    } catch (e) {
      debugPrint('[FavoritesStore] load failed: $e');
    }
    notifyListeners();
  }

  void _fromJson(Map<String, dynamic> data) {
    Station s(dynamic j) => Station.fromJson(Map<String, dynamic>.from(j as Map));
    if (data['favorite_stations'] is List) {
      _favoriteStations = (data['favorite_stations'] as List).map(s).toList();
    }
    if (data['favorite_trips'] is List) {
      _favoriteTrips = (data['favorite_trips'] as List)
          .map((t) => {'origin': s(t['origin']), 'dest': s(t['dest'])})
          .toList();
    }
    _home = data['home'] is Map ? s(data['home']) : null;
    _work = data['work'] is Map ? s(data['work']) : null;
    _widgetStation = data['widget_station'] is Map ? s(data['widget_station']) : null;
    if (data['recent_stations'] is List) {
      _recentStations = (data['recent_stations'] as List).map(s).toList();
    } else if (data['recent_searches'] is List) {
      _recentStations = (data['recent_searches'] as List)
          .map((n) => Station(id: n.toString(), name: n.toString()))
          .toList();
    }
  }

  Map<String, dynamic> toJson() => {
    'favorite_stations': _favoriteStations.map((s) => s.toJson()).toList(),
    'favorite_trips': _favoriteTrips
        .map((t) => {'origin': t['origin']!.toJson(), 'dest': t['dest']!.toJson()})
        .toList(),
    'recent_stations': _recentStations.map((s) => s.toJson()).toList(),
    if (_home != null) 'home': _home!.toJson(),
    if (_work != null) 'work': _work!.toJson(),
    if (_widgetStation != null) 'widget_station': _widgetStation!.toJson(),
  };

  void setWidgetStation(Station station) {
    _widgetStation = station;
    _changed();
  }

  void setHome(Station? station) {
    _home = station;
    _changed();
  }

  void setWork(Station? station) {
    _work = station;
    _changed();
  }

  Future<void> _save([SharedPreferences? prefs]) async {
    try {
      final p = prefs ?? await SharedPreferences.getInstance();
      await p.setString(storageKey, jsonEncode(toJson()));
    } catch (e) {
      debugPrint('[FavoritesStore] save failed: $e');
    }
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  bool isFavoriteStation(String stationId) => _favoriteStations.any((s) => s.id == stationId);

  void addFavoriteStation(Station station) {
    if (_favoriteStations.any((s) => s.id == station.id || s.name == station.name)) return;
    _favoriteStations = [..._favoriteStations, station];
    _changed();
  }

  void removeFavoriteStation(String stationId) {
    _favoriteStations = _favoriteStations.where((s) => s.id != stationId).toList();
    _changed();
  }

  void addFavoriteTrip(Station origin, Station dest) {
    final exists = _favoriteTrips.any((t) => t['origin']?.name == origin.name && t['dest']?.name == dest.name);
    if (exists) return;
    _favoriteTrips = [
      ..._favoriteTrips,
      {'origin': origin, 'dest': dest},
    ];
    _changed();
  }

  void removeFavoriteTrip(int index) {
    if (index < 0 || index >= _favoriteTrips.length) return;
    _favoriteTrips = [..._favoriteTrips]..removeAt(index);
    _changed();
  }

  void addRecentStation(Station station) {
    final name = station.name.trim().toLowerCase();
    if (name.isEmpty) return;
    final list = _recentStations.where((s) => s.id != station.id && s.name.trim().toLowerCase() != name).toList()
      ..insert(0, station);
    _recentStations = list.take(maxRecent).toList();
    _changed();
  }

  void removeRecentStation(String stationIdOrName) {
    _recentStations = _recentStations.where((s) => s.id != stationIdOrName && s.name != stationIdOrName).toList();
    _changed();
  }

  void clearRecentStations() {
    _recentStations = [];
    _changed();
  }

  void addRecentSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    addRecentStation(Station(id: q, name: q));
  }

  void clearRecentSearches() => clearRecentStations();
}
