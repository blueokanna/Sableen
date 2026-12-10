import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum Glass { solid, blur, liquid, aero }

enum Palette { dynamic, monet, amoled }

const hans = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
const hant = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant');

Locale chineseLocale(Locale? locale) {
  if (locale?.languageCode != 'zh') return hans;
  if (locale?.scriptCode != null) {
    return locale!.scriptCode == 'Hant' ? hant : hans;
  }
  return {'TW', 'HK', 'MO'}.contains(locale?.countryCode) ? hant : hans;
}

extension ChineseText on BuildContext {
  String zh(String simplified, String traditional) =>
      Localizations.localeOf(this).scriptCode == 'Hant'
      ? traditional
      : simplified;
}

abstract final class TheaterMotion {
  static const enter = Easing.emphasizedDecelerate;
  static const exit = Easing.emphasizedAccelerate;

  static Duration duration(
    BuildContext context, [
    Duration normal = Durations.medium2,
  ]) => MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;

  static AnimationStyle panel(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Durations.medium4,
          reverseDuration: Durations.short4,
          curve: enter,
          reverseCurve: exit,
        );

  static ChipAnimationStyle chip(BuildContext context) => ChipAnimationStyle(
    selectAnimation: AnimationStyle(
      duration: duration(context, Durations.short4),
      reverseDuration: duration(context, Durations.short3),
    ),
  );
}

/// Slides arriving content while keeping its subtree mounted.
class MotionIn extends StatelessWidget {
  const MotionIn({super.key, required this.from, required this.child});

  final Offset from;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = TheaterMotion.duration(context);
    return TweenAnimationBuilder<Offset>(
      tween: Tween(
        begin: duration == Duration.zero ? Offset.zero : from,
        end: Offset.zero,
      ),
      duration: duration,
      curve: TheaterMotion.enter,
      child: child,
      builder: (_, offset, child) => Transform.translate(
        offset: duration == Duration.zero ? Offset.zero : offset,
        child: child,
      ),
    );
  }
}

ButtonStyle glassIconStyle(
  BuildContext context, {
  Color? background,
  Color? foreground,
}) {
  final colors = Theme.of(context).colorScheme;
  return IconButton.styleFrom(
    backgroundColor:
        background ?? colors.surfaceContainerHigh.withValues(alpha: .84),
    foregroundColor: foreground ?? colors.onSurface,
    minimumSize: const Size(42, 42),
    maximumSize: const Size(42, 42),
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.compact,
    shape: const CircleBorder(),
  );
}

Widget playerActionButton(
  BuildContext context, {
  required Widget icon,
  String? tooltip,
  VoidCallback? onPressed,
  bool selected = false,
  Color? background,
  Color? foreground,
}) => IconButton(
  tooltip: tooltip,
  onPressed: onPressed,
  isSelected: selected,
  iconSize: 20,
  icon: icon,
  style: glassIconStyle(
    context,
    background: background,
    foreground: foreground,
  ),
);

void selectionFeedback() {
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    unawaited(HapticFeedback.selectionClick());
  }
}

ThemeData theaterTheme(
  Brightness brightness,
  ColorScheme? system,
  Palette mode,
) {
  final generated = ColorScheme.fromSeed(
    seedColor: system?.primary ?? const Color(0xffa74055),
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.expressive,
  );
  var scheme = mode == Palette.dynamic ? system ?? generated : generated;
  if (mode == Palette.amoled && brightness == Brightness.dark) {
    scheme = scheme.copyWith(
      surface: Colors.black,
      surfaceContainerLowest: Colors.black,
    );
  }
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    fontFamily: 'GoogleSans',
    fontFamilyFallback: const ['HarmonyOSSans'],
    visualDensity: VisualDensity.standard,
    splashFactory: InkSparkle.splashFactory,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: platform == TargetPlatform.android
              ? const PredictiveBackPageTransitionsBuilder()
              : const FadeForwardsPageTransitionsBuilder(),
      },
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        shape: rounded,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      variant: StyleVariant.material3Expressive,
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: rounded,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: const IconButtonThemeData(
      variant: StyleVariant.material3Expressive,
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.primary,
        side: BorderSide(color: scheme.outline),
        minimumSize: const Size(64, 48),
        shape: rounded,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        shape: rounded,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(rounded),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outline)),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.onSecondaryContainer
              : scheme.onSurface,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.secondaryContainer
              : scheme.surfaceContainerLow,
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ),
    // ignore: deprecated_member_use
    sliderTheme: const SliderThemeData(year2023: false),
    // ignore: deprecated_member_use
    progressIndicatorTheme: const ProgressIndicatorThemeData(year2023: false),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .45)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      shape: rounded,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      minVerticalPadding: 10,
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: scheme.outlineVariant),
      backgroundColor: scheme.surfaceContainer,
      selectedColor: scheme.secondaryContainer,
      secondarySelectedColor: scheme.secondaryContainer,
      labelStyle: TextStyle(
        color: scheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: TextStyle(
        color: scheme.onSecondaryContainer,
        fontWeight: FontWeight.w700,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      elevation: 0,
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.secondaryContainer,
      indicatorShape: const StadiumBorder(),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: TextStyle(color: scheme.onInverseSurface),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      backgroundColor: scheme.surfaceContainerHigh,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      showDragHandle: true,
    ),
    searchBarTheme: SearchBarThemeData(
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
    ),
  );
}
