import 'package:flutter_miuix/miuix.dart';
import 'package:material_ui/material_ui.dart';

MiuixThemeData shiyinTheme(Brightness brightness, {bool bold = false}) {
  final dark = brightness == Brightness.dark;
  final base = MiuixThemeData.of(
    brightness,
    fontWeightAdjustment: bold ? 100 : 0,
  );
  return base.copyWith(
    colors: base.colors.copy(
      background: dark ? const Color(0xff121215) : const Color(0xfff4f4f8),
      surface: dark ? const Color(0xff121215) : const Color(0xfff4f4f8),
      surfaceContainer: dark ? const Color(0xff202025) : Colors.white,
      surfaceContainerHigh: dark
          ? const Color(0xff29282e)
          : const Color(0xffededf3),
      primary: dark ? const Color(0xffebadd1) : const Color(0xff743d62),
      onPrimary: dark ? const Color(0xff3b1a30) : Colors.white,
      primaryVariant: dark ? const Color(0xff3f2838) : const Color(0xfff1e0eb),
      onPrimaryVariant: dark
          ? const Color(0xffffd7ed)
          : const Color(0xff682e54),
    ),
  );
}

ThemeData shiyinPlatformTheme(Brightness brightness) {
  final theme = shiyinTheme(brightness);
  final c = theme.colors;
  final text = theme.textStyles;
  return ThemeData(
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: c.primary,
          brightness: brightness,
        ).copyWith(
          primary: c.primary,
          onPrimary: c.onPrimary,
          primaryContainer: c.primaryVariant,
          onPrimaryContainer: c.onPrimaryVariant,
          surface: c.background,
          onSurface: c.onBackground,
          onSurfaceVariant: c.onSurfaceVariantSummary,
          surfaceContainerLow: c.surfaceContainer,
          surfaceContainerHigh: c.surfaceContainerHigh,
          error: c.error,
          outlineVariant: c.dividerLine,
        ),
    scaffoldBackgroundColor: c.background,
    dividerColor: c.dividerLine,
    textTheme: TextTheme(
      headlineLarge: text.title1,
      headlineSmall: text.title3,
      titleMedium: text.headline1,
      bodyLarge: text.main,
      bodyMedium: text.body1,
      bodySmall: text.body2,
      labelLarge: text.button,
    ).apply(bodyColor: c.onBackground, displayColor: c.onBackground),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.surfaceContainerHigh,
      contentTextStyle: text.body2.copyWith(color: c.onSurfaceContainerHigh),
      shape: const MiuixSquircleBorder(cornerRadius: 14),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

class PodcastIconButton extends StatelessWidget {
  const PodcastIconButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
    this.fill,
    this.size = 48,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget child;
  final Color? fill;
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: MiuixIconButton(
      onPressed: onPressed,
      minWidth: size,
      minHeight: size,
      cornerRadius: size * 0.37,
      backgroundColor: fill,
      child: child,
    ),
  );
}
