import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../i18n/translations.dart';
import '../services/api_client.dart';

/// First-run screen: either enter a Rejseplanen API key (tested before it is
/// saved) or continue with clearly labelled demo data.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _keyCtrl = TextEditingController();
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveKey() async {
    final key = _keyCtrl.text.trim();
    if (key.isEmpty) return;
    final config = context.read<AppConfig>();
    final client = context.read<RejseplanenApiClient>();
    final failedText = I18n.t(context, 'onboarding_key_failed');
    setState(() {
      _checking = true;
      _error = null;
    });
    final result = await client.testConnection(apiKey: key);
    if (!mounted) return;
    if (!result.success) {
      final reason = result.failure == null ? '' : I18n.t(context, result.failure!.messageKey);
      setState(() {
        _checking = false;
        _error = reason.isEmpty ? failedText : '$failedText\n$reason';
      });
      return;
    }
    await config.setApiKey(key);
    await config.completeOnboarding();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.asset('assets/icon.png', width: 80, height: 80, semanticLabel: 'Spor'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    I18n.t(context, 'onboarding_title'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.displayMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    I18n.t(context, 'onboarding_intro'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 28),
                  TextField(
                    controller: _keyCtrl,
                    enabled: !_checking,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      hintText: I18n.t(context, 'settings_api_key_label'),
                      errorText: _error,
                      errorMaxLines: 4,
                    ),
                    onSubmitted: (_) => _saveKey(),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      child: Text(I18n.t(context, 'settings_labs_link_btn')),
                      onPressed: () =>
                          unawaited(launchUrl(Uri.parse(AppConfig.apiSignupUrl), mode: LaunchMode.externalApplication)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: _checking ? null : _saveKey,
                    child: _checking
                        ? SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              semanticsLabel: I18n.t(context, 'onboarding_checking'),
                            ),
                          )
                        : Text(I18n.t(context, 'onboarding_use_key')),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: _checking
                        ? null
                        : () => unawaited(context.read<AppConfig>().completeOnboarding(useDemo: true)),
                    child: Text(I18n.t(context, 'onboarding_use_demo')),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    I18n.t(context, 'onboarding_demo_note'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
