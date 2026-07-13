import 'package:flutter/material.dart';

// Persisted by storageKey (a STRING), never by index — see SettingsRepository's
// sudoku_setting_wallpaper. Appending values here therefore cannot repoint an
// existing user's saved choice at a different image; an unknown key falls back
// to none. Keep it that way: do not persist ordinals.
//
// A wallpaper here must be a DARK, SATURATED photo. AppBackground lays a 40%
// black scrim over it and the board adds a further 15% tint, so whatever is
// chosen is painted at ~51% of its own value. A deep blue at 51% is still a
// deep blue; a pale colour at 51% is olive mud, and it looks nothing like its
// swatch in the settings picker. Pale images also starve the board: the
// wallpaper grid palette paints entered digits in light blue (#4A9FE4), which
// needs a dark background to read at all. Five flat pastel wallpapers were
// tried and reverted for exactly this — they measured 1.5:1 on entered digits
// against 3.1-4.8:1 for the photos below.
enum AppWallpaper {
  none,
  beachSunset,
  mountainLake,
  twilightHills,
  starryLake,
  auroraGradient,
  // APPENDED, never inserted — see the string-key note above. Order here is
  // display order in the settings picker, nothing more.
  //
  // Measured per-cell across the board region, through the full 0.51 stack.
  // Worst-cell entered-digit contrast (the check that killed the pastels):
  // charcoal 4.12, emerald 5.11, crimson 5.72, navy 5.87, gold 2.87,
  // violet 5.07 — against 1.98-2.72 for the five photos above. Gold is the
  // weakest of the six and still beats every photo.
  charcoalRibbon,
  emeraldRibbon,
  crimsonRibbon,
  navyRibbon,
  goldRibbon,
  violetRibbon;

  static AppWallpaper fromStorageKey(String key) => switch (key) {
    'beach_sunset' => AppWallpaper.beachSunset,
    'mountain_lake' => AppWallpaper.mountainLake,
    'twilight_hills' => AppWallpaper.twilightHills,
    'starry_lake' => AppWallpaper.starryLake,
    'aurora_gradient' => AppWallpaper.auroraGradient,
    'charcoal_ribbon' => AppWallpaper.charcoalRibbon,
    'emerald_ribbon' => AppWallpaper.emeraldRibbon,
    'crimson_ribbon' => AppWallpaper.crimsonRibbon,
    'navy_ribbon' => AppWallpaper.navyRibbon,
    'gold_ribbon' => AppWallpaper.goldRibbon,
    'violet_ribbon' => AppWallpaper.violetRibbon,
    _ => AppWallpaper.none,
  };

  String get storageKey => switch (this) {
    AppWallpaper.none => 'none',
    AppWallpaper.beachSunset => 'beach_sunset',
    AppWallpaper.mountainLake => 'mountain_lake',
    AppWallpaper.twilightHills => 'twilight_hills',
    AppWallpaper.starryLake => 'starry_lake',
    AppWallpaper.auroraGradient => 'aurora_gradient',
    AppWallpaper.charcoalRibbon => 'charcoal_ribbon',
    AppWallpaper.emeraldRibbon => 'emerald_ribbon',
    AppWallpaper.crimsonRibbon => 'crimson_ribbon',
    AppWallpaper.navyRibbon => 'navy_ribbon',
    AppWallpaper.goldRibbon => 'gold_ribbon',
    AppWallpaper.violetRibbon => 'violet_ribbon',
  };

  String? get assetPath => switch (this) {
    AppWallpaper.none => null,
    AppWallpaper.beachSunset => 'assets/wallpapers/beach_sunset.jpg',
    AppWallpaper.mountainLake => 'assets/wallpapers/mountain_lake.jpg',
    AppWallpaper.twilightHills => 'assets/wallpapers/twilight_hills.jpg',
    AppWallpaper.starryLake => 'assets/wallpapers/starry_lake.jpg',
    AppWallpaper.auroraGradient => 'assets/wallpapers/aurora_gradient.jpg',
    AppWallpaper.charcoalRibbon => 'assets/wallpapers/charcoal_ribbon.jpg',
    AppWallpaper.emeraldRibbon => 'assets/wallpapers/emerald_ribbon.jpg',
    AppWallpaper.crimsonRibbon => 'assets/wallpapers/crimson_ribbon.jpg',
    AppWallpaper.navyRibbon => 'assets/wallpapers/navy_ribbon.jpg',
    AppWallpaper.goldRibbon => 'assets/wallpapers/gold_ribbon.jpg',
    AppWallpaper.violetRibbon => 'assets/wallpapers/violet_ribbon.jpg',
  };

  String get displayName => switch (this) {
    AppWallpaper.none => 'None',
    AppWallpaper.beachSunset => 'Beach Sunset',
    AppWallpaper.mountainLake => 'Mountain Lake',
    AppWallpaper.twilightHills => 'Twilight Hills',
    AppWallpaper.starryLake => 'Starry Lake',
    AppWallpaper.auroraGradient => 'Aurora Gradient',
    AppWallpaper.charcoalRibbon => 'Charcoal Ribbon',
    AppWallpaper.emeraldRibbon => 'Emerald Ribbon',
    AppWallpaper.crimsonRibbon => 'Crimson Ribbon',
    AppWallpaper.navyRibbon => 'Navy Ribbon',
    AppWallpaper.goldRibbon => 'Gold Ribbon',
    AppWallpaper.violetRibbon => 'Violet Ribbon',
  };
}

final appWallpaperNotifier = ValueNotifier<AppWallpaper>(AppWallpaper.none);

const wallpaperScrimColor = Color(0x66000000);

// ~15% black — enough to darken bright photo patches under board text
// without hiding the wallpaper. No blur: the photo stays sharp.
const wallpaperBoardTint = Color(0x26000000);

// Reusable transparent-glass card: a translucent tint clipped to a rounded
// rect, no blur — the wallpaper stays sharp behind it. Only ever used from
// wallpaper-active branches — never touches light/dark rendering.
class FrostedPanel extends StatelessWidget {
  const FrostedPanel({
    super.key,
    required this.child,
    required this.tint,
    this.borderRadius = 16,
    this.padding,
  });

  final Widget child;
  final Color tint;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(color: tint),
        child: child,
      ),
    );
  }
}

// Paints the selected wallpaper edge-to-edge behind [child], with a scrim for
// readability. A no-op passthrough when no wallpaper is selected.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppWallpaper>(
      valueListenable: appWallpaperNotifier,
      builder: (context, wallpaper, _) {
        final asset = wallpaper.assetPath;
        if (asset == null) return child;
        return Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(asset, fit: BoxFit.cover),
            Container(color: wallpaperScrimColor),
            child,
          ],
        );
      },
    );
  }
}
