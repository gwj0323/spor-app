import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../i18n/translations.dart';
import '../models/station.dart';
import '../state/favorites_store.dart';
import 'station_picker.dart';

/// Two one-tap buttons: plan a trip from where you are to home or to work.
/// The first tap asks for the place; a long press changes it.
class HomeWorkBar extends StatelessWidget {
  /// Called with the chosen destination.
  final void Function(Station destination) onGo;

  const HomeWorkBar({super.key, required this.onGo});

  @override
  Widget build(BuildContext context) {
    final favorites = context.watch<FavoritesStore>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: _PlaceButton(
              icon: Icons.home_outlined,
              label: I18n.t(context, "hw_home"),
              station: favorites.home,
              pickTitle: I18n.t(context, "hw_pick_home"),
              onSet: favorites.setHome,
              onGo: onGo,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _PlaceButton(
              icon: Icons.work_outline,
              label: I18n.t(context, "hw_work"),
              station: favorites.work,
              pickTitle: I18n.t(context, "hw_pick_work"),
              onSet: favorites.setWork,
              onGo: onGo,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaceButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Station? station;
  final String pickTitle;
  final void Function(Station?) onSet;
  final void Function(Station) onGo;

  const _PlaceButton({
    required this.icon,
    required this.label,
    required this.station,
    required this.pickTitle,
    required this.onSet,
    required this.onGo,
  });

  Future<Station?> _pick(BuildContext context) async {
    final s = await StationPickerModal.show(context, title: pickTitle);
    if (s != null) onSet(s);
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = station;
    return Semantics(
      button: true,
      hint: I18n.t(context, "hw_long_press_hint"),
      child: Material(
        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            final target = current ?? await _pick(context);
            if (target != null) onGo(target);
          },
          onLongPress: () => _pick(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(icon, color: theme.colorScheme.onSecondaryContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(fontWeight: FontWeight.bold, color: theme.colorScheme.onSecondaryContainer),
                      ),
                      Text(
                        current?.name ?? I18n.t(context, "hw_tap_to_set"),
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
