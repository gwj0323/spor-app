import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../services/api_client.dart';
import '../i18n/translations.dart';
import 'settings/about_section.dart';
import 'settings/smart_learning_section.dart';
import 'settings/background_section.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';
import '../widgets/ios.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _keyCtrl;
  late TextEditingController _urlCtrl;
  late TextEditingController _hexCtrl;
  bool _obscureKey = true;
  bool _testing = false;
  String? _testResult;
  bool? _testSuccess;

  static const List<Map<String, dynamic>> _presetColors = [
    {"nameKey": "accent_preset_red", "hex": "#C72027", "color": Color(0xFFC72027)},
    {"nameKey": "accent_preset_blue", "hex": "#005776", "color": Color(0xFF005776)},
    {"nameKey": "accent_preset_green", "hex": "#007D55", "color": Color(0xFF007D55)},
    {"nameKey": "accent_preset_orange", "hex": "#E65100", "color": Color(0xFFE65100)},
    {"nameKey": "accent_preset_purple", "hex": "#6750A4", "color": Color(0xFF6750A4)},
    {"nameKey": "accent_preset_teal", "hex": "#006874", "color": Color(0xFF006874)},
    {"nameKey": "accent_preset_amber", "hex": "#B45309", "color": Color(0xFFB45309)},
  ];

  @override
  void initState() {
    super.initState();
    final config = Provider.of<AppConfig>(context, listen: false);
    _keyCtrl = TextEditingController(text: config.apiKey);
    _urlCtrl = TextEditingController(text: config.baseUrl);
    _hexCtrl = TextEditingController(text: config.isSystemAccentColor ? "#C72027" : config.accentColor);
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    _urlCtrl.dispose();
    _hexCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final config = Provider.of<AppConfig>(context);
    if (_keyCtrl.text.isEmpty && config.apiKey.isNotEmpty) {
      _keyCtrl.text = config.apiKey;
    }
    if (_urlCtrl.text.isEmpty && config.baseUrl.isNotEmpty) {
      _urlCtrl.text = config.baseUrl;
    }
  }

  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _testResult = null;
      _testSuccess = null;
    });

    final config = Provider.of<AppConfig>(context, listen: false);
    final client = context.read<RejseplanenApiClient>();
    final res = await client.testConnection(apiKey: _keyCtrl.text, baseUrl: _urlCtrl.text);

    if (mounted) {
      final success = res.success;
      final message = success
          ? (res.sampleName != null
                ? I18n.t(context, "conn_test_success", {"sample": res.sampleName!})
                : I18n.t(context, "conn_ok"))
          : I18n.t(context, "conn_test_failed", {
              "reason": I18n.t(context, res.failure?.messageKey ?? "api_err_network"),
            });
      setState(() {
        _testing = false;
        _testSuccess = success;
        _testResult = message;
      });
      if (success) {
        unawaited(config.setApiKey(_keyCtrl.text));
        config.setBaseUrl(_urlCtrl.text);
      }
    }
  }

  void _applyHex(AppConfig config) {
    final text = _hexCtrl.text.replaceAll('#', '').trim();
    if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(text)) {
      config.setAccentColor('#$text');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(I18n.t(context, "settings_saved_msg"))));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(I18n.t(context, "accent_custom_error"))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    final config = Provider.of<AppConfig>(context);
    final palette = StatusPalette.of(context);

    return Scaffold(
      appBar: AppBar(centerTitle: true, title: Text(I18n.t(context, "settings_title"))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 60),
        children: [
          SettingsGroup(
            header: I18n.t(context, "settings_appearance_group"),
            children: [
              MenuRow<String>(
                title: I18n.t(context, "settings_lang_label"),
                value: config.language,
                options: [
                  ("system", I18n.t(context, "lang_system")),
                  ("zh_CN", "简体中文"),
                  ("en_US", "English"),
                  ("da_DK", "Dansk"),
                ],
                onSelected: config.setLanguage,
              ),
              MenuRow<ThemeMode>(
                title: I18n.t(context, "settings_theme_label"),
                value: config.themeMode,
                options: [
                  (ThemeMode.system, I18n.t(context, "theme_auto")),
                  (ThemeMode.light, I18n.t(context, "theme_light")),
                  (ThemeMode.dark, I18n.t(context, "theme_dark")),
                ],
                onSelected: config.setThemeMode,
              ),
              MenuRow<String>(
                title: I18n.t(context, "settings_navbar_style"),
                value: config.navBarStyle,
                options: [
                  ("liquid_glass", I18n.t(context, "navbar_style_glass")),
                  ("material3", I18n.t(context, "navbar_style_m3")),
                ],
                onSelected: config.setNavBarStyle,
              ),
            ],
          ),

          SettingsGroup(
            header: I18n.t(context, "settings_accent_label"),
            footer: config.isSystemAccentColor ? I18n.t(context, "accent_follow_system_desc") : null,
            children: [
              SwitchRow(
                title: I18n.t(context, "accent_follow_system"),
                value: config.isSystemAccentColor,
                onChanged: (val) {
                  if (val) {
                    config.setAccentColor('system');
                  } else {
                    config.setAccentColor('#C72027');
                    _hexCtrl.text = "#C72027";
                  }
                },
              ),
              if (!config.isSystemAccentColor) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Wrap(
                    spacing: 14,
                    runSpacing: 12,
                    children: [
                      for (final preset in _presetColors)
                        Semantics(
                          button: true,
                          selected: config.accentColor.toLowerCase() == (preset["hex"] as String).toLowerCase(),
                          label: I18n.t(context, preset["nameKey"]),
                          child: GestureDetector(
                            onTap: () {
                              config.setAccentColor(preset["hex"] as String);
                              _hexCtrl.text = preset["hex"] as String;
                            },
                            child: Container(
                              width: 32,
                              height: 32,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: config.accentColor.toLowerCase() == (preset["hex"] as String).toLowerCase()
                                      ? ios.tertiaryLabel
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: preset["color"] as Color, shape: BoxShape.circle),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                  child: Row(
                    children: [
                      Text(I18n.t(context, "accent_custom_hex"), style: theme.textTheme.bodyLarge),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _hexCtrl,
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodyLarge?.copyWith(color: ios.secondaryLabel),
                          decoration: InputDecoration(
                            hintText: I18n.t(context, "accent_custom_hint"),
                            filled: false,
                            isDense: true,
                          ),
                          onSubmitted: (_) => _applyHex(config),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _applyHex(config),
                        child: Text(I18n.t(context, "accent_custom_apply")),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),

          const BackgroundSection(),
          const SmartLearningSection(),
          const AboutSection(),

          // Advanced: API connection. Most people set the key once during
          // onboarding, so it sits last.
          SettingsGroup(
            header: I18n.t(context, "settings_advanced_group"),
            footer: I18n.t(context, "settings_api_key_desc"),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(I18n.t(context, "settings_api_key_short"), style: theme.textTheme.bodyLarge),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _keyCtrl,
                        obscureText: _obscureKey,
                        style: theme.textTheme.bodyLarge,
                        decoration: InputDecoration(
                          hintText: I18n.t(context, "settings_api_key_placeholder"),
                          filled: false,
                          isDense: true,
                        ),
                        onSubmitted: (val) => unawaited(config.setApiKey(val)),
                      ),
                    ),
                    IconButton(
                      tooltip: I18n.t(context, _obscureKey ? "a11y_show_key" : "a11y_hide_key"),
                      icon: Icon(
                        _obscureKey ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                        size: 20,
                        color: ios.secondaryLabel,
                      ),
                      onPressed: () => setState(() => _obscureKey = !_obscureKey),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(I18n.t(context, "settings_base_url_label"), style: theme.textTheme.bodyLarge),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _urlCtrl,
                        style: theme.textTheme.bodyLarge,
                        decoration: const InputDecoration(filled: false, isDense: true),
                        onSubmitted: (val) => config.setBaseUrl(val),
                      ),
                    ),
                  ],
                ),
              ),
              GroupedRow(
                title: Text(
                  I18n.t(context, "settings_test_conn_btn"),
                  style: TextStyle(color: theme.colorScheme.primary),
                ),
                subtitle: _testResult == null
                    ? Text(
                        config.hasApiKey
                            ? "${I18n.t(context, "settings_api_status_saved")} · ${I18n.t(context, "settings_key_chars", {"count": "${config.apiKey.length}"})}"
                            : I18n.t(context, "settings_api_status_none"),
                      )
                    : Text(_testResult!, style: TextStyle(color: _testSuccess == true ? palette.good : palette.bad)),
                trailing: _testing
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : null,
                onTap: _testing ? null : _testConnection,
              ),
              GroupedRow(
                title: Text(I18n.t(context, "settings_save_btn"), style: TextStyle(color: theme.colorScheme.primary)),
                onTap: () {
                  unawaited(config.setApiKey(_keyCtrl.text.trim()));
                  config.setBaseUrl(_urlCtrl.text.trim());
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(I18n.t(context, "settings_saved_feedback")),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
              ),
            ],
          ),

          SettingsGroup(
            footer: I18n.t(context, "settings_mock_fallback_desc"),
            children: [
              SwitchRow(
                title: I18n.t(context, "settings_mock_fallback_label"),
                value: config.mockFallback,
                onChanged: (val) => config.setMockFallback(val),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
