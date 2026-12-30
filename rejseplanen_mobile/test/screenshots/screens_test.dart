// Renders the main screens with demo data to PNG files for design review.
// Not part of the normal test run: set SPOR_SCREENSHOTS=<output dir> to run.
//   SPOR_SCREENSHOTS=/tmp/shots flutter test test/screenshots
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/models/trip.dart';
import 'package:mobile/services/notification_service.dart';
import 'package:mobile/services/trip_reminders.dart';
import 'package:mobile/i18n/translations.dart';
import 'package:mobile/screens/main_navigation.dart';
import 'package:mobile/screens/settings_screen.dart';
import 'package:mobile/widgets/station_picker.dart';
import 'package:mobile/widgets/transit_badge.dart';
import 'package:mobile/widgets/trip_card.dart';
import 'package:mobile/widgets/app_map.dart';
import 'package:mobile/widgets/ios.dart';
import 'package:mobile/widgets/upcoming_reminders.dart';
import 'package:mobile/services/api_client.dart';
import 'package:mobile/state/favorites_store.dart';
import 'package:mobile/state/habits_store.dart';
import 'package:mobile/state/navigation_controller.dart';
import 'package:mobile/state/trip_alerts_store.dart';
import 'package:mobile/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Map tiles for the pictures, read from SPOR_TILES/z_x_y.png. Tiles that are
/// not there are listed in SPOR_TILES/missing.txt, to download before a second
/// run.
class _FileTiles extends TileProvider {
  final String dir;

  _FileTiles(this.dir);

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final c = coordinates;
    final f = File('$dir/${c.z}_${c.x}_${c.y}.png');
    if (f.existsSync()) return MemoryImage(f.readAsBytesSync());
    File('$dir/missing.txt').writeAsStringSync('${c.z}/${c.x}/${c.y}\n', mode: FileMode.append);
    return MemoryImage(TileProvider.transparentImage);
  }
}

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
    final tiles = Platform.environment['SPOR_TILES'];
    if (tiles != null) AppMap.tileProviderOverride = () => _FileTiles(tiles);
    addTearDown(() => AppMap.tileProviderOverride = null);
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
    final alerts = TripAlertsStore(notifications: _QuietNotifications());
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
    final navKey = GlobalKey<NavigatorState>();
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
            navigatorKey: navKey,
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
      for (var i = 0; i < 8; i++) {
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
    nav.openTrip(_kbh, _cph);
    await shot('2_results');
    nav.openBoard(_kbh);
    await shot('3_board');
    nav.select(AppTab.favorites);
    await shot('4_favorites');

    // Secondary screens.
    nav.openTrip(_kbh, _cph);
    await settle();
    await tester.tapAt(tester.getTopLeft(find.byType(TripCard).first) + const Offset(40, 30));
    await shot('5_trip_detail');
    final reminderButton = find.text(I18n.tr('trip_reminder_btn', lang)).first;
    await tester.dragUntilVisible(
      reminderButton,
      find.descendant(of: find.byType(DraggableScrollableSheet), matching: find.byType(SingleChildScrollView)).first,
      const Offset(0, -120),
    );
    await tester.drag(
      find.descendant(of: find.byType(DraggableScrollableSheet), matching: find.byType(SingleChildScrollView)).first,
      const Offset(0, -120),
    );
    await settle();
    await tester.tap(reminderButton);
    await shot('6_reminder');
    navKey.currentState!.pop();
    await settle();
    final shown = tester.widget<TripCard>(find.byType(TripCard).first);
    await tester.runAsync(
      () => alerts.setReminders(
        trip: shown.trip,
        origin: shown.origin,
        destination: shown.destination,
        prefs: const ReminderPrefs(),
        lang: lang,
      ),
    );
    unawaited(StationPickerModal.show(navKey.currentContext!, title: I18n.tr('trip_dest', lang)));
    await shot('7_picker');
    navKey.currentState!.pop();
    nav.openBoard(_kbh);
    await settle();
    await tester.tap(find.byType(TransitBadge).first);
    await shot('8_journey');
    navKey.currentState!.pop();
    unawaited(navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())));
    await shot('9_settings');
    unawaited(navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const AppearanceSettingsPage())));
    await shot('9b_appearance');
    navKey.currentState!.pop();
    unawaited(navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const ApiSettingsPage())));
    await shot('9c_api');
    navKey.currentState!.pop();
    navKey.currentState!.pop();
    nav.select(AppTab.trip);
    await settle();
    // Back from the results to the home map.
    await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
    await shot('10_upcoming');
    // Demo trips just after midnight can already count as over.
    final upcoming = find.descendant(of: find.byType(UpcomingReminders), matching: find.byType(GroupedRow));
    if (upcoming.evaluate().isNotEmpty) {
      await tester.tap(upcoming.first);
      await shot('11_reminder_set');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}

/// Records nothing and shows nothing: the screenshots only need the state.
class _QuietNotifications implements NotificationService {
  @override
  Future<void> scheduleReminders(List<PlannedReminder> reminders, {String lang = 'en_US'}) async {}

  @override
  Future<void> cancelTripReminders(TripProposal trip, {Station? origin, Station? destination}) async {}

  @override
  Future<bool> startOngoingTrip({
    required TripProposal trip,
    required Station origin,
    required Station destination,
    required String lang,
  }) async => true;

  @override
  Future<void> stopOngoingTrip() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
