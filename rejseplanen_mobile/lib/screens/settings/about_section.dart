import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_config.dart';
import '../../i18n/translations.dart';
import '../../services/update_service.dart';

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

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Text(I18n.t(context, "settings_checking_update")),
          ],
        ),
        duration: const Duration(seconds: 2),
      ),
    );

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
            title: Row(
              children: [
                Icon(Icons.system_update, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(I18n.t(context, "settings_update_found")),
              ],
            ),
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
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  UpdateService.openStoreOrReleaseUrl(fallbackUrl: rel.htmlUrl);
                },
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(
                  isAndroid ? I18n.t(context, "settings_update_in_store") : I18n.t(context, "settings_download_update"),
                ),
              ),
            ],
          ),
        );
      } else {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_outline, color: Colors.greenAccent),
                const SizedBox(width: 10),
                Expanded(child: Text(I18n.t(context, "settings_already_latest", {"version": AppConfig.appVersion}))),
              ],
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.orangeAccent),
              const SizedBox(width: 10),
              Expanded(child: Text(I18n.t(context, "settings_update_failed"))),
            ],
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Group 4: About
        Text(
          I18n.t(context, "settings_about_group"),
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
        ),
        const SizedBox(height: 8),

        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text("Spor", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: _checkingUpdate ? null : _handleCheckUpdate,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: _checkingUpdate
                          ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.sync, size: 15),
                      label: Text(I18n.t(context, "settings_check_update"), style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  I18n.t(context, "settings_about_desc"),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Text(
                  I18n.t(context, "settings_about_author"),
                  style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  I18n.t(context, "settings_about_disclaimer"),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 11.5),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      "Version ${AppConfig.appVersion} (Build ${AppConfig.appBuildNumber})",
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () async {
                        final uri = Uri.parse(AppConfig.privacyPolicyUrl);
                        if (await canLaunchUrl(uri)) {
                          await launchUrl(uri, mode: LaunchMode.externalApplication);
                        }
                      },
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.privacy_tip_outlined, size: 13, color: theme.colorScheme.primary),
                            const SizedBox(width: 4),
                            Text(
                              I18n.t(context, "settings_privacy_policy"),
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.primary,
                                decoration: TextDecoration.underline,
                                decorationColor: theme.colorScheme.primary.withValues(alpha: 0.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
