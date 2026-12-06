import 'package:material_ui/material_ui.dart';

import 'preferences.dart';

/// Shared color roles for the island and the separate Launcher process.
class OmsTheme {
  const OmsTheme(this.colors);

  final IslandColors colors;
  static const controlRadius = BorderRadius.all(Radius.circular(9));
  static const cardRadius = BorderRadius.all(Radius.circular(12));
  static const controlShape = RoundedRectangleBorder(
    borderRadius: controlRadius,
  );
  static const compactInsets = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 9,
  );

  Color get line => colors.text.withValues(alpha: .14);
  Color get card =>
      Color.alphaBlend(colors.panel.withValues(alpha: .82), colors.background);
  Color get field =>
      Color.alphaBlend(colors.text.withValues(alpha: .065), colors.background);
  Color get selected =>
      Color.alphaBlend(colors.accent.withValues(alpha: .15), card);
  Color get disabled => colors.text.withValues(alpha: .38);

  Color get onAccent =>
      colors.accent.computeLuminance() > .179 ? Colors.black : Colors.white;

  TextStyle readout({Color? color, double size = 12}) => TextStyle(
    fontFamily: 'Segoe UI',
    fontSize: size,
    fontWeight: FontWeight.w600,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: color ?? colors.text,
  );

  WidgetStateProperty<Color?> overlay(Color foreground) =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return Colors.transparent;
        if (states.contains(WidgetState.pressed)) {
          return foreground.withValues(alpha: .17);
        }
        if (states.contains(WidgetState.focused)) {
          return foreground.withValues(alpha: .13);
        }
        return states.contains(WidgetState.hovered)
            ? foreground.withValues(alpha: .08)
            : null;
      });

  ButtonStyle choice(bool checked) => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(32, 34)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 11)),
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? field
          : checked
          ? selected
          : card,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? disabled
          : checked
          ? colors.accent
          : colors.text,
    ),
    side: WidgetStateProperty.resolveWith(
      (states) => BorderSide(
        color: checked || states.contains(WidgetState.focused)
            ? colors.accent.withValues(alpha: checked ? .48 : .8)
            : line,
      ),
    ),
  );

  ThemeData build() {
    final brightness = ThemeData.estimateBrightnessForColor(colors.background);
    final base = ThemeData(brightness: brightness, fontFamily: 'Segoe UI');
    final scheme = base.colorScheme.copyWith(
      primary: colors.accent,
      onPrimary: onAccent,
      primaryContainer: selected,
      onPrimaryContainer: colors.text,
      secondary: colors.accent,
      onSecondary: onAccent,
      secondaryContainer: selected,
      onSecondaryContainer: colors.text,
      surface: colors.background,
      surfaceContainer: card,
      surfaceContainerLow: field,
      surfaceContainerHigh: colors.panel,
      onSurface: colors.text,
      onSurfaceVariant: colors.muted,
      outline: colors.muted,
      outlineVariant: line,
      surfaceTint: Colors.transparent,
    );
    final outline = OutlineInputBorder(
      borderRadius: controlRadius,
      borderSide: BorderSide(color: line),
    );
    final textButton = TextButton.styleFrom(
      foregroundColor: colors.accent,
      disabledForegroundColor: disabled,
      shape: controlShape,
      minimumSize: const Size(32, 34),
      textStyle: const TextStyle(
        fontFamily: 'Segoe UI',
        fontWeight: FontWeight.w600,
      ),
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      cardColor: card,
      dividerColor: line,
      hoverColor: colors.text.withValues(alpha: .08),
      focusColor: colors.accent.withValues(alpha: .13),
      highlightColor: colors.accent.withValues(alpha: .17),
      disabledColor: disabled,
      textTheme: base.textTheme.apply(
        bodyColor: colors.text,
        displayColor: colors.text,
      ),
      textButtonTheme: TextButtonThemeData(
        style: textButton.copyWith(overlayColor: overlay(colors.accent)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: onAccent,
          disabledForegroundColor: disabled,
          disabledBackgroundColor: field,
          shape: controlShape,
          minimumSize: const Size(44, 34),
        ).copyWith(overlayColor: overlay(onAccent)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: textButton.copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) => BorderSide(
              color: states.contains(WidgetState.focused)
                  ? colors.accent
                  : line,
            ),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colors.muted,
          disabledForegroundColor: disabled,
          shape: controlShape,
        ).copyWith(overlayColor: overlay(colors.text)),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: field,
        isDense: true,
        contentPadding: compactInsets,
        hintStyle: TextStyle(color: colors.muted),
        border: outline,
        enabledBorder: outline,
        focusedBorder: outline.copyWith(
          borderSide: BorderSide(color: colors.accent),
        ),
        disabledBorder: outline.copyWith(
          borderSide: BorderSide(color: line.withValues(alpha: .07)),
        ),
        errorBorder: outline.copyWith(
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: outline.copyWith(
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.accent,
        selectionColor: colors.accent.withValues(alpha: .28),
        selectionHandleColor: colors.accent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: card,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: cardRadius,
          side: BorderSide(color: line),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.panel,
          border: Border.all(color: line),
          borderRadius: controlRadius,
        ),
        textStyle: TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 12,
          color: colors.text,
        ),
      ),
    );
  }
}
