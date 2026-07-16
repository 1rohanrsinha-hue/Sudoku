import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../analytics/analytics_service.dart' show adPersonalizationAllowed;
import 'ad_ids.dart';

// The ONE place this app constructs an ad. UI code calls the `ads` global below
// (via BannerAdSlot) and never builds an AdRequest or picks a unit id itself —
// the same indirection AnalyticsService uses, for the same reason: NEVER gate at
// the call sites. A missed analytics call site is a silent consent violation; a
// missed ad call site is either a consent violation OR an ad shown to someone
// who paid to remove them. The interface IS the gate.
//
// Isolation caveat, stated rather than pretended away: loadBanner returns the
// plugin's own BannerAd, so the type leaks through the interface. The caller
// needs a concrete BannerAd to hand to AdWidget, and building widgets inside a
// service is the worse trade. The isolation here is a CONVENTION with nothing
// enforcing it — main.dart already imports google_mobile_ads directly for UMP —
// exactly as CLAUDE.md says of the analytics equivalent.
abstract class AdService {
  // Starts the Mobile Ads SDK. Idempotent: repeat calls join the same in-flight
  // Future rather than re-initializing.
  Future<void> initialize();

  // Loads a banner, or returns null. Null on ads-removed, on init failure, on
  // load failure, and on no-fill. NEVER throws and never surfaces an error to
  // the player: CLAUDE.md's ad rules require a failed ad to proceed normally
  // with no error shown.
  Future<BannerAd?> loadBanner();
}

// The Remove-Ads IAP seam (WS4 — deferred until the store consoles exist, see
// CLAUDE.md Phase H). Returns false for now. The IAP batch flips THIS ONE body
// and every ad request follows it; there is no second source of truth.
//
// A getter, deliberately NOT a const. `const kAdsRemoved = false` invites the
// analyzer to call every guarded branch dead and the tree-shaker to delete the
// read sites outright — which would leave nothing here to flip. The seam only
// exists as long as the reads are real.
bool get adsRemoved => false;

// The state before main() wires ads up, and the state under `flutter test`
// (which pumps SelectionScreen directly and never runs main() — see
// test/widget_test.dart). Every method is inert and nothing touches a platform
// channel, so the smoke test links the plugin without ever calling into it.
class FakeAdService implements AdService {
  const FakeAdService();

  @override
  Future<void> initialize() async {}

  @override
  Future<BannerAd?> loadBanner() async => null;
}

class GoogleAdService implements AdService {
  // Held so loadBanner can await it. An ad must not be requested before the SDK
  // is up; awaiting the stored Future makes that true BY CONSTRUCTION, rather
  // than by reasoning about whether the auth flow happens to take long enough.
  Future<void>? _init;

  @override
  Future<void> initialize() => _init ??= MobileAds.instance.initialize();

  @override
  Future<BannerAd?> loadBanner() async {
    if (adsRemoved) return null;
    try {
      await initialize();
    } catch (e, st) {
      debugPrint('MobileAds init failed (non-fatal, no ad shown): $e\n$st');
      return null;
    }
    // BannerAd.load() resolves when the REQUEST is dispatched, not when the ad
    // arrives — the outcome lands on the listener. Bridge the callbacks to a
    // Future, the same pattern main.dart uses for UMP's callback-based
    // requestConsentInfoUpdate. Guard both listeners against double-completion.
    final completer = Completer<BannerAd?>();
    final banner = BannerAd(
      // Fixed 320x50. The anchored-adaptive sizes need an async platform call
      // and the obvious entry point (getAnchoredAdaptiveBannerAdSize) is
      // DEPRECATED in google_mobile_ads 9.0.0; its replacements return a LARGE
      // banner, which is a different product decision, not a like-for-like swap.
      // Fixed keeps this batch analyze-clean and sync.
      size: AdSize.banner,
      adUnitId: bannerAdUnitId,
      // The resolved consent value, written by applyConsent and defaulting to
      // false — so "no consent" AND "consent never ran at all" (the path where
      // Firebase failed to init, so the whole UMP block was skipped) both mean
      // NON-personalized. Never optimistic. CLAUDE.md: non-personalized ads are
      // the fallback when consent is declined.
      request: AdRequest(nonPersonalizedAds: !adPersonalizationAllowed),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!completer.isCompleted) completer.complete(ad as BannerAd);
        },
        onAdFailedToLoad: (ad, error) {
          // Dispose it: a BannerAd that failed to load still holds a native
          // object. The SDK does not clean this up for us.
          ad.dispose();
          debugPrint('Banner failed to load (non-fatal, no ad shown): $error');
          if (!completer.isCompleted) completer.complete(null);
        },
      ),
    );
    try {
      await banner.load();
    } catch (e, st) {
      banner.dispose();
      debugPrint('Banner load threw (non-fatal, no ad shown): $e\n$st');
      return null;
    }
    return completer.future;
  }
}

// Set once in main(), read everywhere. A mutable top-level global matching the
// app's existing convention (analytics, appWallpaperNotifier, authStatusNotifier)
// rather than a DI framework this codebase has never had. Defaults to the fake,
// so any path that runs before main() finishes wiring — or a test that never
// runs main() at all — is inert by construction.
AdService ads = const FakeAdService();
