import 'package:flutter/foundation.dart';
import '../models/station.dart';

/// Bottom navigation tabs, in display order. Settings is not a tab: it opens
/// from the gear button in each tab's app bar.
enum AppTab { trip, board, favorites }

/// A route that another screen asked the trip tab to search.
class TripRequest {
  final Station origin;
  final Station destination;

  const TripRequest(this.origin, this.destination);
}

/// Which bottom tab is showing, plus one-shot requests that let a screen send
/// the user to another tab with a station or route already filled in (instead
/// of pushing a second copy of that screen over the navigation bar).
///
/// Screens kept alive in the IndexedStack also use [current] to pause work
/// (such as auto-refresh) while they are hidden.
class NavigationController extends ChangeNotifier {
  AppTab _current = AppTab.trip;
  Station? _pendingBoardStation;
  TripRequest? _pendingTrip;

  AppTab get current => _current;
  int get index => _current.index;

  void select(AppTab tab) {
    if (tab == _current) return;
    _current = tab;
    notifyListeners();
  }

  void selectIndex(int index) => select(AppTab.values[index]);

  /// Switches to the board tab showing [station].
  void openBoard(Station station) {
    _pendingBoardStation = station;
    _current = AppTab.board;
    notifyListeners();
  }

  /// Switches to the trip tab and searches [origin] → [destination].
  void openTrip(Station origin, Station destination) {
    _pendingTrip = TripRequest(origin, destination);
    _current = AppTab.trip;
    notifyListeners();
  }

  /// Returns the pending board station once, then clears it.
  Station? takeBoardStation() {
    final s = _pendingBoardStation;
    _pendingBoardStation = null;
    return s;
  }

  /// Returns the pending trip request once, then clears it.
  TripRequest? takeTripRequest() {
    final r = _pendingTrip;
    _pendingTrip = null;
    return r;
  }
}
