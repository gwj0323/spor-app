import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_config.dart';
import '../../i18n/translations.dart';
import '../../services/update_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ios.dart';

/// Settings group with version, update check and legal links.
class AboutSection extends StatefulWidget {
  const AboutSection({super.key});

  @override
  State<AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends State<AboutSection> {
  bool _checkingUpdate = false;

  Future<void> _handleCheckUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);

    final res = await UpdateService.checkUpdate();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);

    if (res.success && res.release != null) {
      final rel = res.release!;
      if (rel.hasUpdate) {
        final isAndroid = defaultTargetPlatform == TargetPlatform.android;
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(I18n.t(context, "settings_update_found")),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    rel.name.isNotEmpty ? rel.name : "Version ${rel.cleanVersion}",
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  if (isAndroid) ...[
                    const SizedBox(height: 6),
                    Text(
                      I18n.t(context, "settings_update_play_hint"),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (rel.body.trim().isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(rel.body.trim(), style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(I18n.t(context, "common_later"))),
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  UpdateService.openStoreOrReleaseUrl(fallbackUrl: rel.htmlUrl);
                },
                child: Text(
                  isAndroid ? I18n.t(context, "settings_update_in_store") : I18n.t(context, "settings_download_update"),
                ),
              ),
            ],
          ),
        );
      } else {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(I18n.t(context, "settings_already_latest", {"version": AppConfig.appVersion}))),
        );
      }
    } else {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(I18n.t(context, "settings_update_failed"))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = IosColors.of(context).secondaryLabel;
    return SettingsGroup(
      header: I18n.t(context, "settings_about_group"),
      footer: "${I18n.t(context, "settings_about_disclaimer")}\n${I18n.t(context, "settings_about_author")}",
      children: [
        GroupedRow(
          title: const Text("Spor"),
          subtitle: Text(I18n.t(context, "settings_about_desc")),
          trailing: Text(
            "${AppConfig.appVersion} (${AppConfig.appBuildNumber})",
            style: theme.textTheme.bodyLarge?.copyWith(color: muted),
          ),
        ),
        GroupedRow(
          title: Text(I18n.t(context, "settings_check_update")),
          trailing: _checkingUpdate
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : null,
          chevron: !_checkingUpdate,
          onTap: _checkingUpdate ? null : _handleCheckUpdate,
        ),
        GroupedRow(
          title: Text(I18n.t(context, "settings_privacy_policy")),
          chevron: true,
          onTap: () async {
            final uri = Uri.parse(AppConfig.privacyPolicyUrl);
            if (await canLaunchUrl(uri)) {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          },
        ),
      ],
    );
  }
}
