import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../services/api_client.dart';
import '../i18n/translations.dart';
import 'settings/about_section.dart';
import 'settings/smart_learning_section.dart';
import 'settings/background_section.dart';
import '../theme/status_palette.dart';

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final config = Provider.of<AppConfig>(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(I18n.t(context, "settings_title"), style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          // Group 2: Appearance & Language
          Text(
            I18n.t(context, "settings_appearance_group"),
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
          ),
          const SizedBox(height: 8),

          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  // Language Selector
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.language),
                    title: Text(I18n.t(context, "settings_lang_label")),
                    trailing: DropdownButton<String>(
                      value: config.language,
                      underline: const SizedBox(),
                      items: [
                        DropdownMenuItem(value: "system", child: Text(I18n.t(context, "lang_system"))),
                        const DropdownMenuItem(value: "zh_CN", child: Text("简体中文")),
                        const DropdownMenuItem(value: "en_US", child: Text("English")),
                        const DropdownMenuItem(value: "da_DK", child: Text("Dansk")),
                      ],
                      onChanged: (val) {
                        if (val != null) config.setLanguage(val);
                      },
                    ),
                  ),
                  const Divider(height: 1),

                  // Theme Selector
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.palette_outlined),
                    title: Text(I18n.t(context, "settings_theme_label")),
                    trailing: DropdownButton<ThemeMode>(
                      value: config.themeMode,
                      underline: const SizedBox(),
                      items: [
                        DropdownMenuItem(value: ThemeMode.system, child: Text(I18n.t(context, "theme_auto"))),
                        DropdownMenuItem(value: ThemeMode.light, child: Text(I18n.t(context, "theme_light"))),
                        DropdownMenuItem(value: ThemeMode.dark, child: Text(I18n.t(context, "theme_dark"))),
                      ],
                      onChanged: (val) {
                        if (val != null) config.setThemeMode(val);
                      },
                    ),
                  ),
                  const Divider(height: 1),

                  // Navigation Bar Style Section
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.blur_on),
                          title: Text(I18n.t(context, "settings_navbar_style")),
                          subtitle: Text(
                            I18n.t(context, "settings_navbar_style_desc"),
                            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<String>(
                            showSelectedIcon: true,
                            segments: [
                              ButtonSegment<String>(
                                value: "liquid_glass",
                                icon: const Icon(Icons.auto_awesome, size: 16),
                                label: Text(I18n.t(context, "navbar_style_glass")),
                              ),
                              ButtonSegment<String>(
                                value: "material3",
                                icon: const Icon(Icons.dock, size: 16),
                                label: Text(I18n.t(context, "navbar_style_m3")),
                              ),
                            ],
                            selected: {config.navBarStyle},
                            onSelectionChanged: (newSelection) {
                              if (newSelection.isNotEmpty) {
                                config.setNavBarStyle(newSelection.first);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 24),

                  // Accent Color Section
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.color_lens_outlined),
                    title: Text(I18n.t(context, "settings_accent_label")),
                    subtitle: Text(
                      I18n.t(context, "settings_accent_desc"),
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),

                  // Option 1: Follow system
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(I18n.t(context, "accent_follow_system")),
                    subtitle: Text(
                      I18n.t(context, "accent_follow_system_desc"),
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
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

                  // Preset colors & custom hex when not following system
                  if (!config.isSystemAccentColor) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      children: _presetColors.map((preset) {
                        final String hex = preset["hex"] as String;
                        final Color color = preset["color"] as Color;
                        final bool isSelected = config.accentColor.toLowerCase() == hex.toLowerCase();

                        return GestureDetector(
                          onTap: () {
                            config.setAccentColor(hex);
                            _hexCtrl.text = hex;
                          },
                          child: Tooltip(
                            message: I18n.t(context, preset["nameKey"]),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: isSelected
                                    ? Border.all(color: theme.colorScheme.onSurface, width: 3)
                                    : Border.all(color: Colors.black12, width: 1),
                                boxShadow: isSelected
                                    ? [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 8, spreadRadius: 2)]
                                    : null,
                              ),
                              child: isSelected ? const Icon(Icons.check, color: Colors.white, size: 20) : null,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),

                    // Custom hex code input
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _hexCtrl,
                            decoration: InputDecoration(
                              hintText: I18n.t(context, "accent_custom_hint"),
                              labelText: I18n.t(context, "accent_custom_hex"),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () {
                            final String text = _hexCtrl.text.replaceAll('#', '').trim();
                            if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(text)) {
                              config.setAccentColor('#$text');
                              ScaffoldMessenger.of(
                                context,
                              ).showSnackBar(SnackBar(content: Text(I18n.t(context, "settings_saved_msg"))));
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(I18n.t(context, "accent_custom_error")),
                                  backgroundColor: StatusPalette.of(context).bad,
                                ),
                              );
                            }
                          },
                          child: Text(I18n.t(context, "accent_custom_apply")),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          const BackgroundSection(),
          const SizedBox(height: 20),
          const SmartLearningSection(),
          const SizedBox(height: 20),
          const AboutSection(),
          const SizedBox(height: 20),
          // Advanced: API connection. Most people set the key once during
          // onboarding, so it sits last and starts folded.
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              leading: Icon(Icons.vpn_key_outlined, color: theme.colorScheme.primary),
              title: Text(
                I18n.t(context, "settings_advanced_group"),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                config.apiKey.isNotEmpty
                    ? I18n.t(context, "settings_api_status_saved")
                    : I18n.t(context, "settings_api_status_none"),
                style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        I18n.t(context, "settings_api_key_label"),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        I18n.t(context, "settings_api_key_desc"),
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _keyCtrl,
                        obscureText: _obscureKey,
                        decoration: InputDecoration(
                          hintText: I18n.t(context, "settings_api_key_placeholder"),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          suffixIcon: IconButton(
                            tooltip: I18n.t(context, _obscureKey ? "a11y_show_key" : "a11y_hide_key"),
                            icon: Icon(_obscureKey ? Icons.visibility : Icons.visibility_off),
                            onPressed: () => setState(() => _obscureKey = !_obscureKey),
                          ),
                        ),
                        onSubmitted: (val) => unawaited(config.setApiKey(val)),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            config.hasApiKey ? Icons.check_circle_outline : Icons.info_outline,
                            size: 14,
                            color: config.hasApiKey ? StatusPalette.of(context).good : StatusPalette.of(context).warn,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            config.hasApiKey
                                ? "${I18n.t(context, "settings_api_status_saved")} (${I18n.t(context, "settings_key_chars", {"count": "${config.apiKey.length}"})})"
                                : I18n.t(context, "settings_api_status_none"),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: config.hasApiKey ? StatusPalette.of(context).good : StatusPalette.of(context).warn,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      Text(
                        I18n.t(context, "settings_base_url_label"),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        controller: _urlCtrl,
                        decoration: InputDecoration(
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        ),
                        onSubmitted: (val) => config.setBaseUrl(val),
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _testing ? null : _testConnection,
                            icon: _testing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.network_check, size: 18),
                            label: Text(I18n.t(context, "settings_test_conn_btn")),
                          ),
                          const SizedBox(width: 10),
                          FilledButton.icon(
                            onPressed: () {
                              final key = _keyCtrl.text.trim();
                              final url = _urlCtrl.text.trim();
                              unawaited(config.setApiKey(key));
                              config.setBaseUrl(url);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Row(
                                    children: [
                                      const Icon(Icons.check_circle, color: Colors.white, size: 20),
                                      const SizedBox(width: 8),
                                      Text(I18n.t(context, "settings_saved_feedback")),
                                    ],
                                  ),
                                  backgroundColor: StatusPalette.of(context).good,
                                  duration: const Duration(seconds: 2),
                                  behavior: SnackBarBehavior.floating,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              );
                            },
                            icon: const Icon(Icons.save_outlined, size: 18),
                            label: Text(I18n.t(context, "settings_save_btn")),
                          ),
                        ],
                      ),

                      if (_testResult != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _testSuccess == true
                                ? StatusPalette.of(context).good.withValues(alpha: 0.12)
                                : StatusPalette.of(context).bad.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _testSuccess == true ? Icons.check_circle : Icons.error,
                                color: _testSuccess == true
                                    ? StatusPalette.of(context).good
                                    : StatusPalette.of(context).bad,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _testResult!,
                                  style: TextStyle(
                                    color: _testSuccess == true
                                        ? StatusPalette.of(context).good
                                        : StatusPalette.of(context).bad,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const Divider(height: 24),

                      // Mock Fallback Switch
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(I18n.t(context, "settings_mock_fallback_label")),
                        subtitle: Text(
                          I18n.t(context, "settings_mock_fallback_desc"),
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                        ),
                        value: config.mockFallback,
                        onChanged: (val) => config.setMockFallback(val),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
