import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../i18n/translations.dart';
import '../../state/habits_store.dart';
import '../../widgets/ios.dart';

/// Settings group showing what the on-device model has learned, with a reset.
class SmartLearningSection extends StatelessWidget {
  const SmartLearningSection({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final service = context.watch<HabitsStore>().smartService;
    return SettingsGroup(
      header: I18n.t(context, "settings_ml_group"),
      footer: I18n.t(context, "settings_ml_desc"),
      children: [
        GroupedRow(
          title: Text(
            I18n.t(context, "settings_ml_stats", {
              "samples": "${service.learnedSamplesCount}",
              "events": "${service.commuteHistoryCount}",
            }),
          ),
        ),
        GroupedRow(
          title: Text(I18n.t(context, "settings_ml_reset_btn"), style: TextStyle(color: theme.colorScheme.error)),
          onTap: () {
            context.read<HabitsStore>().reset(clearHistory: true);
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(I18n.t(context, "settings_ml_reset_done"))));
          },
        ),
      ],
    );
  }
}
