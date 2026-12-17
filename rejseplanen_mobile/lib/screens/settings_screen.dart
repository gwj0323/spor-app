import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../services/api_client.dart';
import '../i18n/translations.dart';
import '../state/habits_store.dart';
import 'settings/about_section.dart';
import 'settings/smart_learning_section.dart';
import 'settings/background_section.dart';
import '../theme/app_theme.dart';
import '../theme/status_palette.dart';
import '../widgets/ios.dart';

/// Settings home: one row per category, each with an icon and a summary of
/// its current values, like the Android Settings app.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static Future<void> open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfig>();
    final habits = context.watch<HabitsStore>().smartService;
    String themeName() => I18n.t(context, switch (config.themeMode) {
      ThemeMode.light => "theme_light",
      ThemeMode.dark => "theme_dark",
      _ => "theme_auto",
    });
    String langName() => switch (config.language) {
      "zh_CN" => "简体中文",
      "en_US" => "English",
      "da_DK" => "Dansk",
      _ => I18n.t(context, "lang_system"),
    };

    return Scaffold(
      appBar: AppBar(title: Text(I18n.t(context, "settings_title"))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
        children: [
          GroupedSection(
            separatorIndent: 72,
            children: [
              _CategoryRow(
                icon: Icons.palette_outlined,
                color: const Color(0xFF6750A4),
                title: I18n.t(context, "settings_cat_appearance"),
                summary: "${themeName()} · ${langName()}",
                onTap: () => open(context, const AppearanceSettingsPage()),
              ),
              _CategoryRow(
                icon: Icons.notifications_outlined,
                color: const Color(0xFFE65100),
                title: I18n.t(context, "settings_cat_notifications"),
                summary: I18n.t(context, config.routeAlerts ? "settings_route_alerts_on" : "settings_route_alerts_off"),
                onTap: () => open(context, const NotificationSettingsPage()),
              ),
              _CategoryRow(
                icon: Icons.key_outlined,
                color: const Color(0xFF007D55),
                title: I18n.t(context, "settings_cat_data"),
                summary: I18n.t(context, config.hasApiKey ? "settings_api_status_saved" : "settings_api_status_none"),
                onTap: () => open(context, const ApiSettingsPage()),
              ),
              _CategoryRow(
                icon: Icons.sort_rounded,
                color: const Color(0xFF005776),
                title: I18n.t(context, "settings_ml_group"),
                summary: I18n.t(context, "settings_ml_stats", {
                  "samples": "${habits.learnedSamplesCount}",
                  "events": "${habits.commuteHistoryCount}",
                }),
                onTap: () =>
                    open(context, const _SimplePage(titleKey: "settings_ml_group", child: SmartLearningSection())),
              ),
            ],
          ),
          const SizedBox(height: 16),
          GroupedSection(
            separatorIndent: 72,
            children: [
              _CategoryRow(
                icon: Icons.info_outline_rounded,
                color: const Color(0xFF5F6368),
                title: I18n.t(context, "settings_about_group"),
                summary: I18n.t(context, "settings_about_desc"),
                onTap: () => open(context, const _SimplePage(titleKey: "settings_about_group", child: AboutSection())),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A category on the settings home: a white icon on a coloured circle,
/// the name and a one-line summary.
class _CategoryRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String summary;
  final VoidCallback onTap;

  const _CategoryRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.summary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GroupedRow(
      leading: RowIcon(icon, color: Colors.white, background: color),
      title: Text(title),
      subtitle: Text(summary, maxLines: 1),
      onTap: onTap,
    );
  }
}

/// A sub-page holding one existing settings section.
class _SimplePage extends StatelessWidget {
  final String titleKey;
  final Widget child;

  const _SimplePage({required this.titleKey, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(I18n.t(context, titleKey))),
      body: ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 32), children: [child]),
    );
  }
}

/// Notifications: route alerts, the test notification and the widget.
class NotificationSettingsPage extends StatelessWidget {
  const NotificationSettingsPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const _SimplePage(titleKey: "settings_cat_notifications", child: BackgroundSection());
}

/// Appearance: language, dark mode, navigation bar and accent colour.
class AppearanceSettingsPage extends StatefulWidget {
  const AppearanceSettingsPage({super.key});

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  late final TextEditingController _hexCtrl;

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
    final config = context.read<AppConfig>();
    _hexCtrl = TextEditingController(text: config.isSystemAccentColor ? "#C72027" : config.accentColor);
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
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

    return Scaffold(
      appBar: AppBar(title: Text(I18n.t(context, "settings_cat_appearance"))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
        children: [
          SettingsGroup(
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
        ],
      ),
    );
  }
}

/// Data source: the Rejseplanen API key and address, and sample data.
class ApiSettingsPage extends StatefulWidget {
  const ApiSettingsPage({super.key});

  @override
  State<ApiSettingsPage> createState() => _ApiSettingsPageState();
}

class _ApiSettingsPageState extends State<ApiSettingsPage> {
  late final TextEditingController _keyCtrl;
  late final TextEditingController _urlCtrl;
  bool _obscureKey = true;
  bool _testing = false;
  String? _testResult;
  bool? _testSuccess;

  @override
  void initState() {
    super.initState();
    final config = context.read<AppConfig>();
    _keyCtrl = TextEditingController(text: config.apiKey);
    _urlCtrl = TextEditingController(text: config.baseUrl);
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = IosColors.of(context);
    final config = Provider.of<AppConfig>(context);
    final palette = StatusPalette.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(I18n.t(context, "settings_cat_data"))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
        children: [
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
                        _obscureKey ? Icons.visibility_outlined : Icons.visibility_off_outlined,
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
