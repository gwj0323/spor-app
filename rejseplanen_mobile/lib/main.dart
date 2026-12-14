import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'services/background_refresh.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'config/app_config.dart';
import 'screens/main_navigation.dart';
import 'screens/onboarding_screen.dart';
import 'services/api/response_cache.dart';
import 'services/api_client.dart';
import 'services/notification_service.dart';
import 'state/favorites_store.dart';
import 'state/habits_store.dart';
import 'state/navigation_controller.dart';
import 'state/trip_alerts_store.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
  final config = AppConfig();
  final favorites = FavoritesStore();
  final habits = HabitsStore();
  final tripAlerts = TripAlertsStore();
  await config.loadSettings();
  await Future.wait([favorites.load(), habits.load()]);
  await NotificationService().init(lang: config.effectiveLanguage);
  await tripAlerts.load(lang: config.effectiveLanguage);

  // Widget refresh and saved-route alerts run in the background. Without an
  // API key there is nothing real to show, so nothing is scheduled.
  if (config.hasApiKey) unawaited(BackgroundRefresh.schedule());

  // Keep the Android notification channel names in the app language.
  config.addListener(() => NotificationService().updateLanguage(config.effectiveLanguage));

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: config),
        ChangeNotifierProvider.value(value: favorites),
        ChangeNotifierProvider.value(value: habits),
        ChangeNotifierProvider.value(value: tripAlerts),
        ChangeNotifierProvider(create: (_) => NavigationController()),
        Provider<RejseplanenApiClient>(create: (_) => RejseplanenApiClient(config, cache: FileResponseCache())),
      ],
      child: const SporApp(),
    ),
  );
}

class SporApp extends StatelessWidget {
  const SporApp({super.key});

  @override
  Widget build(BuildContext context) {
    final config = Provider.of<AppConfig>(context);

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        ColorScheme lightColorScheme;
        ColorScheme darkColorScheme;

        if (config.isSystemAccentColor && lightDynamic != null && darkDynamic != null) {
          // Follow Material You system wallpaper dynamic color
          lightColorScheme = lightDynamic;
          darkColorScheme = darkDynamic;
        } else {
          // Custom accent color or fallback Danish red
          final seed = config.customAccentColor;
          lightColorScheme = ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.light);
          darkColorScheme = ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark);
        }

        return MaterialApp(
          title: 'Spor',
          debugShowCheckedModeBanner: false,
          themeMode: config.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: lightColorScheme,
            scaffoldBackgroundColor: const Color(0xFFF8FAFC),
            cardTheme: const CardThemeData(color: Colors.white, elevation: 1),
            appBarTheme: AppBarTheme(
              centerTitle: false,
              elevation: 0,
              scrolledUnderElevation: 2,
              backgroundColor: lightColorScheme.surface,
              foregroundColor: lightColorScheme.onSurface,
            ),
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
                TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              },
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: darkColorScheme,
            cardTheme: const CardThemeData(elevation: 1),
            appBarTheme: AppBarTheme(
              centerTitle: false,
              elevation: 0,
              scrolledUnderElevation: 2,
              backgroundColor: darkColorScheme.surface,
              foregroundColor: darkColorScheme.onSurface,
            ),
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
                TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              },
            ),
          ),
          home: config.needsOnboarding ? const OnboardingScreen() : const MainNavigation(),
        );
      },
    );
  }
}
