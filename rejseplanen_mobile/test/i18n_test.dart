import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/i18n/strings_da_dk.dart';
import 'package:mobile/i18n/strings_en_us.dart';
import 'package:mobile/i18n/strings_zh_cn.dart';
import 'package:mobile/i18n/translations.dart';

Set<String> _placeholders(String s) => RegExp(r'\{(\w+)\}').allMatches(s).map((m) => m.group(1)!).toSet();

void main() {
  const langs = {'zh_CN': zhCN, 'en_US': enUS, 'da_DK': daDK};

  test('every language has the same keys', () {
    for (final entry in langs.entries) {
      expect(entry.value.keys.toSet(), enUS.keys.toSet(), reason: entry.key);
    }
  });

  test('placeholders match across languages', () {
    for (final key in enUS.keys) {
      final expected = _placeholders(enUS[key]!);
      for (final entry in langs.entries) {
        expect(_placeholders(entry.value[key]!), expected, reason: '${entry.key}.$key');
      }
    }
  });

  test('tr falls back to English and fills parameters', () {
    expect(I18n.tr('app_title', 'xx_XX'), 'Spor');
    expect(I18n.tr('cache_banner', 'en_US', {'time': '10:00', 'reason': 'x'}), contains('10:00'));
  });
}
