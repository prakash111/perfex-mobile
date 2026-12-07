import 'package:flutter/material.dart';

@immutable
class AppSpacing extends ThemeExtension<AppSpacing> {
  const AppSpacing();
  double get xs => 4;
  double get sm => 8;
  double get md => 12;
  double get lg => 16;
  double get xl => 24;
  @override
  AppSpacing copyWith() => this;
  @override
  AppSpacing lerp(AppSpacing? other, double t) => this;
}

@immutable
class AppRadius extends ThemeExtension<AppRadius> {
  const AppRadius();
  double get small => 12;
  double get medium => 18;
  double get large => 24;
  double get kpi => 20;
  double get hero => 38;
  double get pill => 99;
  @override
  AppRadius copyWith() => this;
  @override
  AppRadius lerp(AppRadius? other, double t) => this;
}

@immutable
class AppMotion extends ThemeExtension<AppMotion> {
  const AppMotion();
  Duration get fast => const Duration(milliseconds: 150);
  Duration get normal => const Duration(milliseconds: 250);
  Duration get slow => const Duration(milliseconds: 400);
  Curve get curve => Curves.easeOutCubic;
  @override
  AppMotion copyWith() => this;
  @override
  AppMotion lerp(AppMotion? other, double t) => this;
}

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({this.dark = true});
  final bool dark;
  Color get teal => dark ? zoomTeal : const Color(0xff0e9fb3);
  Color get amber => dark ? zoomAmber : const Color(0xffe89a1e);
  Color get coral => dark ? zoomCoral : const Color(0xffe5484d);
  Color get dock => dark ? const Color(0xff1D2548) : Colors.white;
  Color get dockBorder =>
      dark ? const Color(0xff323C70) : const Color(0xffCFC8F2);
  Color get navMuted =>
      dark ? const Color(0xffB0B7D6) : const Color(0xff555C80);
  Color get ok => teal;
  Color get warn => amber;
  Color get bad => coral;
  @override
  AppColors copyWith() => this;
  @override
  AppColors lerp(AppColors? other, double t) => this;
}

const zoomInk = Color(0xff0a0d1c);
const zoomSurface = Color(0xff141a33);
const zoomOutline = Color(0xff262e54);
const zoomText = Color(0xfff2f3fa);
const zoomMuted = Color(0xffa3aacb);
const zoomViolet = Color(0xff8c7bff);
const zoomTeal = Color(0xff22c3d6);
const zoomAmber = Color(0xffffb347);
const zoomCoral = Color(0xffff8a8a);
const zoomLightBg = Color(0xfff4f2ff);
const zoomLightRings = Color(0xffd3cdf5);
const zoomLightPrimary = Color(0xff6a55f0);
const zoomTransition = Cubic(.2, .8, .2, 1);
const zoomHeading = 'Space Grotesk';

Color accentOf(Object? value) {
  final hex = (value ?? '').toString().replaceFirst('#', '');
  final parsed = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
  if (parsed == null) return zoomViolet;
  final color = HSLColor.fromColor(Color(0xff000000 | parsed));
  return color.withLightness(color.lightness.clamp(.67, .85)).toColor();
}

ThemeData appTheme(Color seed, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final fill = dark ? const Color(0xff0f1428) : Colors.white;
  final primary = dark
      ? seed
      : seed == zoomViolet
      ? zoomLightPrimary
      : HSLColor.fromColor(seed).withLightness(.45).toColor();
  final text = dark ? zoomText : const Color(0xff12142b);
  final muted = dark ? zoomMuted : const Color(0xff555c80);
  final border = dark ? zoomOutline : const Color(0xffdad5f6);
  final base = ThemeData(
    brightness: brightness,
    useMaterial3: true,
    fontFamily: 'Inter',
  );
  final colors = ColorScheme.fromSeed(seedColor: seed, brightness: brightness)
      .copyWith(
        primary: primary,
        onPrimary: dark ? zoomInk : Colors.white,
        primaryContainer: dark
            ? const Color(0xff28234d)
            : const Color(0xffede7ff),
        onPrimaryContainer: dark ? zoomText : const Color(0xff34267c),
        secondary: primary,
        onSecondary: dark ? zoomInk : Colors.white,
        surface: dark ? zoomSurface : Colors.white,
        surfaceContainer: dark
            ? const Color(0xff191f3e)
            : const Color(0xffeff0fb),
        onSurface: text,
        onSurfaceVariant: muted,
        outline: border,
        outlineVariant: border,
        error: dark ? zoomCoral : const Color(0xffa9283f),
        onError: dark ? zoomInk : Colors.white,
      );
  const buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(18)),
  );
  OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
  return base.copyWith(
    colorScheme: colors,
    scaffoldBackgroundColor: dark ? zoomInk : zoomLightBg,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: text,
      titleTextStyle: TextStyle(
        fontFamily: zoomHeading,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: text,
      ),
    ),
    textTheme: base.textTheme.copyWith(
      titleLarge: TextStyle(
        fontFamily: zoomHeading,
        fontWeight: FontWeight.w700,
        fontSize: 24,
        color: text,
      ),
      titleMedium: TextStyle(
        fontFamily: zoomHeading,
        fontWeight: FontWeight.w700,
        fontSize: 17,
        color: text,
      ),
      titleSmall: TextStyle(
        fontFamily: zoomHeading,
        fontWeight: FontWeight.w700,
        fontSize: 15,
        color: text,
      ),
      headlineSmall: TextStyle(
        fontFamily: zoomHeading,
        fontWeight: FontWeight.w700,
        fontSize: 28,
        color: text,
      ),
      headlineMedium: TextStyle(
        fontFamily: zoomHeading,
        fontWeight: FontWeight.w700,
        fontSize: 32,
        color: text,
      ),
      displaySmall: TextStyle(
        fontFamily: zoomHeading,
        fontWeight: FontWeight.w700,
        fontSize: 40,
        color: text,
      ),
    ),
    extensions: [
      const AppSpacing(),
      const AppRadius(),
      AppColors(dark: dark),
      const AppMotion(),
    ],
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: fill,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      labelStyle: TextStyle(color: muted),
      hintStyle: TextStyle(color: muted),
      border: inputBorder(border),
      enabledBorder: inputBorder(border),
      focusedBorder: inputBorder(primary, 1.6),
      errorBorder: inputBorder(colors.error),
      focusedErrorBorder: inputBorder(colors.error, 1.6),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      backgroundColor: colors.surface,
      selectedColor: primary,
      secondaryLabelStyle: TextStyle(color: colors.onPrimary),
      showCheckmark: false,
      side: BorderSide(color: border),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 52),
        shape: buttonShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 52),
        shape: buttonShape,
        side: BorderSide(color: border),
      ),
    ),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(minimumSize: WidgetStatePropertyAll(Size.square(44))),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: border),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.primary;
          return colors.surface;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.onPrimary;
          return colors.onSurface;
        }),
        side: WidgetStatePropertyAll(BorderSide(color: border)),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
        ),
        iconColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.onPrimary;
          return colors.onSurfaceVariant;
        }),
      ),
    ),
  );
}
