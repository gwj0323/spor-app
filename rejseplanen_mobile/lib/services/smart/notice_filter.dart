/// Decides whether a service message matters to someone riding between two
/// stops. Only clear mismatches are ruled out; when in doubt it matters.
class NoticeFilter {
  NoticeFilter._();

  static final _lift = RegExp(r'elevator|rulletrappe', caseSensitive: false);

  /// Station name reduced to what messages use: "Fredericia St." -> "fredericia".
  static String _core(String name) => name
      .toLowerCase()
      .replaceAll(RegExp(r'\(.*?\)'), '')
      .replaceAll(RegExp(r'\bst\b\.?|\bstation\b'), '')
      .split(',')
      .first
      .trim();

  static int? _int(dynamic v) => v is num ? v.toInt() : null;

  /// [from] and [to] are the stops of the ride, with their position on the
  /// route when known. For a departure board [to] is null: the user may ride on to any later stop.
  static bool matters(Map<String, dynamic> message, {required String from, String? to, int? fromIdx, int? toIdx}) {
    final text = '${message['head'] ?? ''} ${message['text'] ?? ''}';
    // A broken lift matters only where the user gets on or off.
    if (_lift.hasMatch(text)) {
      final lower = text.toLowerCase();
      return [from, ?to].map(_core).any((n) => n.isNotEmpty && lower.contains(n));
    }
    final start = _int(message['routeIdxFrom']);
    final end = _int(message['routeIdxTo']);
    if (start == null || end == null || end < start) return true;
    if (fromIdx != null && end <= fromIdx && end != start) return false;
    if (fromIdx != null && end < fromIdx) return false;
    if (toIdx != null && start >= toIdx && end != start) return false;
    if (toIdx != null && start > toIdx) return false;
    return true;
  }
}
