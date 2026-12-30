import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n/translations.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';
import '../services/api_client.dart';
import 'settings_action.dart';

/// Tells the user when what they see is not live data: demo timetables,
/// an offline copy, or nothing because the request failed.
class DataStatusBanner extends StatelessWidget {
  final DataSource source;
  final ApiFailure? failure;
  final DateTime? fetchedAt;
  final VoidCallback? onRetry;

  /// Card colour; defaults to the grouped-list card colour.
  final Color? background;

  const DataStatusBanner({
    super.key,
    required this.source,
    this.failure,
    this.fetchedAt,
    this.onRetry,
    this.background,
  });

  factory DataStatusBanner.of(ApiResult<dynamic> result, {Key? key, VoidCallback? onRetry, Color? background}) =>
      DataStatusBanner(
        key: key,
        source: result.source,
        failure: result.failure,
        fetchedAt: result.fetchedAt,
        onRetry: onRetry,
        background: background,
      );

  static bool needsBanner(DataSource source, ApiFailure? failure) => source != DataSource.live || failure != null;

  @override
  Widget build(BuildContext context) {
    if (!needsBanner(source, failure)) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final ios = IosColors.of(context);

    late final IconData icon;
    late final String text;
    late final Color iconColor;
    var showSettings = false;

    if (source == DataSource.demo) {
      icon = Icons.info_outline_rounded;
      text = I18n.t(context, 'demo_banner');
      iconColor = ios.secondaryLabel;
      showSettings = true;
    } else if (source == DataSource.cache) {
      icon = Icons.wifi_off_rounded;
      final time = fetchedAt != null ? DateFormat('HH:mm').format(fetchedAt!) : '';
      final reason = failure != null ? I18n.t(context, failure!.messageKey) : '';
      text = I18n.t(context, 'cache_banner', {'time': time, 'reason': reason}).trim();
      iconColor = StatusPalette.of(context).warn;
    } else {
      icon = Icons.warning_amber_rounded;
      text = I18n.t(context, failure!.messageKey);
      iconColor = theme.colorScheme.error;
      showSettings = failure!.kind == ApiFailureKind.noApiKey || failure!.kind == ApiFailureKind.invalidKey;
    }

    final canRetry = onRetry != null && (failure?.isTransient ?? false);
    final linkStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );

    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        decoration: BoxDecoration(
          color: background ?? ios.secondaryGroupedBackground,
          borderRadius: BorderRadius.circular(12),
        ),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
        child: Row(
          children: [
            Icon(icon, size: 18, color: iconColor),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(text, style: theme.textTheme.bodySmall?.copyWith(color: ios.label)),
              ),
            ),
            if (canRetry)
              TextButton(
                style: TextButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: onRetry,
                child: Text(I18n.t(context, 'api_retry'), style: linkStyle),
              ),
            if (showSettings)
              TextButton(
                style: TextButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: () => openApiSettings(context),
                child: Text(I18n.t(context, 'api_open_settings'), style: linkStyle),
              ),
          ],
        ),
      ),
    );
  }
}
