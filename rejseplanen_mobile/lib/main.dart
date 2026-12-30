import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'services/background_refresh.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'config/app_config.dart';
import 'theme/app_theme.dart';
import 'screens/main_navigation.dart';
import 'screens/onboarding_screen.dart';
import 'services/api/response_cache.dart';
import 'services/api_client.dart';
import 'services/notification_service.dart';
import 'services/smart/delay_history.dart';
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
  final tripAlerts = TripAlertsStore(onNextCheck: BackgroundRefresh.scheduleTripCheck);
  await config.loadSettings();
  await Future.wait([favorites.load(), habits.load(), DelayHistory.shared.load()]);
  await NotificationService().init(lang: config.effectiveLanguage);
  await tripAlerts.load(lang: config.effectiveLanguage);
  final launchTap = await NotificationService().launchTap();
  if (launchTap != null) NotificationService().tapped.value = launchTap;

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
        Provider<RejseplanenApiClient>(
          create: (_) => RejseplanenApiClient(config, cache: FileResponseCache(), delays: DelayHistory.shared),
        ),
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
      builder: (ColorScheme? lightDynamic, ColorScheme? _) {
        // Only the tint follows the wallpaper (Material You) or the chosen
        // accent; backgrounds stay neutral like iOS system apps.
        final accent = config.isSystemAccentColor && lightDynamic != null
            ? lightDynamic.primary
            : config.customAccentColor;

        return MaterialApp(
          title: 'Spor',
          debugShowCheckedModeBanner: false,
          themeMode: config.themeMode,
          theme: AppTheme.build(accent, Brightness.light),
          darkTheme: AppTheme.build(accent, Brightness.dark),
          home: config.needsOnboarding ? const OnboardingScreen() : const MainNavigation(),
        );
      },
    );
  }
}
