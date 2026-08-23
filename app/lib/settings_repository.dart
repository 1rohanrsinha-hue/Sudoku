import 'package:shared_preferences/shared_preferences.dart';

class SettingsData {
  const SettingsData({
    this.showErrors = true,
    this.timerVisible = true,
    this.sameNumberHighlight = true,
    this.soundEnabled = true,
    this.darkMode = false,
    this.wallpaper = 'twilight_hills',
    this.hintCount = 3,
    this.mistakeLimit = 3,
    this.removeAds = false,
  });

  final bool showErrors;
  final bool timerVisible;
  final bool sameNumberHighlight;
  final bool soundEnabled;
  final bool darkMode;
  final String wallpaper;
  // Both constrained to {3,4,5,6}, default 3. Stored + shown here (Settings);
  // gameplay does not consume them yet — that's Commit 3 (schema v3 wiring).
  final int hintCount;
  final int mistakeLimit;

  // The Remove-Ads entitlement, cached locally so it survives relaunch without
  // a store round-trip. DEVICE-GLOBAL, deliberately: it lives here beside the
  // other device-global settings and NOT in the uid-scoped stores
  // (StatsRepository, GameStateRepository). A purchase belongs to the Apple ID
  // / Google account, not the Firebase uid — one person can sign in with two
  // Firebase accounts under one store account, and uid-scoping would show them
  // ads they had paid to remove. It is a CACHE, never the source of truth; the
  // store is, and Restore Purchases is the recovery path.
  //
  // Absent key means false, which is why no migration is owed: every install
  // predating the IAP resolves to `?? false` — un-entitled, ads shown. That is
  // the only defensible reading of a never-written key, and it matches the
  // entitlement's fail-open seed in iap/iap_service.dart.
  final bool removeAds;

  SettingsData copyWith({
    bool? showErrors,
    bool? timerVisible,
    bool? sameNumberHighlight,
    bool? soundEnabled,
    bool? darkMode,
    String? wallpaper,
    int? hintCount,
    int? mistakeLimit,
    bool? removeAds,
  }) => SettingsData(
    showErrors: showErrors ?? this.showErrors,
    timerVisible: timerVisible ?? this.timerVisible,
    sameNumberHighlight: sameNumberHighlight ?? this.sameNumberHighlight,
    soundEnabled: soundEnabled ?? this.soundEnabled,
    darkMode: darkMode ?? this.darkMode,
    wallpaper: wallpaper ?? this.wallpaper,
    hintCount: hintCount ?? this.hintCount,
    mistakeLimit: mistakeLimit ?? this.mistakeLimit,
    removeAds: removeAds ?? this.removeAds,
  );
}

class SettingsRepository {
  static const _keyShowErrors = 'sudoku_setting_show_errors';
  static const _keyTimerVisible = 'sudoku_setting_timer_visible';
  static const _keySameNumberHighlight = 'sudoku_setting_same_number_highlight';
  static const _keySoundEnabled = 'sudoku_setting_sound_enabled';
  static const _keyDarkMode = 'sudoku_setting_dark_mode';
  static const _keyWallpaper = 'sudoku_setting_wallpaper';
  static const _keyHintCount = 'sudoku_setting_hint_count';
  static const _keyMistakeLimit = 'sudoku_setting_mistake_limit';
  static const _keyRemoveAds = 'sudoku_setting_remove_ads';

  // Any absent or out-of-range value snaps to 3 — total by construction, so a
  // corrupt or legacy pref can never surface a budget outside {3,4,5,6}.
  static int _clampBudget(int? value) =>
      (value != null && value >= 3 && value <= 6) ? value : 3;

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
      // Constructor default (3) and this fallback must agree — split-brain
      // rule, same discipline as the wallpaper default. _clampBudget makes the
      // absent-key case fall to 3 too, so the two never diverge.
      hintCount: _clampBudget(prefs.getInt(_keyHintCount)),
      mistakeLimit: _clampBudget(prefs.getInt(_keyMistakeLimit)),
      // Absent means false — an install predating the IAP is un-entitled, ads
      // shown. Same fail-open direction as the entitlement's in-memory seed.
      removeAds: prefs.getBool(_keyRemoveAds) ?? false,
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
    await prefs.setInt(_keyHintCount, data.hintCount);
    await prefs.setInt(_keyMistakeLimit, data.mistakeLimit);
    await prefs.setBool(_keyRemoveAds, data.removeAds);
  }
}
