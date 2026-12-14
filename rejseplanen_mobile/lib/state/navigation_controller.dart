import 'package:flutter/foundation.dart';

/// Bottom navigation tabs, in display order.
enum AppTab { trip, board, favorites, settings }

/// Which bottom tab is showing. Screens kept alive in the IndexedStack use it
/// to pause work (such as auto-refresh) while they are hidden.
class NavigationController extends ChangeNotifier {
  AppTab _current = AppTab.trip;

  AppTab get current => _current;
  int get index => _current.index;

  void select(AppTab tab) {
    if (tab == _current) return;
    _current = tab;
    notifyListeners();
  }

  void selectIndex(int index) => select(AppTab.values[index]);
}
