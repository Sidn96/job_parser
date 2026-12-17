import 'package:flutter/material.dart';

/// All colours come from here: a Material 3 scheme generated from one seed,
/// whose role pairs (`primary`/`onPrimary`, …) meet WCAG AA contrast.
/// `web/skeleton.css` mirrors the background/surface tones.
abstract final class AppTheme {
  /// Same blue as the toolbar badge (`badgeColor` in the worker).
  static const Color seed = Color(0xFF1565C0);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme =
        ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: 'Roboto',
      visualDensity: VisualDensity.compact,
      cardTheme: CardTheme(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      snackBarTheme:
          const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}

/// Background and foreground for a score chip.
class ScoreColors {
  const ScoreColors(this.background, this.foreground);

  /// Strong colour at or above the user's badge [threshold], softer at half
  /// of it, neutral below.
  factory ScoreColors.of(ColorScheme scheme, double score, int threshold) {
    if (score >= threshold) {
      return ScoreColors(scheme.primary, scheme.onPrimary);
    }
    if (score >= threshold / 2) {
      return ScoreColors(
          scheme.secondaryContainer, scheme.onSecondaryContainer);
    }
    return ScoreColors(scheme.surfaceContainerHighest, scheme.onSurfaceVariant);
  }

  final Color background;
  final Color foreground;
}

/// Spacing scale.
abstract final class Gaps {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;

  /// Content width of the options page when opened in a full tab.
  static const double maxContentWidth = 720;
}
