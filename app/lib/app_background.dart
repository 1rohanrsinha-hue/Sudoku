import 'package:flutter/material.dart';

enum AppWallpaper {
  none,
  beachSunset,
  mountainLake,
  twilightHills,
  starryLake,
  auroraGradient;

  static AppWallpaper fromStorageKey(String key) => switch (key) {
    'beach_sunset' => AppWallpaper.beachSunset,
    'mountain_lake' => AppWallpaper.mountainLake,
    'twilight_hills' => AppWallpaper.twilightHills,
    'starry_lake' => AppWallpaper.starryLake,
    'aurora_gradient' => AppWallpaper.auroraGradient,
    _ => AppWallpaper.none,
  };

  String get storageKey => switch (this) {
    AppWallpaper.none => 'none',
    AppWallpaper.beachSunset => 'beach_sunset',
    AppWallpaper.mountainLake => 'mountain_lake',
    AppWallpaper.twilightHills => 'twilight_hills',
    AppWallpaper.starryLake => 'starry_lake',
    AppWallpaper.auroraGradient => 'aurora_gradient',
  };

  String? get assetPath => switch (this) {
    AppWallpaper.none => null,
    AppWallpaper.beachSunset => 'assets/wallpapers/beach_sunset.jpg',
    AppWallpaper.mountainLake => 'assets/wallpapers/mountain_lake.jpg',
    AppWallpaper.twilightHills => 'assets/wallpapers/twilight_hills.jpg',
    AppWallpaper.starryLake => 'assets/wallpapers/starry_lake.jpg',
    AppWallpaper.auroraGradient => 'assets/wallpapers/aurora_gradient.jpg',
  };

  String get displayName => switch (this) {
    AppWallpaper.none => 'None',
    AppWallpaper.beachSunset => 'Beach Sunset',
    AppWallpaper.mountainLake => 'Mountain Lake',
    AppWallpaper.twilightHills => 'Twilight Hills',
    AppWallpaper.starryLake => 'Starry Lake',
    AppWallpaper.auroraGradient => 'Aurora Gradient',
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
