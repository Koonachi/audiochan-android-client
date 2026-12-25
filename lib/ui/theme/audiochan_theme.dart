import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AudiochanThemePreset {
  classicDark('Classic Dark', true),
  classicLight('Classic Light', false),
  lavenderDream('Lavender Dream', false);

  const AudiochanThemePreset(this.label, this.isDark);
  final String label;
  final bool isDark;
}

/// Exact design tokens extracted from https://audiochan.com CSS custom properties.
@immutable
class AudiochanThemeTokens extends ThemeExtension<AudiochanThemeTokens> {
  const AudiochanThemeTokens({
    required this.isDark,
    required this.surfaceCanvas,
    required this.surfaceDefault,
    required this.surfaceRaised,
    required this.surfaceOverlay,
    required this.surfaceSunken,
    required this.primary,
    required this.primaryLight,
    required this.primaryButton,
    required this.accent,
    required this.contentPrimary,
    required this.contentSecondary,
    required this.contentTertiary,
    required this.border,
    required this.borderStrong,
    required this.danger,
    required this.dangerLight,
    required this.waveform,
    required this.waveformProgress,
    required this.waveformUnplayed,
    required this.highContrast,
  });

  final bool isDark;
  final Color surfaceCanvas;
  final Color surfaceDefault;
  final Color surfaceRaised;
  final Color surfaceOverlay;
  final Color surfaceSunken;
  final Color primary;
  final Color primaryLight;
  final Color primaryButton;
  final Color accent;
  final Color contentPrimary;
  final Color contentSecondary;
  final Color contentTertiary;
  final Color border;
  final Color borderStrong;
  final Color danger;
  final Color dangerLight;
  final Color waveform;
  final Color waveformProgress;
  final Color waveformUnplayed;
  final bool highContrast;

  double get borderWidth => highContrast ? 1.8 : 1.0;

  static AudiochanThemeTokens forPreset(
    AudiochanThemePreset preset, {
    bool highContrast = false,
  }) {
    switch (preset) {
      case AudiochanThemePreset.classicDark:
        return AudiochanThemeTokens(
          isDark: true,
          surfaceCanvas: const Color(0xFF100D18),
          surfaceDefault: const Color(0xFF090511),
          surfaceRaised: const Color(0xFF0D0816),
          surfaceOverlay: const Color(0xFF140E1D),
          surfaceSunken: const Color(0xFF06030D),
          primary: const Color(0xFFB155FC),
          primaryLight: const Color(0xFFA65AFF),
          primaryButton: const Color(0xFF9533DD),
          accent: const Color(0xFFCE00F1),
          contentPrimary:
              highContrast ? const Color(0xFFF5F3FA) : const Color(0xFFCFCBD9),
          contentSecondary: const Color(0xFFB9B5C3),
          contentTertiary: const Color(0xFF888393),
          border: highContrast
              ? const Color(0xFF3A314A)
              : const Color(0xFF1E182B),
          borderStrong: highContrast
              ? const Color(0xFF56486E)
              : const Color(0xFF2D253C),
          danger: const Color(0xFFDB1F0F),
          dangerLight: const Color(0xFFFD8C7F),
          waveform: const Color(0xFFAF38F0),
          waveformProgress: const Color(0xFF9D00F8),
          waveformUnplayed: const Color(0xFF342742),
          highContrast: highContrast,
        );

      case AudiochanThemePreset.classicLight:
        return AudiochanThemeTokens(
          isDark: false,
          surfaceCanvas: const Color(0xFFFFFFFF),
          surfaceDefault: const Color(0xFFFFFFFF),
          surfaceRaised: const Color(0xFFF4F4F5),
          surfaceOverlay: const Color(0xFFFAFAFA),
          surfaceSunken: const Color(0xFFF4F4F5),
          primary: const Color(0xFF8700F2),
          primaryLight: const Color(0xFF9533DD),
          primaryButton: const Color(0xFF9533DD),
          accent: const Color(0xFFCE00F1),
          contentPrimary: const Color(0xFF18181B),
          contentSecondary: const Color(0xFF27272A),
          contentTertiary: const Color(0xFF52525B),
          border: highContrast
              ? const Color(0xFF71717A)
              : const Color(0xFFD4D4D8),
          borderStrong: highContrast
              ? const Color(0xFF3F3F46)
              : const Color(0xFFA1A1AA),
          danger: const Color(0xFFDC2626),
          dangerLight: const Color(0xFFB91C1C),
          waveform: const Color(0xFF9533DD),
          waveformProgress: const Color(0xFF8700F2),
          waveformUnplayed: const Color(0xFFD4D4D8),
          highContrast: highContrast,
        );

      case AudiochanThemePreset.lavenderDream:
        return AudiochanThemeTokens(
          isDark: false,
          surfaceCanvas: const Color(0xFFF8F4FF),
          surfaceDefault: const Color(0xFFFFFFFF),
          surfaceRaised: const Color(0xFFFFFFFF),
          surfaceOverlay: const Color(0xFFF3EBFF),
          surfaceSunken: const Color(0xFFEDE4FA),
          primary: const Color(0xFF9333EA),
          primaryLight: const Color(0xFF7E22CE),
          primaryButton: const Color(0xFF9333EA),
          accent: const Color(0xFFC026D3),
          contentPrimary: const Color(0xFF1F1630),
          contentSecondary: const Color(0xFF3B2D52),
          contentTertiary: const Color(0xFF6B5B84),
          border: highContrast
              ? const Color(0xFFA855F7)
              : const Color(0xFFE5D4FA),
          borderStrong: highContrast
              ? const Color(0xFF7E22CE)
              : const Color(0xFFCDB4F6),
          danger: const Color(0xFFE11D48),
          dangerLight: const Color(0xFFBE123C),
          waveform: const Color(0xFFA855F7),
          waveformProgress: const Color(0xFF7E22CE),
          waveformUnplayed: const Color(0xFFDDC8F8),
          highContrast: highContrast,
        );
    }
  }

  ThemeData toThemeData() {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: Colors.white,
      secondary: accent,
      onSecondary: Colors.white,
      error: danger,
      onError: Colors.white,
      surface: surfaceRaised,
      onSurface: contentPrimary,
      outline: borderStrong,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: surfaceCanvas,
      dividerColor: border,
      appBarTheme: AppBarTheme(
        backgroundColor: surfaceDefault,
        foregroundColor: contentPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: surfaceRaised,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border, width: borderWidth),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceRaised,
        hintStyle: TextStyle(color: contentTertiary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderStrong, width: borderWidth),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderStrong, width: borderWidth),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
      ),
      extensions: [this],
    );
  }

  @override
  AudiochanThemeTokens copyWith({
    bool? isDark,
    Color? surfaceCanvas,
    Color? surfaceDefault,
    Color? surfaceRaised,
    Color? surfaceOverlay,
    Color? surfaceSunken,
    Color? primary,
    Color? primaryLight,
    Color? primaryButton,
    Color? accent,
    Color? contentPrimary,
    Color? contentSecondary,
    Color? contentTertiary,
    Color? border,
    Color? borderStrong,
    Color? danger,
    Color? dangerLight,
    Color? waveform,
    Color? waveformProgress,
    Color? waveformUnplayed,
    bool? highContrast,
  }) {
    return AudiochanThemeTokens(
      isDark: isDark ?? this.isDark,
      surfaceCanvas: surfaceCanvas ?? this.surfaceCanvas,
      surfaceDefault: surfaceDefault ?? this.surfaceDefault,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceOverlay: surfaceOverlay ?? this.surfaceOverlay,
      surfaceSunken: surfaceSunken ?? this.surfaceSunken,
      primary: primary ?? this.primary,
      primaryLight: primaryLight ?? this.primaryLight,
      primaryButton: primaryButton ?? this.primaryButton,
      accent: accent ?? this.accent,
      contentPrimary: contentPrimary ?? this.contentPrimary,
      contentSecondary: contentSecondary ?? this.contentSecondary,
      contentTertiary: contentTertiary ?? this.contentTertiary,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      danger: danger ?? this.danger,
      dangerLight: dangerLight ?? this.dangerLight,
      waveform: waveform ?? this.waveform,
      waveformProgress: waveformProgress ?? this.waveformProgress,
      waveformUnplayed: waveformUnplayed ?? this.waveformUnplayed,
      highContrast: highContrast ?? this.highContrast,
    );
  }

  @override
  AudiochanThemeTokens lerp(
    covariant ThemeExtension<AudiochanThemeTokens>? other,
    double t,
  ) {
    if (other is! AudiochanThemeTokens) return this;
    return t < 0.5 ? this : other;
  }
}

extension AudiochanThemeContext on BuildContext {
  AudiochanThemeTokens get acTokens =>
      Theme.of(this).extension<AudiochanThemeTokens>() ??
      AudiochanThemeTokens.forPreset(AudiochanThemePreset.classicDark);
}

class ThemeController extends ChangeNotifier {
  ThemeController({
    AudiochanThemePreset initialPreset = AudiochanThemePreset.classicDark,
    bool initialHighContrast = false,
  })  : _preset = initialPreset,
        _highContrast = initialHighContrast;

  static const _presetKey = 'ac_theme_preset_v1';
  static const _contrastKey = 'ac_high_contrast_v1';

  AudiochanThemePreset _preset;
  bool _highContrast;

  AudiochanThemePreset get preset => _preset;
  bool get highContrast => _highContrast;

  ThemeData get themeData =>
      AudiochanThemeTokens.forPreset(_preset, highContrast: _highContrast)
          .toThemeData();

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedName = prefs.getString(_presetKey);
      if (savedName != null) {
        final match = AudiochanThemePreset.values.where(
          (e) => e.name == savedName,
        );
        if (match.isNotEmpty) _preset = match.first;
      }
      _highContrast = prefs.getBool(_contrastKey) ?? false;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setPreset(AudiochanThemePreset preset) async {
    _preset = preset;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_presetKey, preset.name);
    } catch (_) {}
  }

  Future<void> toggleDarkLight() {
    return setPreset(
      _preset.isDark
          ? AudiochanThemePreset.classicLight
          : AudiochanThemePreset.classicDark,
    );
  }

  Future<void> setHighContrast(bool value) async {
    _highContrast = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_contrastKey, value);
    } catch (_) {}
  }
}
