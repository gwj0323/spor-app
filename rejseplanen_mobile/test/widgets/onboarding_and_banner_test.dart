import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/screens/onboarding_screen.dart';
import 'package:mobile/services/api_client.dart';
import 'package:mobile/state/navigation_controller.dart';
import 'package:mobile/widgets/data_status_banner.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppConfig> _config() async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final config = AppConfig(secureStorage: const FlutterSecureStorage());
  await config.loadSettings();
  config.setLanguage('en_US');
  return config;
}

Widget _wrap(AppConfig config, Widget child, {http.Client? httpClient}) => MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: config),
        ChangeNotifierProvider(create: (_) => NavigationController()),
        Provider(create: (_) => RejseplanenApiClient(config, httpClient: httpClient)),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  testWidgets('onboarding: continue with demo data', (tester) async {
    final config = await _config();
    expect(config.needsOnboarding, isTrue);
    await tester.pumpWidget(_wrap(config, const OnboardingScreen()));
    await tester.tap(find.text('Continue with demo data'));
    await tester.pumpAndSettle();
    expect(config.needsOnboarding, isFalse);
    expect(config.mockFallback, isTrue);
  });

  testWidgets('onboarding: a rejected key is not saved', (tester) async {
    final config = await _config();
    final client = MockClient((_) async => http.Response('{"errorCode":"API_AUTH","errorText":"no"}', 401));
    await tester.pumpWidget(_wrap(config, const OnboardingScreen(), httpClient: client));
    await tester.enterText(find.byType(TextField), 'wrong-key');
    await tester.tap(find.text('Check and use this key'));
    await tester.pumpAndSettle();
    expect(config.hasApiKey, isFalse);
    expect(config.needsOnboarding, isTrue);
    expect(find.textContaining('Could not connect'), findsOneWidget);
  });

  testWidgets('banner: demo data is labelled, failures offer retry', (tester) async {
    final config = await _config();
    await tester.pumpWidget(_wrap(config, const DataStatusBanner(source: DataSource.demo)));
    expect(find.byType(DataStatusBanner), findsOneWidget);
    expect(find.byType(Text), findsWidgets);

    var retried = 0;
    await tester.pumpWidget(_wrap(
      config,
      DataStatusBanner(
        source: DataSource.live,
        failure: const ApiFailure(ApiFailureKind.network),
        onRetry: () => retried++,
      ),
    ));
    await tester.tap(find.byType(TextButton).first);
    expect(retried, 1);
  });
}
