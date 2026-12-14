import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_client.dart';

/// User settings: API access, appearance and language.
///
/// Favorites, learned habits and trip alerts live in their own stores
/// (see lib/state/) so that changing one does not rebuild every screen.
class AppConfig extends ChangeNotifier implements ApiCredentials {
  static const String appVersion = '1.3.0';
  static const int appBuildNumber = 27;
  static const String androidPackageName = 'com.spor.mobile';
  static const String googlePlayUrl = 'https://play.google.com/store/apps/details?id=$androidPackageName';
  static const String googlePlayMarketUri = 'market://details?id=$androidPackageName';
  static const String privacyPolicyUrl = 'https://github.com/gwj0323/spor-app/blob/main/PRIVACY_POLICY.md';
  static const String apiSignupUrl = 'https://labs.rejseplanen.dk/';

  static const String keySettings = 'rejseplanen_settings';

  /// Used both as the secure storage key and, before 1.3.0, as the
  /// plain-text SharedPreferences key that is migrated away.
  static const String keyApiKey = 'rejseplanen_api_key';
  static const String _keyBaseUrl = 'rejseplanen_base_url';
  static const String _keyOnboardingDone = 'spor_onboarding_done_v1';

  final FlutterSecureStorage _secureStorage;

  AppConfig({FlutterSecureStorage? secureStorage}) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  String _apiKey = '';
  String _baseUrl = RejseplanenApiClient.defaultBaseUrl;
  bool _mockFallback = true;
  String _language = 'system'; // 'system', 'zh_CN', 'en_US', 'da_DK'
  ThemeMode _themeMode = ThemeMode.system;
  String _accentColor = 'system'; // 'system' (Material You) or hex like '#C72027'
  String _navBarStyle = 'liquid_glass'; // 'liquid_glass' or 'material3'
  int _autoRefreshInterval = 30;
  bool _onboardingDone = false;
  bool _routeAlerts = false;

  @override
  String get apiKey => _apiKey;
  @override
  String get baseUrl => _baseUrl;
  @override
  bool get mockFallback => _mockFallback;
  String get language => _language;
  ThemeMode get themeMode => _themeMode;
  String get accentColor => _accentColor;
  bool get isSystemAccentColor => _accentColor == 'system';
  int get autoRefreshInterval => _autoRefreshInterval;
  String get navBarStyle => _navBarStyle;

  /// Background checks of saved routes for cancellations and big delays.
  bool get routeAlerts => _routeAlerts;
  bool get hasApiKey => _apiKey.trim().isNotEmpty;

  /// True until the user has either entered a key or chosen to try the demo.
  bool get needsOnboarding => !_onboardingDone && !hasApiKey;

  /// Effective language code ('zh_CN', 'en_US', 'da_DK'), resolving 'system'.
  String get effectiveLanguage {
    if (_language != 'system') return _language;
    try {
      final code = ui.PlatformDispatcher.instance.locale.languageCode.toLowerCase();
      if (code == 'zh') return 'zh_CN';
      if (code == 'da') return 'da_DK';
    } catch (_) {}
    return 'en_US';
  }

  Color get customAccentColor {
    const fallback = Color(0xFFC72027);
    if (_accentColor == 'system') return fallback;
    try {
      var hex = _accentColor.replaceAll('#', '').trim();
      if (hex.length == 6) hex = 'FF$hex';
      return Color(int.parse(hex, radix: 16));
    } catch (_) {
      return fallback;
    }
  }

  Future<void>? _loadFuture;

  Future<void> loadSettings() => _loadFuture ??= _doLoadSettings();

  Future<void> _doLoadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final dataStr = prefs.getString(keySettings);
      final data = dataStr != null ? jsonDecode(dataStr) as Map<String, dynamic> : <String, dynamic>{};

      _baseUrl = prefs.getString(_keyBaseUrl) ?? (data['base_url'] as String?) ?? _baseUrl;
      _mockFallback = data['mock_fallback'] as bool? ?? true;
      _language = data['language'] as String? ?? 'system';
      _autoRefreshInterval = (data['auto_refresh_interval'] as num?)?.toInt() ?? 30;
      _accentColor = data['accent_color'] as String? ?? 'system';
      _navBarStyle = data['nav_bar_style'] as String? ?? 'liquid_glass';
      _routeAlerts = data['route_alerts'] as bool? ?? false;
      _themeMode = switch (data['theme']) {
        'Light' => ThemeMode.light,
        'Dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      _onboardingDone = prefs.getBool(_keyOnboardingDone) ?? (dataStr != null);

      _apiKey = await _loadApiKey(prefs, data);
    } catch (e) {
      debugPrint('[AppConfig] Error loading settings: $e');
    }
    notifyListeners();
  }

  /// Reads the key from secure storage, moving a plain-text key left in
  /// SharedPreferences by older versions into secure storage first.
  Future<String> _loadApiKey(SharedPreferences prefs, Map<String, dynamic> data) async {
    final legacy = (prefs.getString(keyApiKey) ?? data['api_key'] as String? ?? '').trim();
    try {
      if (legacy.isNotEmpty) {
        final existing = await _secureStorage.read(key: keyApiKey);
        if (existing == null || existing.isEmpty) {
          await _secureStorage.write(key: keyApiKey, value: legacy);
        }
        await prefs.remove(keyApiKey);
        if (data.containsKey('api_key')) {
          data.remove('api_key');
          await prefs.setString(keySettings, jsonEncode(data));
        }
      }
      return (await _secureStorage.read(key: keyApiKey))?.trim() ?? legacy;
    } catch (e) {
      // Keystore/Keychain unavailable: keep working with the legacy value.
      debugPrint('[AppConfig] Secure storage unavailable: $e');
      return legacy;
    }
  }

  Future<void> saveSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyBaseUrl, _baseUrl);
      final data = {
        'base_url': _baseUrl,
        'mock_fallback': _mockFallback,
        'language': _language,
        'theme': switch (_themeMode) {
          ThemeMode.light => 'Light',
          ThemeMode.dark => 'Dark',
          _ => 'Auto',
        },
        'accent_color': _accentColor,
        'nav_bar_style': _navBarStyle,
        'auto_refresh_interval': _autoRefreshInterval,
        'route_alerts': _routeAlerts,
      };
      // Keep fields owned by other stores (favorites before migration).
      final existing = prefs.getString(keySettings);
      final merged = existing != null ? jsonDecode(existing) as Map<String, dynamic> : <String, dynamic>{};
      merged
        ..addAll(data)
        ..remove('api_key');
      await prefs.setString(keySettings, jsonEncode(merged));
    } catch (e) {
      debugPrint('[AppConfig] Error saving settings: $e');
    }
    notifyListeners();
  }

  Future<void> setApiKey(String key) async {
    final trimmed = key.trim();
    if (_apiKey == trimmed) return;
    _apiKey = trimmed;
    try {
      if (trimmed.isEmpty) {
        await _secureStorage.delete(key: keyApiKey);
      } else {
        await _secureStorage.write(key: keyApiKey, value: trimmed);
        await completeOnboarding();
      }
    } catch (e) {
      debugPrint('[AppConfig] Could not store API key: $e');
    }
    notifyListeners();
  }

  void setBaseUrl(String url) {
    var clean = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty) {
      clean = RejseplanenApiClient.defaultBaseUrl;
    } else if (clean.startsWith('http://')) {
      clean = 'https://${clean.substring(7)}';
    } else if (!clean.startsWith('https://')) {
      clean = 'https://$clean';
    }
    if (_baseUrl == clean) return;
    _baseUrl = clean;
    saveSettings();
  }

  Future<void> completeOnboarding({bool useDemo = false}) async {
    if (useDemo) _mockFallback = true;
    if (_onboardingDone && !useDemo) return;
    _onboardingDone = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyOnboardingDone, true);
    if (useDemo) {
      await saveSettings();
    } else {
      notifyListeners();
    }
  }

  void setMockFallback(bool fallback) {
    _mockFallback = fallback;
    saveSettings();
  }

  void setLanguage(String lang) {
    _language = lang;
    saveSettings();
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    saveSettings();
  }

  void setAccentColor(String color) {
    _accentColor = color;
    saveSettings();
  }

  void setNavBarStyle(String style) {
    if (_navBarStyle == style) return;
    _navBarStyle = style;
    saveSettings();
  }

  void setRouteAlerts(bool enabled) {
    _routeAlerts = enabled;
    notifyListeners();
    saveSettings();
  }

  void setAutoRefreshInterval(int interval) {
    _autoRefreshInterval = interval;
    saveSettings();
  }
}
