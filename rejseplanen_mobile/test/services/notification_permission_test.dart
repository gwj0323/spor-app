import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a refusal does not bring the system dialog back', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final asked = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('dexterous.com/flutter/local_notifications'), (call) async {
      if (call.method == 'initialize') return true;
      if (call.method == 'requestNotificationsPermission') asked.add('plugin');
      return call.method.startsWith('request') || call.method == 'areNotificationsEnabled' ? false : null;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/permissions/methods'), (call) async {
      if (call.method == 'requestPermissions') asked.add('handler');
      if (call.method == 'checkPermissionStatus') return 0;
      return call.method == 'requestPermissions' ? {17: 0} : null;
    });

    expect(await NotificationService().requestPermission(), isFalse);
    expect(asked, hasLength(1));
    expect(await NotificationService().areNotificationsBlocked(), isTrue);
  });
}
