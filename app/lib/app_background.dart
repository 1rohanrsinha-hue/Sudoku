import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

// THE ONE definition of the OS status-bar / navigation-bar style. Every call
// site goes through this — AppBackground plus the three AppBar screens (Rules,
// Statistics, Settings). Do NOT hand-roll a second SystemUiOverlayStyle
// anywhere: the two brightness fields below describe OPPOSITE things and are
// deliberately inverted relative to each other, which is exactly the kind of
// thing a second copy gets backwards.
//
//   statusBarBrightness           — iOS ONLY. The brightness of the BACKGROUND
//                                   behind the bar. Light background => .light.
//   statusBarIconBrightness       — Android ONLY. The brightness of the ICONS
//                                   themselves. Light background => .dark icons.
//
// So for one and the same screen these two take OPPOSITE values. That is not a
// typo. Set only one and the other platform is left broken — which is how the
// light-mode status bar shipped invisible in the first place.
//
// darkBackground is NOT `theme brightness == dark`: a wallpaper is a dark photo
// under ANY theme, so a light-theme wallpaper user has a dark background and
// needs light glyphs. Callers must fold the wallpaper check in — same rule as
// _GridColors.wallpaper() in main.dart, where wallpaper is likewise an explicit
// flag and not a third brightness.
//
// systemNavigationBarColor is deliberately NOT set. targetSdk is 36 and Android
// 15+ force-enables edge-to-edge for targetSdk >= 35, under which that property
// is deprecated and ignored — the bar is transparent with app content behind it.
// Only the ICON brightness is still honoured, and without it the light-mode
// gesture pill is white-on-white: the same bug as the status bar, one bar down.
// Do not "complete" this object by adding the colour back.
SystemUiOverlayStyle appOverlayStyle({required bool darkBackground}) {
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: darkBackground ? Brightness.dark : Brightness.light,
    statusBarIconBrightness: darkBackground
        ? Brightness.light
        : Brightness.dark,
    systemNavigationBarIconBrightness: darkBackground
        ? Brightness.light
        : Brightness.dark,
  );
}

// True when the background behind the system bars is dark — either because the
// app is in dark theme, or because a wallpaper is active (every wallpaper is a
// dark, saturated photo BY REQUIREMENT — see the enum comment above; the pale
// ones were measured and reverted). Wallpaper wins over theme.
bool darkBackgroundFor(BuildContext context, AppWallpaper wallpaper) =>
    wallpaper != AppWallpaper.none ||
    Theme.of(context).brightness == Brightness.dark;

// Paints the selected wallpaper edge-to-edge behind [child], with a scrim for
// readability. A no-op passthrough when no wallpaper is selected.
//
// Also owns the SYSTEM BAR STYLE for every screen without an AppBar, via the
// AnnotatedRegion below. AnnotatedRegion (declarative, lives in the layer tree)
// rather than SystemChrome.setSystemUIOverlayStyle (imperative, global): the
// region is re-derived from whatever is actually on screen after every push and
// pop, so Selection -> Game -> Settings -> back cannot leave a stale style
// behind. There is no stored state to go stale.
//
// The three screens that DO have an AppBar (Rules, Statistics, Settings) are
// NOT covered by this: Scaffold paints the app bar ABOVE the body, so AppBar's
// own AnnotatedRegion sits topmost in the layer tree and wins over this one.
// They each pass appOverlayStyle() to AppBar.systemOverlayStyle instead — and
// they MUST, because an AppBar with no explicit style derives one from its
// background colour, and a TRANSPARENT background estimates as dark (alpha is
// ignored, so 0x00000000 reads as black), asking for light glyphs on a white
// screen. That was the original bug.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppWallpaper>(
      valueListenable: appWallpaperNotifier,
      builder: (context, wallpaper, _) {
        final asset = wallpaper.assetPath;
        // Wraps BOTH branches — the no-wallpaper passthrough needs the style
        // just as much as the wallpaper Stack does. In fact light-theme +
        // no-wallpaper is the ONLY broken case, so skipping it here would fix
        // nothing.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: appOverlayStyle(
            darkBackground: darkBackgroundFor(context, wallpaper),
          ),
          child: asset == null
              ? child
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(asset, fit: BoxFit.cover),
                    Container(color: wallpaperScrimColor),
                    child,
                  ],
                ),
        );
      },
    );
  }
}
