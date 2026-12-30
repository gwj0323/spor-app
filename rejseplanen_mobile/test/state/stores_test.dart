import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/config/app_config.dart';
import 'package:mobile/models/station.dart';
import 'package:mobile/state/favorites_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _a = Station(id: '1', name: 'A');
final _c = Station(id: '3', name: 'C');

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('AppConfig', () {
    test('moves a plain-text API key into secure storage', () async {
      SharedPreferences.setMockInitialValues({
        AppConfig.keySettings: jsonEncode({'api_key': 'secret-1', 'language': 'da_DK'}),
      });
      const storage = FlutterSecureStorage();
      final config = AppConfig(secureStorage: storage);
      await config.loadSettings();

      expect(config.apiKey, 'secret-1');
      expect(config.language, 'da_DK');
      expect(await storage.read(key: AppConfig.keyApiKey), 'secret-1');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConfig.keySettings), isNot(contains('secret-1')));
      expect(prefs.getString(AppConfig.keyApiKey), isNull);
    });

    test('new users need onboarding, existing users do not', () async {
      SharedPreferences.setMockInitialValues({});
      final fresh = AppConfig(secureStorage: const FlutterSecureStorage());
      await fresh.loadSettings();
      expect(fresh.needsOnboarding, isTrue);
      await fresh.completeOnboarding(useDemo: true);
      expect(fresh.needsOnboarding, isFalse);

      SharedPreferences.setMockInitialValues({
        AppConfig.keySettings: jsonEncode({'language': 'en_US'}),
      });
      final existing = AppConfig(secureStorage: const FlutterSecureStorage());
      await existing.loadSettings();
      expect(existing.needsOnboarding, isFalse);
    });

    test('saving settings never writes the key in plain text', () async {
      SharedPreferences.setMockInitialValues({});
      final config = AppConfig(secureStorage: const FlutterSecureStorage());
      await config.loadSettings();
      await config.setApiKey('secret-2');
      config.setLanguage('zh_CN');
      await config.saveSettings();
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys()) {
        expect('${prefs.get(k)}', isNot(contains('secret-2')), reason: k);
      }
    });
  });

  group('FavoritesStore', () {
    test('migrates favorites from the legacy settings blob', () async {
      SharedPreferences.setMockInitialValues({
        AppConfig.keySettings: jsonEncode({
          'favorite_stations': [
            {'id': '8600626', 'name': 'København H'},
          ],
          'favorite_trips': [
            {
              'origin': {'id': '1', 'name': 'A'},
              'dest': {'id': '3', 'name': 'C'},
            },
          ],
        }),
      });
      final store = FavoritesStore();
      await store.load();
      expect(store.isFavoriteStation('8600626'), isTrue);
      expect(store.favoriteTrips, hasLength(1));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(FavoritesStore.storageKey), isNotNull);
    });

    test('recent stations are unique, newest first', () async {
      SharedPreferences.setMockInitialValues({});
      final store = FavoritesStore();
      await store.load();
      store.addRecentStation(_a);
      store.addRecentStation(_c);
      store.addRecentStation(_a);
      expect(store.recentStations.map((s) => s.name), ['A', 'C']);
      store.removeRecentStation('A');
      expect(store.recentStations.map((s) => s.name), ['C']);
    });

    test('home and work are saved and restored', () async {
      SharedPreferences.setMockInitialValues({});
      final store = FavoritesStore();
      await store.load();
      expect(store.home, isNull);
      store.setHome(_a);
      store.setWork(_c);
      await Future<void>.delayed(Duration.zero);
      final reloaded = FavoritesStore();
      await reloaded.load();
      expect(reloaded.home?.name, 'A');
      expect(reloaded.work?.name, 'C');
      reloaded.setHome(null);
      expect(reloaded.toJson().containsKey('home'), isFalse);
    });
  });
}
