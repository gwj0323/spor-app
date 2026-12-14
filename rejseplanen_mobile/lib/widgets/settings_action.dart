import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import '../i18n/translations.dart';
import 'ios.dart';
import '../screens/settings_screen.dart';

/// Opens the settings page on top of the current tab.
void openSettings(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
}

/// Gear button for the app bar of each main tab.
class SettingsAction extends StatelessWidget {
  const SettingsAction({super.key});

  @override
  Widget build(BuildContext context) {
    return CircleIconButton(
      icon: CupertinoIcons.gear_alt,
      tooltip: I18n.t(context, "nav_settings"),
      onPressed: () => openSettings(context),
    );
  }
}
