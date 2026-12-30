import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/config/app_config.dart';

void main() {
  test('the version on the About page is the one that is built', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line, 'version: ${AppConfig.appVersion}+${AppConfig.appBuildNumber}');
  });
}
