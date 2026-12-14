import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../i18n/translations.dart';
import '../services/api_client.dart';
import '../state/navigation_controller.dart';

/// Tells the user when what they see is not live data: demo timetables,
/// an offline copy, or nothing because the request failed.
class DataStatusBanner extends StatelessWidget {
  final DataSource source;
  final ApiFailure? failure;
  final DateTime? fetchedAt;
  final VoidCallback? onRetry;

  const DataStatusBanner({
    super.key,
    required this.source,
    this.failure,
    this.fetchedAt,
    this.onRetry,
  });

  factory DataStatusBanner.of(ApiResult<dynamic> result, {Key? key, VoidCallback? onRetry}) =>
      DataStatusBanner(
        key: key,
        source: result.source,
        failure: result.failure,
        fetchedAt: result.fetchedAt,
        onRetry: onRetry,
      );

  static bool needsBanner(DataSource source, ApiFailure? failure) =>
      source != DataSource.live || failure != null;

  @override
  Widget build(BuildContext context) {
    if (!needsBanner(source, failure)) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    late final IconData icon;
    late final String text;
    late final Color background;
    late final Color foreground;
    var showSettings = false;

    if (source == DataSource.demo) {
      icon = Icons.science_outlined;
      text = I18n.t(context, 'demo_banner');
      background = scheme.tertiaryContainer;
      foreground = scheme.onTertiaryContainer;
      showSettings = true;
    } else if (source == DataSource.cache) {
      icon = Icons.cloud_off_outlined;
      final time = fetchedAt != null ? DateFormat('HH:mm').format(fetchedAt!) : '';
      final reason = failure != null ? I18n.t(context, failure!.messageKey) : '';
      text = I18n.t(context, 'cache_banner', {'time': time, 'reason': reason}).trim();
      background = scheme.secondaryContainer;
      foreground = scheme.onSecondaryContainer;
    } else {
      icon = Icons.error_outline;
      text = I18n.t(context, failure!.messageKey);
      background = scheme.errorContainer;
      foreground = scheme.onErrorContainer;
      showSettings = failure!.kind == ApiFailureKind.noApiKey || failure!.kind == ApiFailureKind.invalidKey;
    }

    final canRetry = onRetry != null && (failure?.isTransient ?? false);

    return Semantics(
      liveRegion: true,
      container: true,
      child: Material(
        color: background,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(icon, size: 20, color: foreground),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text, style: TextStyle(color: foreground, fontSize: 13)),
              ),
              if (canRetry)
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(foregroundColor: foreground),
                  child: Text(I18n.t(context, 'api_retry')),
                ),
              if (showSettings)
                TextButton(
                  onPressed: () => context.read<NavigationController>().select(AppTab.settings),
                  style: TextButton.styleFrom(foregroundColor: foreground),
                  child: Text(I18n.t(context, 'api_open_settings')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
