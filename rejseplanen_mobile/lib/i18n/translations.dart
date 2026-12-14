import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import 'strings_da_dk.dart';
import 'strings_en_us.dart';
import 'strings_zh_cn.dart';

class I18n {
  static const Map<String, Map<String, String>> _translations = {"zh_CN": zhCN, "en_US": enUS, "da_DK": daDK};

  /// Only subscribe to language changes while building; Provider asserts
  /// when listening from event handlers (e.g. a snack bar text in onPressed).
  static bool _canListen(BuildContext context) {
    var ok = true;
    assert(() {
      ok = context is! Element || (context.owner?.debugBuilding ?? false);
      return true;
    }());
    return ok;
  }

  static String t(BuildContext context, String key, [Map<String, String>? params]) {
    final lang = Provider.of<AppConfig>(context, listen: _canListen(context)).effectiveLanguage;
    String str = _translations[lang]?[key] ?? _translations['en_US']?[key] ?? _translations['zh_CN']?[key] ?? key;
    if (params != null) {
      params.forEach((k, v) {
        str = str.replaceAll('{$k}', v);
      });
    }
    return str;
  }

  static String tr(String key, String lang, [Map<String, String>? params]) {
    String resolved = lang;
    if (resolved == 'system') {
      try {
        final locale = WidgetsBinding.instance.platformDispatcher.locale;
        final code = locale.languageCode.toLowerCase();
        if (code == 'zh') {
          resolved = 'zh_CN';
        } else if (code == 'da') {
          resolved = 'da_DK';
        } else {
          resolved = 'en_US';
        }
      } catch (_) {
        resolved = 'en_US';
      }
    }
    String str = _translations[resolved]?[key] ?? _translations['en_US']?[key] ?? _translations['zh_CN']?[key] ?? key;
    if (params != null) {
      params.forEach((k, v) {
        str = str.replaceAll('{$k}', v);
      });
    }
    return str;
  }
}
