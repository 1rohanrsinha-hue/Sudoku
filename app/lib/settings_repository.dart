import 'package:shared_preferences/shared_preferences.dart';

class SettingsData {
  const SettingsData({
    this.showErrors = true,
    this.timerVisible = true,
    this.sameNumberHighlight = true,
    this.soundEnabled = true,
    this.darkMode = false,
    this.wallpaper = 'twilight_hills',
  });

  final bool showErrors;
  final bool timerVisible;
  final bool sameNumberHighlight;
  final bool soundEnabled;
  final bool darkMode;
  final String wallpaper;

  SettingsData copyWith({
    bool? showErrors,
    bool? timerVisible,
    bool? sameNumberHighlight,
    bool? soundEnabled,
    bool? darkMode,
    String? wallpaper,
  }) => SettingsData(
    showErrors: showErrors ?? this.showErrors,
    timerVisible: timerVisible ?? this.timerVisible,
    sameNumberHighlight: sameNumberHighlight ?? this.sameNumberHighlight,
    soundEnabled: soundEnabled ?? this.soundEnabled,
    darkMode: darkMode ?? this.darkMode,
    wallpaper: wallpaper ?? this.wallpaper,
  );
}

class SettingsRepository {
  static const _keyShowErrors = 'sudoku_setting_show_errors';
  static const _keyTimerVisible = 'sudoku_setting_timer_visible';
  static const _keySameNumberHighlight = 'sudoku_setting_same_number_highlight';
  static const _keySoundEnabled = 'sudoku_setting_sound_enabled';
  static const _keyDarkMode = 'sudoku_setting_dark_mode';
  static const _keyWallpaper = 'sudoku_setting_wallpaper';

  Future<SettingsData> load() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsData(
      showErrors: prefs.getBool(_keyShowErrors) ?? true,
      timerVisible: prefs.getBool(_keyTimerVisible) ?? true,
      sameNumberHighlight: prefs.getBool(_keySameNumberHighlight) ?? true,
      soundEnabled: prefs.getBool(_keySoundEnabled) ?? true,
      darkMode: prefs.getBool(_keyDarkMode) ?? false,
      // Fresh installs boot into wallpaper mode (Twilight Hills); users who've
      // saved any settings have this key persisted, so their choice (incl.
      // 'none') is preserved. See CLAUDE.md wallpaper-default entry.
      wallpaper: prefs.getString(_keyWallpaper) ?? 'twilight_hills',
    );
  }

  Future<void> save(SettingsData data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowErrors, data.showErrors);
    await prefs.setBool(_keyTimerVisible, data.timerVisible);
    await prefs.setBool(_keySameNumberHighlight, data.sameNumberHighlight);
    await prefs.setBool(_keySoundEnabled, data.soundEnabled);
    await prefs.setBool(_keyDarkMode, data.darkMode);
    await prefs.setString(_keyWallpaper, data.wallpaper);
  }
}
