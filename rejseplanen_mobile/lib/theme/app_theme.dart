import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Neutral colour roles the shared widgets use (backgrounds, labels,
/// separators, fills). [AppTheme] fills them from the Material scheme; read
/// with `IosColors.of(context)`.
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

/// Material 3 theme for Android: a tonal colour scheme from one seed colour,
/// the Material type scale (body 16 sp, titles 22 sp), 56 dp list rows, 40 dp
/// buttons and ripples. [IosColors] is kept as a set of neutral roles that the
/// shared widgets read, now taken from the Material scheme.
class AppTheme {
  /// Corner radius for cards and grouped sections (Material "large" shape).
  static const double cardRadius = 16;

  /// Minimum height of a one-line list row.
  static const double rowHeight = 56;

  /// Sheets rise with Material's emphasized deceleration.
  static const AnimationStyle sheetAnimation = AnimationStyle(
    duration: Duration(milliseconds: 400),
    reverseDuration: Duration(milliseconds: 200),
    curve: Easing.emphasizedDecelerate,
  );

  static ThemeData build(Color accent, Brightness brightness, {String? fontFamily, List<String>? fontFamilyFallback}) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
    );
    // Surfaces are cool neutral greys in both modes, to sit well next to the
    // map. Keep the chosen colour itself for buttons and the selected tab, as
    // the seed alone would wash a bright red out into a muted one.
    // A red seed would otherwise tint every background pink.
    final cs = dark
        ? scheme.copyWith(
            surface: const Color(0xFF161E26),
            surfaceContainerLowest: const Color(0xFF0E141A),
            surfaceContainerLow: const Color(0xFF161E26),
            surfaceContainer: const Color(0xFF1E2831),
            surfaceContainerHigh: const Color(0xFF25303A),
            surfaceContainerHighest: const Color(0xFF2E3A45),
            onSurface: const Color(0xFFE8EDF1),
            onSurfaceVariant: const Color(0xFFA5B1BC),
            outline: const Color(0xFF73808C),
            outlineVariant: const Color(0xFF2F3B46),
          )
        : scheme.copyWith(
            primary: accent,
            onPrimary: Colors.white,
            surface: const Color(0xFFFFFFFF),
            surfaceContainerLowest: const Color(0xFFFFFFFF),
            surfaceContainerLow: const Color(0xFFFFFFFF),
            surfaceContainer: const Color(0xFFEDF1F4),
            surfaceContainerHigh: const Color(0xFFE6EBEF),
            surfaceContainerHighest: const Color(0xFFDFE5EA),
            onSurface: const Color(0xFF17212B),
            onSurfaceVariant: const Color(0xFF566472),
            outline: const Color(0xFF8896A3),
            outlineVariant: const Color(0xFFE1E6EA),
          );

    // Light mode: white cards on a clearly darker page, so sections stand
    // apart. Dark mode: lighter cards on the dark page.
    final page = dark ? cs.surfaceContainerLowest : cs.surfaceContainer;
    final roles = IosColors(
      groupedBackground: page,
      secondaryGroupedBackground: cs.surface,
      tertiaryGroupedBackground: cs.surfaceContainerHighest,
      label: cs.onSurface,
      secondaryLabel: cs.onSurfaceVariant,
      tertiaryLabel: cs.outline,
      separator: cs.outlineVariant,
      fill: cs.surfaceContainerHighest,
      fillStrong: cs.outlineVariant,
    );

    final base = Typography.material2021(platform: TargetPlatform.android, colorScheme: cs);
    // With the sizes filled in, as component themes below use these styles
    // directly and would otherwise fall back to 14 sp.
    final textTheme = Typography.englishLike2021
        .merge(dark ? base.white : base.black)
        .apply(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFamilyFallback,
          bodyColor: cs.onSurface,
          displayColor: cs.onSurface,
        );
    // No extra letter spacing: station names read better set tight.
    final tt = textTheme.copyWith(
      bodyLarge: textTheme.bodyLarge?.copyWith(letterSpacing: 0),
      bodyMedium: textTheme.bodyMedium?.copyWith(letterSpacing: 0),
      bodySmall: textTheme.bodySmall?.copyWith(letterSpacing: 0, color: cs.onSurfaceVariant),
      titleMedium: textTheme.titleMedium?.copyWith(letterSpacing: 0),
      titleSmall: textTheme.titleSmall?.copyWith(letterSpacing: 0),
      labelLarge: textTheme.labelLarge?.copyWith(letterSpacing: 0),
      labelMedium: textTheme.labelMedium?.copyWith(letterSpacing: 0),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      colorScheme: cs,
      textTheme: tt,
      extensions: [roles],
      scaffoldBackgroundColor: page,
      canvasColor: page,
      dividerColor: cs.outlineVariant,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 3,
        backgroundColor: page,
        foregroundColor: cs.onSurface,
        toolbarHeight: 64,
        titleTextStyle: tt.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: roles.secondaryGroupedBackground,
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: dark ? BorderSide.none : BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: cs.onSurfaceVariant,
        titleTextStyle: tt.bodyLarge,
        subtitleTextStyle: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        minTileHeight: rowHeight,
      ),
      dividerTheme: DividerThemeData(color: cs.outlineVariant, thickness: 1, space: 1),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 40))),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surfaceContainerLow,
        modalBackgroundColor: cs.surfaceContainerLow,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cs.surfaceContainerHighest,
        hintStyle: tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
      ),
      chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: cs.surfaceContainerHighest,
          selectedForegroundColor: cs.onSurface,
          foregroundColor: cs.onSurfaceVariant,
          side: BorderSide(color: cs.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cs.surface,
        elevation: 0,
        indicatorColor: cs.surfaceContainerHighest,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? cs.onSurface : cs.onSurfaceVariant),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => tt.labelMedium?.copyWith(
            color: s.contains(WidgetState.selected) ? cs.onSurface : cs.onSurfaceVariant,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(textStyle: tt.bodyLarge),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          // Android's own transition, with predictive back.
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
