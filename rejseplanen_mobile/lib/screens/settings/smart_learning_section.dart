import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../i18n/translations.dart';
import '../../state/habits_store.dart';

/// Settings group showing what the on-device model has learned, with a reset.
class SmartLearningSection extends StatelessWidget {
  const SmartLearningSection({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Group 3: On-Device Machine Learning
        Text(
          I18n.t(context, "settings_ml_group"),
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
        ),
        const SizedBox(height: 8),

        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.psychology_outlined, size: 20, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        I18n.t(context, "settings_ml_stats", {
                          "samples": "${context.watch<HabitsStore>().smartService.learnedSamplesCount}",
                          "events": "${context.watch<HabitsStore>().smartService.commuteHistoryCount}",
                        }),
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  I18n.t(context, "settings_ml_desc"),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      context.read<HabitsStore>().reset(clearHistory: true);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(I18n.t(context, "settings_ml_reset_done")),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    icon: const Icon(Icons.restart_alt, size: 16),
                    label: Text(I18n.t(context, "settings_ml_reset_btn"), style: const TextStyle(fontSize: 12.5)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
