import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemePreset {
  mensura('mensura', 'Mensura Minimal', Color(0xFF171717), Color(0xFF525252)),
  emerald('emerald', 'Health Fuel Emerald', Color(0xFF0FA968), Color(0xFFFF6B35)),
  ocean('ocean', 'Ocean Teal', Color(0xFF0D9488), Color(0xFFF59E0B)),
  plum('plum', 'Midnight Plum', Color(0xFF7C3AED), Color(0xFFF43F5E)),
  sunset('sunset', 'Sunset Citrus', Color(0xFFEA580C), Color(0xFF0D9488));

  final String key;
  final String label;
  final Color primary;
  final Color accent;
  const AppThemePreset(this.key, this.label, this.primary, this.accent);

  static AppThemePreset fromKey(String? key) =>
      AppThemePreset.values.firstWhere(
        (e) => e.key == key,
        orElse: () => AppThemePreset.mensura,
      );
}

/// Design tokens aligned with the Mensura AI Calorie Tracking Figma system.
abstract final class MensuraTokens {
  static const Color bgLight = Color(0xFFFFFFFF);
  static const Color bgDark = Color(0xFF0C0C0C);

  static const Color cardLight = Color(0xFFFFFFFF);
  static const Color cardDark = Color(0xFF161616);

  static const Color surfaceMutedLight = Color(0xFFF6F6F6);
  static const Color surfaceMutedDark = Color(0xFF202020);

  static const Color borderLight = Color(0xFFEBEBEB);
  static const Color borderStrongLight = Color(0xFFE0E0E0);
  static const Color borderDashedLight = Color(0xFFE4E4E4);

  static const Color borderDark = Color(0xFF292929);
  static const Color borderStrongDark = Color(0xFF363636);

  static const Color inkDarker = Color(0xFF121212);
  static const Color inkDark = Color(0xFF262626);
  static const Color inkBody = Color(0xFF333333);
  static const Color inkSub = Color(0xFF3B3B3B);
  static const Color inkMuted = Color(0xFF7E7E7E);
  static const Color inkHint = Color(0xFFA8A8A8);

  static const Color pillGradTop = Color(0xFF202020);
  static const Color pillGradBottom = Color(0xFF121212);
  static const Color pillBorder = Color(0xFF2D2D2D);
  static const Color pillText = Color(0xFFCDCDCD);

  static const LinearGradient darkButtonGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [pillGradTop, pillGradBottom],
  );

  static const LinearGradient activeCircleGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF373636), Color(0xFF171717)],
  );

  static LinearGradient softButtonGradient(bool isDark) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? const [Color(0xFF262626), Color(0xFF1B1B1B)]
            : const [Color(0xFFFFFFFF), Color(0xFFEAEAEA)],
      );

  static List<BoxShadow> cardShadow(bool isDark) => isDark
      ? const []
      : const [
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ];

  static BoxDecoration cardDecoration(
    BuildContext context, {
    double radius = 16,
    bool elevated = true,
    Color? color,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: color ?? (isDark ? cardDark : cardLight),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: isDark ? borderDark : borderLight, width: 1),
      boxShadow: elevated ? cardShadow(isDark) : null,
    );
  }
}

class ThemeController extends ChangeNotifier {
  AppThemePreset _preset = AppThemePreset.mensura;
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

  static Color _contrastOn(Color bg) =>
      ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
          ? Colors.white
          : MensuraTokens.inkDarker;

  ThemeData buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final isMensura = _preset == AppThemePreset.mensura;

    final ColorScheme baseScheme = ColorScheme.fromSeed(
      seedColor: _preset.primary,
      primary: _preset.primary,
      secondary: _preset.accent,
      brightness: brightness,
    );

    final scaffoldBg = isMensura
        ? (isDark ? MensuraTokens.bgDark : MensuraTokens.bgLight)
        : (isDark ? const Color(0xFF0E1311) : const Color(0xFFFAFAFA));
    final cardColor = isDark ? MensuraTokens.cardDark : MensuraTokens.cardLight;
    final borderColor = isDark ? MensuraTokens.borderDark : MensuraTokens.borderLight;
    final mutedSurface =
        isDark ? MensuraTokens.surfaceMutedDark : MensuraTokens.surfaceMutedLight;

    final scheme = isMensura
        ? baseScheme.copyWith(
            primary: isDark ? const Color(0xFFF5F5F5) : MensuraTokens.inkDarker,
            onPrimary: isDark ? MensuraTokens.inkDarker : Colors.white,
            primaryContainer:
                isDark ? const Color(0xFF262626) : const Color(0xFFEFEFEF),
            onPrimaryContainer:
                isDark ? Colors.white : MensuraTokens.inkDarker,
            secondary: isDark ? const Color(0xFFD4D4D4) : const Color(0xFF3B3B3B),
            onSecondary: isDark ? MensuraTokens.inkDarker : Colors.white,
            secondaryContainer:
                isDark ? const Color(0xFF222222) : const Color(0xFFF2F2F2),
            onSecondaryContainer:
                isDark ? const Color(0xFFE5E5E5) : MensuraTokens.inkDark,
            tertiary: isDark ? const Color(0xFFA3A3A3) : const Color(0xFF525252),
            surface: cardColor,
            onSurface: isDark ? const Color(0xFFF5F5F5) : MensuraTokens.inkDark,
            onSurfaceVariant:
                isDark ? const Color(0xFF9E9E9E) : MensuraTokens.inkMuted,
            surfaceContainerLowest: isDark ? const Color(0xFF101010) : Colors.white,
            surfaceContainerLow:
                isDark ? const Color(0xFF171717) : const Color(0xFFFAFAFA),
            surfaceContainer: mutedSurface,
            surfaceContainerHigh:
                isDark ? const Color(0xFF242424) : const Color(0xFFEFEFEF),
            surfaceContainerHighest:
                isDark ? const Color(0xFF2B2B2B) : MensuraTokens.borderLight,
            outline: isDark ? MensuraTokens.borderStrongDark : MensuraTokens.borderStrongLight,
            outlineVariant: borderColor,
          )
        : baseScheme.copyWith(
            primary: _preset.primary,
            onPrimary: _contrastOn(_preset.primary),
            secondary: _preset.accent,
            onSecondary: _contrastOn(_preset.accent),
            onPrimaryContainer: _contrastOn(baseScheme.primaryContainer),
            onSecondaryContainer: _contrastOn(baseScheme.secondaryContainer),
            surface: cardColor,
            surfaceContainerLowest: isDark ? const Color(0xFF101010) : Colors.white,
            surfaceContainer: mutedSurface,
            surfaceContainerHighest:
                isDark ? const Color(0xFF272E2B) : const Color(0xFFEBEBEB),
            outlineVariant: borderColor,
          );

    final primaryActionBg = isMensura
        ? (isDark ? const Color(0xFFF3F3F3) : MensuraTokens.inkDarker)
        : _preset.primary;
    final primaryActionFg = _contrastOn(primaryActionBg);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      textTheme: ThemeData(brightness: brightness).textTheme.apply(
            bodyColor: scheme.onSurface,
            displayColor: scheme.onSurface,
          ),
      cardTheme: CardThemeData(
        color: cardColor,
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 0 : 1.5,
        shadowColor: const Color(0x14000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryActionBg,
          foregroundColor: primaryActionFg,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          backgroundColor: isDark ? const Color(0xFF1A1A1A) : Colors.white,
          side: BorderSide(
            color: isDark ? MensuraTokens.borderStrongDark : MensuraTokens.borderStrongLight,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: ChipThemeData(
        color: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return primaryActionBg;
          }
          return mutedSurface;
        }),
        backgroundColor: mutedSurface,
        selectedColor: primaryActionBg,
        secondarySelectedColor: primaryActionBg,
        checkmarkColor: primaryActionFg,
        iconTheme: IconThemeData(
          size: 17,
          color: scheme.onSurfaceVariant,
        ),
        side: borderColor == Colors.transparent
            ? BorderSide.none
            : BorderSide(color: borderColor),
        labelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: WidgetStateColor.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return scheme.onSurface.withValues(alpha: 0.38);
            }
            if (states.contains(WidgetState.selected)) {
              return primaryActionFg;
            }
            return scheme.onSurface;
          }),
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: primaryActionFg,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? const Color(0xFF262626) : MensuraTokens.inkDarker,
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        actionTextColor: isMensura ? const Color(0xFFE5E5E5) : _preset.accent,
        behavior: SnackBarBehavior.floating,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return primaryActionBg;
            }
            return isDark ? const Color(0xFF1A1A1A) : Colors.white;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return primaryActionFg;
            }
            return scheme.onSurface;
          }),
          iconColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return primaryActionFg;
            }
            return scheme.onSurface;
          }),
          side: WidgetStatePropertyAll(BorderSide(color: borderColor)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        checkColor: WidgetStatePropertyAll(primaryActionFg),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return primaryActionBg;
          }
          return Colors.transparent;
        }),
        side: BorderSide(color: scheme.outline, width: 1.6),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return primaryActionBg;
          }
          return scheme.outline;
        }),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return primaryActionFg;
          }
          return scheme.onSurfaceVariant;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return primaryActionBg;
          }
          return mutedSurface;
        }),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 70,
        backgroundColor: isDark
            ? const Color(0xF0141414)
            : const Color(0xF2FFFFFF),
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: isMensura ? 0.10 : 0.14),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? scheme.primary : MensuraTokens.inkHint,
            size: 23,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            letterSpacing: -0.2,
            color: states.contains(WidgetState.selected)
                ? scheme.onSurface
                : MensuraTokens.inkHint,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cardColor,
        indicatorColor: scheme.primary.withValues(alpha: isMensura ? 0.10 : 0.15),
        selectedIconTheme: IconThemeData(color: scheme.primary),
        unselectedIconTheme: const IconThemeData(color: MensuraTokens.inkHint),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF181818) : Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        labelStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        hintStyle: const TextStyle(
          color: MensuraTokens.inkHint,
          fontSize: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: borderColor),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
    );
  }
}
