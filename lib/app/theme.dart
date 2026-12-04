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
  double get medium => 16;
  double get large => 24;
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
  Color get ok => const Color(0xff16a34a);
  Color get warn => const Color(0xfff59e0b);
  Color get bad => const Color(0xffdc2626);
  @override
  AppColors copyWith() => this;
  @override
  AppColors lerp(AppColors? other, double t) => this;
}

Color accentOf(Object? value) {
  final hex =
      (value ??
              const String.fromEnvironment(
                'ACCENT_COLOR',
                defaultValue: '#4F46E5',
              ))
          .toString()
          .replaceFirst('#', '');
  return Color(0xff000000 | (int.tryParse(hex, radix: 16) ?? 0x4f46e5));
}

ThemeData appTheme(Color seed, Brightness brightness) {
  final cs = ColorScheme.fromSeed(seedColor: seed, brightness: brightness)
      .copyWith(
        primary: brightness == Brightness.light
            ? seed
            : Color.lerp(seed, Colors.white, .42),
        secondary: Color.lerp(seed, const Color(0xff22d3ee), .55),
        surface: brightness == Brightness.light
            ? Colors.white
            : const Color(0xff1b2235),
        outlineVariant: brightness == Brightness.light
            ? const Color(0xffe6e8f0)
            : const Color(0xff353e54),
      );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Inter',
    colorScheme: cs,
    brightness: brightness,
    scaffoldBackgroundColor: brightness == Brightness.light
        ? const Color(0xfff5f6fa)
        : const Color(0xff101523),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 21,
        fontWeight: FontWeight.w800,
        color: cs.onSurface,
      ),
    ),
    extensions: const [AppSpacing(), AppRadius(), AppColors(), AppMotion()],
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cs.surface,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: cs.outlineVariant),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      backgroundColor: cs.surface,
      selectedColor: cs.primary,
      secondaryLabelStyle: TextStyle(color: cs.onPrimary),
      showCheckmark: false,
      side: BorderSide(color: cs.outlineVariant),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: cs.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}
