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
  double get large => 22;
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
  const AppColors();
  Color get ok => zoomTeal;
  Color get warn => zoomAmber;
  Color get bad => zoomCoral;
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
const zoomHeading = 'Space Grotesk';

Color accentOf(Object? value) {
  final hex = (value ?? '').toString().replaceFirst('#', '');
  final parsed = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
  if (parsed == null || parsed == 0x8c7bff) return zoomViolet;
  final color = HSLColor.fromColor(Color(0xff000000 | parsed));
  if (color.hue < 238 || color.hue > 281 || color.saturation < .35) {
    return zoomViolet;
  }
  return color.withLightness(.74).withSaturation(.95).toColor();
}

ThemeData appTheme(Color seed, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final fill = dark ? const Color(0xff0f1428) : Colors.white;
  final primary = dark
      ? seed
      : HSLColor.fromColor(
          seed,
        ).withLightness(.47).withSaturation(.67).toColor();
  final text = dark ? zoomText : const Color(0xff151834);
  final muted = dark ? zoomMuted : const Color(0xff535b7a);
  final border = dark ? zoomOutline : const Color(0xffd4d9ed);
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
    scaffoldBackgroundColor: dark ? zoomInk : const Color(0xfff5f5fd),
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
    extensions: const [AppSpacing(), AppRadius(), AppColors(), AppMotion()],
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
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
  );
}
