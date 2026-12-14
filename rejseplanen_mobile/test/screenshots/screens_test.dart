// Renders the main screens with demo data to PNG files for design review.
// Not part of the normal test run: set SPOR_SCREENSHOTS=<output dir> to run.
//   SPOR_SCREENSHOTS=/tmp/shots flutter test test/screenshots
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/screens/main_navigation.dart';
import 'package:mobile/services/api_client.dart';
import 'package:mobile/state/favorites_store.dart';
import 'package:mobile/state/habits_store.dart';
import 'package:mobile/state/navigation_controller.dart';
import 'package:mobile/state/trip_alerts_store.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _outDir = Platform.environment['SPOR_SCREENSHOTS'];

Future<void> _font(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    final f = File(p);
    if (f.existsSync()) loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '/tmp/flutter';
  final pub = Platform.environment['PUB_CACHE'] ?? '${Platform.environment['HOME']}/.pub-cache';
  const inter = '/usr/share/fonts/opentype/inter';
  await _font('Inter', [
    '$inter/Inter-Regular.otf',
    '$inter/Inter-Medium.otf',
    '$inter/Inter-SemiBold.otf',
    '$inter/Inter-Bold.otf',
  ]);
  await _font('CJK', ['/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc']);
  await _font('MaterialIcons', ['$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  await _font('CupertinoIcons', ['$pub/hosted/pub.dev/cupertino_icons-2.0.0/assets/CupertinoIcons.ttf']);
  await _font('packages/cupertino_icons/CupertinoIcons', [
    '$pub/hosted/pub.dev/cupertino_icons-2.0.0/assets/CupertinoIcons.ttf',
  ]);
}

final _kbh = Station(id: '8600626', name: 'København H', lat: 55.673063, lon: 12.565562);
final _nrp = Station(id: '8600646', name: 'Nørreport St.', lat: 55.683, lon: 12.571);
final _cph = Station(id: '8600858', name: 'CPH Lufthavn', lat: 55.63, lon: 12.65);
final _aar = Station(id: '8600053', name: 'Aarhus H', lat: 56.15, lon: 10.2);

void main() {
  testWidgets('screens', (tester) async {
    if (_outDir == null) return;
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    await tester.runAsync(_loadFonts);
    final lang = Platform.environment['SPOR_LANG'] ?? 'zh_CN';
    final dark = Platform.environment['SPOR_DARK'] == '1';

    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final config = AppConfig(secureStorage: const FlutterSecureStorage());
    await tester.runAsync(config.loadSettings);
    config.setLanguage(lang);
    final favorites = FavoritesStore();
    final habits = HabitsStore();
    final alerts = TripAlertsStore();
    await tester.runAsync(() async {
      await favorites.load();
      await habits.load();
    });
    for (final s in [_kbh, _nrp, _cph, _aar]) {
      favorites.addFavoriteStation(s);
    }
    favorites.addFavoriteTrip(_kbh, _nrp);
    favorites.addFavoriteTrip(_kbh, _cph);
    habits.recordRouteSearch(_nrp, _kbh);
    habits.recordRouteSearch(_nrp, _kbh);
    favorites.setHome(_nrp);
    final nav = NavigationController();

    const size = Size(393, 852);
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 59 * 2, bottom: 34 * 2);
    tester.view.viewPadding = const FakeViewPadding(top: 59 * 2, bottom: 34 * 2);
    addTearDown(tester.view.reset);

    final boundary = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: config),
          ChangeNotifierProvider.value(value: favorites),
          ChangeNotifierProvider.value(value: habits),
          ChangeNotifierProvider.value(value: alerts),
          ChangeNotifierProvider.value(value: nav),
          Provider(create: (_) => RejseplanenApiClient(config)),
        ],
        child: RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(
              config.customAccentColor,
              dark ? Brightness.dark : Brightness.light,
              fontFamily: 'Inter',
              fontFamilyFallback: const ['CJK'],
            ),
            home: const MainNavigation(),
          ),
        ),
      ),
    );

    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> shot(String name) async {
      await settle();
      await tester.runAsync(() async {
        final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await ro.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory(_outDir!).createSync(recursive: true);
        File('$_outDir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    await shot('1_trip');
    nav.openTrip(_kbh, _aar);
    await shot('2_results');
    nav.openBoard(_kbh);
    await shot('3_board');
    nav.select(AppTab.favorites);
    await shot('4_favorites');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
