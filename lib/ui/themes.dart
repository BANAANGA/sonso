import 'package:material_ui/material_ui.dart';

import 'prism/prism_shapes.dart';

/// Built-in looks for the app.
enum AppThemeId {
  standard,
  sonosToday,
  sonosS2,
  sonosClassic,
  spotify,
  orbit,
  nerd,
  winamp,
  prism,
  nerd2,
}

class AppThemeInfo {
  const AppThemeInfo({
    required this.name,
    required this.description,
    required this.swatch,
    this.darkOnly = false,
    this.darkByDefault = false,
  });
  final String name;
  final String description;

  /// Background, card and accent colours for the picker preview.
  final List<Color> swatch;

  /// Ignores the light/dark setting.
  final bool darkOnly;

  /// Dark when the setting is System; Light still makes it light.
  final bool darkByDefault;
}

const themeInfo = <AppThemeId, AppThemeInfo>{
  AppThemeId.standard: AppThemeInfo(
    name: 'Sonso',
    description: 'The default green theme',
    swatch: [Color(0xFFF6FBF7), Color(0xFFFFFFFF), Color(0xFF2E7D6B)],
  ),
  AppThemeId.sonosToday: AppThemeInfo(
    name: 'Modern',
    description: 'Warm neutrals and pill-shaped buttons',
    swatch: [Color(0xFFF3EFE8), Color(0xFFFFFFFF), Color(0xFF1A1A1A)],
  ),
  AppThemeId.sonosS2: AppThemeInfo(
    name: 'S2',
    description: 'High-contrast black and white',
    swatch: [Color(0xFF000000), Color(0xFF1C1C1C), Color(0xFFFFFFFF)],
    darkOnly: true,
  ),
  AppThemeId.sonosClassic: AppThemeInfo(
    name: 'Classic',
    description: 'Grey with amber accents and square corners',
    swatch: [Color(0xFF2B2B2B), Color(0xFF3A3A3A), Color(0xFFF2A33A)],
  ),
  AppThemeId.spotify: AppThemeInfo(
    name: 'Sonsify',
    description: 'Near-black with green',
    swatch: [Color(0xFF121212), Color(0xFF1F1F1F), Color(0xFF1ED760)],
    darkOnly: true,
  ),
  AppThemeId.orbit: AppThemeInfo(
    name: 'Orbit',
    description: 'Rooms as orbs: drag music onto them',
    swatch: [Color(0xFF0E0E0E), Color(0xFF1C1C1C), Color(0xFFE6E6E6)],
    darkOnly: true,
  ),
  AppThemeId.nerd: AppThemeInfo(
    name: 'Nerd',
    description: 'Terminal look with live network stats',
    swatch: [Color(0xFF000000), Color(0xFF0B140D), Color(0xFF39FF7A)],
    darkOnly: true,
  ),
  AppThemeId.winamp: AppThemeInfo(
    name: 'Winamp',
    description: 'Metal windows, green LEDs and a spectrum',
    swatch: [Color(0xFF232330), Color(0xFF3A3C4C), Color(0xFF00E000)],
    darkOnly: true,
  ),
  AppThemeId.prism: AppThemeInfo(
    name: 'Prism',
    description: 'Colourful triangles in the colours of the album',
    swatch: [Color(0xFF14101C), Color(0xFFFFB020), Color(0xFFFF3D7F)],
    darkOnly: true,
  ),
  AppThemeId.nerd2: AppThemeInfo(
    name: 'Nerd v2',
    description: 'Modern dashboard with live network details',
    swatch: [Color(0xFF0B0E14), Color(0xFF141924), Color(0xFF7C8CFF)],
    darkByDefault: true,
  ),
};

/// The light/dark mode theme [id] uses when the user picked [mode].
ThemeMode effectiveThemeMode(AppThemeId id, ThemeMode mode) {
  final info = themeInfo[id]!;
  if (info.darkOnly) return ThemeMode.dark;
  if (info.darkByDefault && mode == ThemeMode.system) return ThemeMode.dark;
  return mode;
}

/// Colours the user picked in Settings; they win over the theme's own.
class _Overrides {
  const _Overrides(this.accent, this.background);
  final int? accent;
  final int? background;
}

_Overrides _overrides = const _Overrides(null, null);

ThemeData buildTheme(
  AppThemeId id,
  Brightness brightness, {
  int? accent,
  int? background,
}) {
  _overrides = _Overrides(accent, background);
  final dark = brightness == Brightness.dark;
  return switch (id) {
    AppThemeId.standard => _standard(brightness),
    AppThemeId.sonosToday =>
      dark
          ? _custom(
              brightness: Brightness.dark,
              background: const Color(0xFF0F0F0F),
              card: const Color(0xFF1C1B19),
              accent: const Color(0xFFF3EFE8),
              onAccent: const Color(0xFF111111),
              text: const Color(0xFFF3EFE8),
              mutedText: const Color(0xFFA39E96),
              radius: 22,
              pills: true,
            )
          : _custom(
              brightness: Brightness.light,
              background: const Color(0xFFF3EFE8),
              card: const Color(0xFFFFFFFF),
              accent: const Color(0xFF1A1A1A),
              onAccent: const Color(0xFFFFFFFF),
              text: const Color(0xFF1A1A1A),
              mutedText: const Color(0xFF6E6860),
              radius: 22,
              pills: true,
            ),
    AppThemeId.sonosS2 => _custom(
      brightness: Brightness.dark,
      background: const Color(0xFF000000),
      card: const Color(0xFF1C1C1C),
      accent: const Color(0xFFFFFFFF),
      onAccent: const Color(0xFF000000),
      text: const Color(0xFFFFFFFF),
      mutedText: const Color(0xFF9A9A9A),
      radius: 10,
      pills: false,
    ),
    AppThemeId.sonosClassic =>
      dark
          ? _custom(
              brightness: Brightness.dark,
              background: const Color(0xFF2B2B2B),
              card: const Color(0xFF3A3A3A),
              accent: const Color(0xFFF2A33A),
              onAccent: const Color(0xFF1E1E1E),
              text: const Color(0xFFEDEDED),
              mutedText: const Color(0xFFB0B0B0),
              radius: 4,
              pills: false,
              appBar: const Color(0xFF1E1E1E),
            )
          : _custom(
              brightness: Brightness.light,
              background: const Color(0xFFE6E6E6),
              card: const Color(0xFFFFFFFF),
              accent: const Color(0xFFE08A12),
              onAccent: const Color(0xFFFFFFFF),
              text: const Color(0xFF2B2B2B),
              mutedText: const Color(0xFF6B6B6B),
              radius: 4,
              pills: false,
              appBar: const Color(0xFF2B2B2B),
              onAppBar: const Color(0xFFF2F2F2),
            ),
    AppThemeId.spotify => _custom(
      brightness: Brightness.dark,
      background: const Color(0xFF121212),
      card: const Color(0xFF1F1F1F),
      accent: const Color(0xFF1ED760),
      onAccent: const Color(0xFF000000),
      text: const Color(0xFFFFFFFF),
      mutedText: const Color(0xFFB3B3B3),
      radius: 8,
      pills: true,
    ),
    AppThemeId.orbit => _custom(
      brightness: Brightness.dark,
      background: const Color(0xFF0E0E0E),
      card: const Color(0xFF1C1C1C),
      accent: const Color(0xFFE6E6E6),
      onAccent: const Color(0xFF0E0E0E),
      text: const Color(0xFFF2F2F2),
      mutedText: const Color(0xFF9E9E9E),
      radius: 24,
      pills: true,
    ),
    AppThemeId.winamp => _custom(
      brightness: Brightness.dark,
      background: const Color(0xFF232330),
      card: const Color(0xFF3A3C4C),
      accent: const Color(0xFF00E000),
      onAccent: const Color(0xFF000000),
      text: const Color(0xFFE8E8F0),
      mutedText: const Color(0xFF9A9CB0),
      radius: 0,
      pills: false,
    ),
    AppThemeId.prism => prismShapes(
      _custom(
        brightness: Brightness.dark,
        background: const Color(0xFF14101C),
        card: const Color(0xFF231C30),
        accent: const Color(0xFFFF4D8D),
        onAccent: const Color(0xFF14101C),
        text: const Color(0xFFFFFFFF),
        mutedText: const Color(0xFFB9B0C8),
        radius: 4,
        pills: false,
      ),
    ),
    AppThemeId.nerd2 =>
      dark
          ? _custom(
              brightness: Brightness.dark,
              background: const Color(0xFF0B0E14),
              card: const Color(0xFF131824),
              accent: const Color(0xFF7C8CFF),
              onAccent: const Color(0xFF0B0E14),
              text: const Color(0xFFE6E9F2),
              mutedText: const Color(0xFF8B93A7),
              radius: 16,
              pills: true,
              tertiary: const Color(0xFF4FD1C5),
            )
          : _custom(
              brightness: Brightness.light,
              background: const Color(0xFFF4F6FB),
              card: const Color(0xFFFFFFFF),
              accent: const Color(0xFF4A5BE0),
              onAccent: const Color(0xFFFFFFFF),
              text: const Color(0xFF111522),
              mutedText: const Color(0xFF5F6779),
              radius: 16,
              pills: true,
              tertiary: const Color(0xFF13968A),
            ),
    AppThemeId.nerd => _custom(
      brightness: Brightness.dark,
      background: const Color(0xFF000000),
      card: const Color(0xFF0B140D),
      accent: const Color(0xFF39FF7A),
      onAccent: const Color(0xFF000000),
      text: const Color(0xFFD7FFE3),
      mutedText: const Color(0xFF5E9A72),
      radius: 0,
      pills: false,
    ),
  };
}

ThemeData _standard(Brightness brightness) {
  final bg = _overrides.background;
  final dark = bg == null ? brightness == Brightness.dark : _isDark(bg);
  final theme = ThemeData(
    colorSchemeSeed: Color(_overrides.accent ?? 0xFF2E7D6B),
    brightness: dark ? Brightness.dark : Brightness.light,
  );
  if (bg == null) return theme;
  final color = Color(bg);
  return theme.copyWith(
    scaffoldBackgroundColor: color,
    canvasColor: color,
    appBarTheme: theme.appBarTheme.copyWith(
      backgroundColor: color,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: theme.cardTheme.copyWith(
      color: Color.lerp(color, dark ? Colors.white : Colors.black, 0.07),
    ),
  );
}

bool _isDark(int argb) => Color(argb).computeLuminance() < 0.4;

ThemeData _custom({
  required Brightness brightness,
  required Color background,
  required Color card,
  required Color accent,
  required Color onAccent,
  required Color text,
  required Color mutedText,
  required double radius,
  required bool pills,
  Color? appBar,
  Color? onAppBar,
  Color? tertiary,
}) {
  final o = _overrides;
  if (o.accent != null) {
    accent = Color(o.accent!);
    onAccent = accent.computeLuminance() > 0.45
        ? const Color(0xFF111111)
        : const Color(0xFFFFFFFF);
  }
  if (o.background != null) {
    background = Color(o.background!);
    final dark = _isDark(o.background!);
    brightness = dark ? Brightness.dark : Brightness.light;
    text = dark ? const Color(0xFFF2F2F2) : const Color(0xFF1A1A1A);
    mutedText = dark ? const Color(0xFF9E9E9E) : const Color(0xFF6B6B6B);
    card = Color.lerp(background, dark ? Colors.white : Colors.black, 0.07)!;
    appBar = null;
    onAppBar = null;
  }
  final base = ColorScheme.fromSeed(seedColor: accent, brightness: brightness);
  final scheme = base.copyWith(
    primary: accent,
    onPrimary: onAccent,
    secondary: accent,
    onSecondary: onAccent,
    tertiary: tertiary ?? base.tertiary,
    surface: background,
    onSurface: text,
    onSurfaceVariant: mutedText,
    surfaceContainerLowest: background,
    surfaceContainerLow: card,
    surfaceContainer: card,
    surfaceContainerHigh: Color.lerp(card, text, 0.06),
    surfaceContainerHighest: Color.lerp(card, text, 0.1),
    secondaryContainer: Color.lerp(card, accent, 0.25),
    onSecondaryContainer: text,
    outline: mutedText,
    outlineVariant: Color.lerp(card, text, 0.15),
  );
  final buttonShape = pills
      ? const StadiumBorder()
      : RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

  return ThemeData(
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: background,
    canvasColor: background,
    appBarTheme: AppBarTheme(
      backgroundColor: appBar ?? background,
      foregroundColor: onAppBar ?? text,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: onAccent,
        shape: buttonShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: text,
        shape: buttonShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: text, shape: buttonShape),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      thumbColor: accent,
      inactiveTrackColor: Color.lerp(card, text, 0.2),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? onAccent : mutedText,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? accent
            : Color.lerp(card, text, 0.15),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: onAppBar ?? text,
      unselectedLabelColor: mutedText,
      indicatorColor: accent,
    ),
    dividerTheme: DividerThemeData(color: Color.lerp(card, text, 0.12)),
  );
}
