import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemePreset {
  emerald('emerald', 'NutriPulse Emerald', Color(0xFF0FA968), Color(0xFFFF6B35)),
  ocean('ocean', 'Ocean Teal', Color(0xFF0D9488), Color(0xFFF59E0B)),
  plum('plum', 'Midnight Plum', Color(0xFF7C3AED), Color(0xFFF43F5E)),
  sunset('sunset', 'Sunset Citrus', Color(0xFFEA580C), Color(0xFF0D9488));

  final String key;
  final String label;
  final Color primary;
  final Color accent;
  const AppThemePreset(this.key, this.label, this.primary, this.accent);

  static AppThemePreset fromKey(String? key) =>
      AppThemePreset.values.firstWhere((e) => e.key == key, orElse: () => AppThemePreset.emerald);
}

class ThemeController extends ChangeNotifier {
  AppThemePreset _preset = AppThemePreset.emerald;
  ThemeMode _mode = ThemeMode.light;

  AppThemePreset get preset => _preset;
  ThemeMode get mode => _mode;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _preset = AppThemePreset.fromKey(prefs.getString('theme_preset'));
    final modeStr = prefs.getString('theme_mode');
    _mode = switch (modeStr) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };
    notifyListeners();
  }

  Future<void> setPreset(AppThemePreset preset) async {
    _preset = preset;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_preset', preset.key);
  }

  Future<void> setMode(ThemeMode mode) async {
    _mode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    final val = switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
      ThemeMode.light => 'light',
    };
    await prefs.setString('theme_mode', val);
  }

  ThemeData buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: _preset.primary,
      primary: _preset.primary,
      secondary: _preset.accent,
      brightness: brightness,
    );

    final scaffoldBg = isDark ? const Color(0xFF0B110F) : const Color(0xFFF2F6F4);
    final cardColor = isDark ? const Color(0xFF141D1A) : Colors.white;
    final borderColor = isDark ? const Color(0xFF23312C) : const Color(0xFFE2ECE7);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      cardTheme: CardThemeData(
        color: cardColor,
        elevation: isDark ? 0 : 0.6,
        shadowColor: _preset.primary.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: cardColor,
        surfaceTintColor: cardColor,
        elevation: 0,
        scrolledUnderElevation: 0.5,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: cardColor,
        indicatorColor: _preset.primary.withValues(alpha: 0.16),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cardColor,
        indicatorColor: _preset.primary.withValues(alpha: 0.16),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF1A2521) : const Color(0xFFF7FBF9),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderColor),
        ),
      ),
    );
  }
}
