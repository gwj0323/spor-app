import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/station.dart';
import '../models/trip.dart';
import '../services/smart/delay_history.dart';
import '../services/smart_transit_service.dart';

/// On-device learned travel habits (commute predictions and route ranking).
class HabitsStore extends ChangeNotifier {
  final SmartTransitService smartService;

  HabitsStore({SmartTransitService? service}) : smartService = service ?? SmartTransitService();

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    await smartService.loadFromPrefs(prefs);
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await smartService.saveToPrefs(prefs);
    } catch (e) {
      debugPrint('[HabitsStore] save failed: $e');
    }
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  void recordRouteSearch(Station origin, Station dest) {
    smartService.recordCommuteAction(origin, dest, weight: 1.0);
    _changed();
  }

  void recordTripChoice(Station origin, Station dest, TripProposal chosen, List<TripProposal> candidates) {
    smartService.recordCommuteAction(origin, dest, weight: 2.5);
    smartService.learnFromTripSelection(chosen, candidates);
    _changed();
  }

  void recordBoardStationView(Station station) {
    smartService.recordBoardStationView(station);
    _changed();
  }

  void reset({bool clearHistory = false}) {
    smartService.resetMlState(clearHistory: clearHistory);
    if (clearHistory) unawaited(DelayHistory.shared.clear());
    _changed();
  }
}
