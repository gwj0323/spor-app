import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

/// iOS-style system colours (labels, fills, grouped backgrounds), resolved
/// for the current brightness. Read with `IosColors.of(context)`.
///
/// Values follow Apple's semantic UIKit colours so the app sits next to
/// system apps without looking like a themed Material app.
@immutable
class IosColors extends ThemeExtension<IosColors> {
  /// Screen background behind grouped content (systemGroupedBackground).
  final Color groupedBackground;

  /// Cards and list sections on top of [groupedBackground].
  final Color secondaryGroupedBackground;

  /// Elements nested inside a card (tertiarySystemGroupedBackground).
  final Color tertiaryGroupedBackground;
  final Color label;
  final Color secondaryLabel;
  final Color tertiaryLabel;

  /// Hairline between rows.
  final Color separator;

  /// Fill for small controls: chips, search fields, round buttons.
  final Color fill;

  /// Darker fill for pressed or selected small controls.
  final Color fillStrong;

  const IosColors({
    required this.groupedBackground,
    required this.secondaryGroupedBackground,
    required this.tertiaryGroupedBackground,
    required this.label,
    required this.secondaryLabel,
    required this.tertiaryLabel,
    required this.separator,
    required this.fill,
    required this.fillStrong,
  });

  static const light = IosColors(
    groupedBackground: Color(0xFFF2F2F7),
    secondaryGroupedBackground: Color(0xFFFFFFFF),
    tertiaryGroupedBackground: Color(0xFFF2F2F7),
    label: Color(0xFF000000),
    secondaryLabel: Color(0x993C3C43),
    tertiaryLabel: Color(0x4D3C3C43),
    separator: Color(0x4A3C3C43),
    fill: Color(0x1F767680),
    fillStrong: Color(0x33787880),
  );

  static const dark = IosColors(
    groupedBackground: Color(0xFF000000),
    secondaryGroupedBackground: Color(0xFF1C1C1E),
    tertiaryGroupedBackground: Color(0xFF2C2C2E),
    label: Color(0xFFFFFFFF),
    secondaryLabel: Color(0x99EBEBF5),
    tertiaryLabel: Color(0x4DEBEBF5),
    separator: Color(0x99545458),
    fill: Color(0x3D767680),
    fillStrong: Color(0x5C787880),
  );

  static IosColors of(BuildContext context) =>
      Theme.of(context).extension<IosColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? IosColors.dark : IosColors.light);

  @override
  IosColors copyWith() => this;

  @override
  IosColors lerp(IosColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return IosColors(
      groupedBackground: l(groupedBackground, other.groupedBackground),
      secondaryGroupedBackground: l(secondaryGroupedBackground, other.secondaryGroupedBackground),
      tertiaryGroupedBackground: l(tertiaryGroupedBackground, other.tertiaryGroupedBackground),
      label: l(label, other.label),
      secondaryLabel: l(secondaryLabel, other.secondaryLabel),
      tertiaryLabel: l(tertiaryLabel, other.tertiaryLabel),
      separator: l(separator, other.separator),
      fill: l(fill, other.fill),
      fillStrong: l(fillStrong, other.fillStrong),
    );
  }
}

/// App theme modelled on iOS: neutral grouped backgrounds, one tint colour,
/// the iOS type scale, hairline separators and no ripples or tonal washes.
class AppTheme {
  /// Corner radius for cards and grouped sections.
  static const double cardRadius = 22;

  /// Sheets rise quickly and settle softly, like iOS sheets.
  static const AnimationStyle sheetAnimation = AnimationStyle(
    duration: Duration(milliseconds: 420),
    reverseDuration: Duration(milliseconds: 260),
    curve: Curves.easeOutQuart,
  );

  /// The tint is used only for interactive elements and the selected tab.
  static ThemeData build(Color accent, Brightness brightness, {String? fontFamily, List<String>? fontFamilyFallback}) {
    final dark = brightness == Brightness.dark;
    final ios = dark ? IosColors.dark : IosColors.light;
    // Like iOS system colours, the tint gets a little lighter in dark mode.
    final tint = dark ? Color.lerp(accent, Colors.white, 0.18)! : accent;
    final tintSoft = Color.alphaBlend(tint.withValues(alpha: dark ? 0.24 : 0.12), ios.secondaryGroupedBackground);

    final scheme = ColorScheme(
      brightness: brightness,
      primary: tint,
      onPrimary: Colors.white,
      primaryContainer: tintSoft,
      onPrimaryContainer: tint,
      secondary: ios.secondaryLabel,
      onSecondary: ios.secondaryGroupedBackground,
      secondaryContainer: Color.alphaBlend(ios.fill, ios.secondaryGroupedBackground),
      onSecondaryContainer: ios.label,
      tertiary: ios.secondaryLabel,
      onTertiary: ios.secondaryGroupedBackground,
      tertiaryContainer: Color.alphaBlend(ios.fill, ios.secondaryGroupedBackground),
      onTertiaryContainer: ios.label,
      error: dark ? const Color(0xFFFF453A) : const Color(0xFFD70015),
      onError: Colors.white,
      errorContainer: dark ? const Color(0xFF3A1A1A) : const Color(0xFFFDECEC),
      onErrorContainer: dark ? const Color(0xFFFF8A80) : const Color(0xFFB00010),
      surface: ios.groupedBackground,
      onSurface: ios.label,
      onSurfaceVariant: ios.secondaryLabel,
      surfaceContainerLowest: ios.secondaryGroupedBackground,
      surfaceContainerLow: ios.secondaryGroupedBackground,
      surfaceContainer: ios.secondaryGroupedBackground,
      surfaceContainerHigh: ios.secondaryGroupedBackground,
      surfaceContainerHighest: Color.alphaBlend(ios.fill, ios.secondaryGroupedBackground),
      outline: ios.tertiaryLabel,
      outlineVariant: ios.separator,
      inverseSurface: dark ? const Color(0xFFF2F2F7) : const Color(0xFF1C1C1E),
      onInverseSurface: dark ? Colors.black : Colors.white,
      inversePrimary: tint,
      shadow: Colors.black,
      scrim: Colors.black,
      surfaceTint: Colors.transparent,
    );

    // iOS text styles (Large Title 34 … Caption 2 11), slightly tighter
    // tracking at large sizes as SF Pro does.
    TextStyle s(double size, FontWeight w, {double tracking = 0, Color? color}) => TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      fontSize: size,
      fontWeight: w,
      letterSpacing: tracking,
      color: color ?? ios.label,
      height: 1.25,
    );
    final textTheme = TextTheme(
      displayLarge: s(34, FontWeight.w700, tracking: 0.4),
      displayMedium: s(28, FontWeight.w700, tracking: 0.3),
      displaySmall: s(22, FontWeight.w700),
      headlineLarge: s(34, FontWeight.w700, tracking: 0.4),
      headlineMedium: s(28, FontWeight.w700, tracking: 0.3),
      headlineSmall: s(22, FontWeight.w700),
      titleLarge: s(20, FontWeight.w600),
      titleMedium: s(17, FontWeight.w600, tracking: -0.4),
      titleSmall: s(15, FontWeight.w600, tracking: -0.2),
      bodyLarge: s(17, FontWeight.w400, tracking: -0.4),
      bodyMedium: s(15, FontWeight.w400, tracking: -0.2),
      bodySmall: s(13, FontWeight.w400, color: ios.secondaryLabel),
      labelLarge: s(15, FontWeight.w600, tracking: -0.2),
      labelMedium: s(13, FontWeight.w500),
      labelSmall: s(11, FontWeight.w500, tracking: 0.1),
    );

    final rounded12 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      colorScheme: scheme,
      textTheme: textTheme,
      extensions: [ios],
      scaffoldBackgroundColor: ios.groupedBackground,
      canvasColor: ios.groupedBackground,
      // iOS highlights on press instead of drawing ripples.
      splashFactory: NoSplash.splashFactory,
      highlightColor: ios.fill,
      hoverColor: Colors.transparent,
      dividerColor: ios.separator,
      iconTheme: IconThemeData(color: tint, size: 22),
      cupertinoOverrideTheme: CupertinoThemeData(primaryColor: tint, brightness: brightness),
      // iOS back chevron instead of the Material arrow.
      actionIconTheme: ActionIconThemeData(backButtonIconBuilder: (_) => const Icon(CupertinoIcons.back, size: 26)),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: ios.groupedBackground,
        surfaceTintColor: Colors.transparent,
        foregroundColor: ios.label,
        iconTheme: IconThemeData(color: tint),
        actionsIconTheme: IconThemeData(color: tint),
        titleTextStyle: textTheme.titleMedium,
      ),
      cardTheme: CardThemeData(
        color: ios.secondaryGroupedBackground,
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cardRadius)),
        clipBehavior: Clip.antiAlias,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: ios.secondaryLabel,
        titleTextStyle: textTheme.bodyLarge,
        subtitleTextStyle: textTheme.bodySmall,
        minLeadingWidth: 24,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      ),
      dividerTheme: DividerThemeData(color: ios.separator, thickness: 0.5, space: 0.5),
      chipTheme: ChipThemeData(
        backgroundColor: ios.fill,
        selectedColor: tintSoft,
        disabledColor: ios.fill,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        labelStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500, fontSize: 14),
        secondaryLabelStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500, fontSize: 14, color: tint),
        iconTheme: IconThemeData(color: ios.secondaryLabel, size: 16),
        checkmarkColor: tint,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        showCheckmark: false,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: WidgetStatePropertyAll(BorderSide(color: ios.separator, width: 0.5)),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? ios.secondaryGroupedBackground : ios.fill,
          ),
          foregroundColor: WidgetStatePropertyAll(ios.label),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge?.copyWith(fontSize: 13)),
          visualDensity: VisualDensity.compact,
        ),
        selectedIcon: const SizedBox.shrink(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        // iOS "gray" button: tinted text on a light fill, no outline.
        style: OutlinedButton.styleFrom(
          backgroundColor: ios.fill,
          foregroundColor: tint,
          side: BorderSide.none,
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: tint,
          textStyle: textTheme.bodyLarge?.copyWith(color: null),
          shape: rounded12,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: tint,
        foregroundColor: Colors.white,
        elevation: 2,
        shape: const StadiumBorder(),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ios.fill,
        hintStyle: textTheme.bodyLarge?.copyWith(color: ios.secondaryLabel),
        prefixIconColor: ios.secondaryLabel,
        suffixIconColor: ios.secondaryLabel,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: ios.groupedBackground,
        modalBackgroundColor: ios.groupedBackground,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: ios.tertiaryLabel,
        dragHandleSize: const Size(36, 5),
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: ios.secondaryGroupedBackground,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        titleTextStyle: textTheme.titleMedium,
        contentTextStyle: textTheme.bodyMedium,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: scheme.onInverseSurface),
        actionTextColor: dark ? accent : Color.lerp(accent, Colors.white, 0.45),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 0,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? const Color(0xFF34C759) : ios.fillStrong,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: ios.secondaryLabel, linearTrackColor: ios.fill),
      tabBarTheme: TabBarThemeData(
        labelColor: ios.label,
        unselectedLabelColor: ios.secondaryLabel,
        indicatorColor: tint,
        dividerColor: Colors.transparent,
        labelStyle: textTheme.labelLarge,
        unselectedLabelStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: ios.secondaryGroupedBackground,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? tint : ios.secondaryLabel, size: 24),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => textTheme.labelSmall?.copyWith(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: s.contains(WidgetState.selected) ? tint : ios.secondaryLabel,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: ios.secondaryGroupedBackground,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: textTheme.bodyLarge,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
