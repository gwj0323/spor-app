import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/services/notification_service.dart';

void main() {
  test('notifications use a drawable silhouette, not the launcher icon', () {
    const res = 'android/app/src/main/res';
    expect(File('$res/drawable/${NotificationService.androidIcon}.xml').existsSync(), isTrue);

    final source = File('lib/services/notification_service.dart').readAsStringSync();
    expect(source, isNot(contains('@mipmap/')));
  });
}
