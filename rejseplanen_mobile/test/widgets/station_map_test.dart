import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/screens/station_map_screen.dart';
import 'package:mobile/services/api_client.dart';
import 'package:mobile/state/favorites_store.dart';
import 'package:mobile/state/navigation_controller.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('map shows the demo stops around a station', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final config = AppConfig(secureStorage: const FlutterSecureStorage());
    await config.loadSettings();
    await config.completeOnboarding(useDemo: true);
    config.setLanguage('en_US');

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: config),
          ChangeNotifierProvider(create: (_) => FavoritesStore()),
          ChangeNotifierProvider(create: (_) => NavigationController()),
          Provider(create: (_) => RejseplanenApiClient(config)),
        ],
        child: MaterialApp(
          home: StationMapScreen(
            center: Station(id: '8600626', name: 'København H', lat: 55.673063, lon: 12.565562),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Stop map'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.tram_fill), findsWidgets);

    await tester.tap(find.byIcon(CupertinoIcons.tram_fill).first);
    await tester.pumpAndSettle();
    expect(find.text('Show departures'), findsOneWidget);
  });
}
