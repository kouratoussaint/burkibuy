import 'package:material_ui/material_ui.dart';

import 'tokens.g.dart';

/// Thème B « Dynamique & Moderne » (Design System V1 validé).
/// Texte blanc sur les fonds verts pleins (demande du 25/12/2026), texte foncé sur les verts clairs.
abstract final class MmTheme {
  static ThemeData light() {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: MmColors.primary,
      onPrimary: MmColors.onPrimary,
      secondary: MmColors.ink,
      onSecondary: MmColors.surface,
      error: MmColors.error,
      onError: MmColors.ink,
      surface: MmColors.surface,
      onSurface: MmColors.ink,
      outline: MmColors.border,
    );

    final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: MmFonts.body);

    TextStyle heading(double size, FontWeight weight) =>
        TextStyle(fontFamily: MmFonts.heading, fontSize: size, fontWeight: weight, color: MmColors.ink);
    TextStyle body(double size, [FontWeight weight = FontWeight.w400, Color color = MmColors.ink]) =>
        TextStyle(fontFamily: MmFonts.body, fontSize: size, fontWeight: weight, color: color);

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(MmRadius.md),
      borderSide: const BorderSide(color: MmColors.border),
    );

    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md));
    final chipLabel = TextStyle(
      fontFamily: MmFonts.body,
      fontSize: MmFontSizes.body,
      fontWeight: FontWeight.w600,
      color: WidgetStateColor.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? MmColors.disabled
            : s.contains(WidgetState.selected)
            ? MmColors.onPrimary
            : MmColors.ink,
      ),
    );

    return base.copyWith(
      scaffoldBackgroundColor: MmColors.background,
      textTheme: TextTheme(
        displaySmall: heading(MmFontSizes.display, FontWeight.w700),
        headlineMedium: heading(MmFontSizes.h1, FontWeight.w700),
        headlineSmall: heading(MmFontSizes.h2, FontWeight.w600),
        titleLarge: heading(MmFontSizes.h3, FontWeight.w600),
        titleMedium: heading(MmFontSizes.title, FontWeight.w600),
        // Tous les styles sont définis : aucun texte ne retombe sur une police absente.
        titleSmall: heading(MmFontSizes.body, FontWeight.w600),
        bodyLarge: body(MmFontSizes.bodyLarge),
        bodyMedium: body(MmFontSizes.body),
        bodySmall: body(MmFontSizes.caption, FontWeight.w400, MmColors.inkMuted),
        labelLarge: heading(MmFontSizes.button, FontWeight.w600),
        labelMedium: body(MmFontSizes.body, FontWeight.w500),
        labelSmall: body(MmFontSizes.caption, FontWeight.w500),
      ),
      // Curseurs (éditeur) : piste inactive visible sur fond blanc.
      sliderTheme: const SliderThemeData(
        activeTrackColor: MmColors.primary,
        inactiveTrackColor: MmColors.border,
        thumbColor: MmColors.primary,
        overlayColor: Color(0x29306E35),
        valueIndicatorColor: MmColors.ink,
      ),
      dividerTheme: const DividerThemeData(color: MmColors.border, thickness: 1),
      // Filtres : une seule forme, vert plein et texte blanc pour le choix fait.
      chipTheme: ChipThemeData(
        backgroundColor: MmColors.tile,
        selectedColor: MmColors.primary,
        showCheckmark: false,
        side: WidgetStateBorderSide.resolveWith(
          (s) => BorderSide(color: s.contains(WidgetState.selected) ? MmColors.primary : MmColors.border),
        ),
        shape: const StadiumBorder(),
        labelStyle: chipLabel,
        secondaryLabelStyle: chipLabel,
      ),
      // Boutons : même arrondi que [MmButton].
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: buttonShape)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: buttonShape)),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: buttonShape)),
      appBarTheme: const AppBarTheme(
        backgroundColor: MmColors.background,
        foregroundColor: MmColors.ink,
        elevation: 0,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: MmColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: MmSpace.s4, vertical: MmSpace.s4),
        hintStyle: body(MmFontSizes.body, FontWeight.w400, MmColors.disabled),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(borderSide: const BorderSide(color: MmColors.primary, width: 1.5)),
        errorBorder: inputBorder.copyWith(borderSide: const BorderSide(color: MmColors.error)),
        focusedErrorBorder: inputBorder.copyWith(borderSide: const BorderSide(color: MmColors.error, width: 1.5)),
        errorStyle: body(MmFontSizes.caption, FontWeight.w500, MmColors.error),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? MmColors.primary : MmColors.surface,
        ),
        checkColor: const WidgetStatePropertyAll(MmColors.onPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.sm)),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
      ),
    );
  }
}
