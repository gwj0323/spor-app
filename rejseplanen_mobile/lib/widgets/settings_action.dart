import 'package:material_ui/material_ui.dart';
import '../i18n/translations.dart';
import 'ios.dart';
import '../screens/settings_screen.dart';

/// Opens the settings page on top of the current tab.
void openSettings(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
}

/// Opens the API key settings directly, for "Add key" prompts.
void openApiSettings(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ApiSettingsPage()));
}

/// Gear button for the app bar of each main tab.
class SettingsAction extends StatelessWidget {
  const SettingsAction({super.key});

  @override
  Widget build(BuildContext context) {
    return CircleIconButton(
      icon: Icons.settings_outlined,
      tooltip: I18n.t(context, "nav_settings"),
      onPressed: () => openSettings(context),
    );
  }
}
