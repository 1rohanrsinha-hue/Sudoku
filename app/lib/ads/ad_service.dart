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

  // Banks ONE interstitial for later. Fire-and-forget: no return value, never
  // throws. Called at game start so the ad is ready long before the game ends —
  // loading is not showing, so this does not touch the "never on app launch
  // before any user action" rule (the only show-trigger is a played game).
  Future<void> preloadInterstitial();

  // Shows the banked interstitial if there IS one. Returns true iff an ad was
  // handed to the SDK. NEVER throws and NEVER blocks: no ad banked (offline,
  // no-fill, ads-removed, or one already spent) simply returns false and the
  // caller carries on. The caller must already have navigated — this is fired
  // unawaited, so it can never delay anything.
  Future<bool> showInterstitialIfReady();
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

  @override
  Future<void> preloadInterstitial() async {}

  @override
  Future<bool> showInterstitialIfReady() async => false;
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

  // The one banked interstitial. Null means "nothing to show" — which is the
  // normal state, not an error. Nulled on show (one-shot: an interstitial is
  // dead once displayed and must be reloaded), so the next preload re-banks.
  InterstitialAd? _interstitial;

  @override
  Future<void> preloadInterstitial() async {
    if (adsRemoved) return;
    if (_interstitial != null) return; // already banked; don't stack requests
    try {
      await initialize();
    } catch (e, st) {
      debugPrint('MobileAds init failed (non-fatal, no interstitial): $e\n$st');
      return;
    }
    // InterstitialAd.load is STATIC and its Future resolves when the REQUEST is
    // dispatched, not when the ad arrives — the outcome lands on the callback.
    // Same Completer bridge as loadBanner. Note onAdLoaded here is typed
    // (GenericAdEventCallback<InterstitialAd>), so unlike the banner it needs no
    // cast.
    final completer = Completer<InterstitialAd?>();
    try {
      await InterstitialAd.load(
        adUnitId: interstitialAdUnitId,
        // Identical consent read to the banner's — adPersonalizationAllowed is
        // written by applyConsent and defaults false, so no-consent and
        // consent-never-ran both yield NON-personalized. One consent path for
        // every ad format; there is no second rule for interstitials.
        request: AdRequest(nonPersonalizedAds: !adPersonalizationAllowed),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            if (!completer.isCompleted) completer.complete(ad);
          },
          onAdFailedToLoad: (error) {
            debugPrint('Interstitial failed to load (non-fatal): $error');
            if (!completer.isCompleted) completer.complete(null);
          },
        ),
      );
    } catch (e, st) {
      debugPrint('Interstitial load threw (non-fatal): $e\n$st');
      return;
    }
    final ad = await completer.future;
    if (ad == null) return;
    // Ads may have been removed (WS4) while this was in flight. Don't bank it.
    if (adsRemoved) {
      ad.dispose();
      return;
    }
    _interstitial = ad;
  }

  @override
  Future<bool> showInterstitialIfReady() async {
    if (adsRemoved) return false;
    final ad = _interstitial;
    if (ad == null) return false;
    // Null the field BEFORE showing: one-shot. Two callers arriving together
    // must not both show the same ad, and the ad is dead after display anyway.
    _interstitial = null;
    // MANDATORY per the plugin's own contract (ad_listeners.dart: "[Ad.dispose]
    // should be called from [onAdFailedToShowFullScreenContent] and
    // [onAdDismissedFullScreenContent]"). Nothing else disposes an interstitial
    // — unlike BannerAd, no widget owns it — so omitting either leaks a native
    // object. Must be set BEFORE show().
    ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
      onAdDismissedFullScreenContent: (ad) => ad.dispose(),
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('Interstitial failed to show (non-fatal): $error');
        ad.dispose();
      },
    );
    try {
      await ad.show();
    } catch (e, st) {
      debugPrint('Interstitial show threw (non-fatal): $e\n$st');
      ad.dispose();
      return false;
    }
    // TRUE MEANS DISPATCHED, NOT DISPLAYED — and that is a deliberate choice.
    // show()'s Future resolves when the SDK accepts the call; whether pixels
    // actually appeared arrives later on onAdShowedFullScreenContent /
    // onAdFailedToShowFullScreenContent. Bridging that would need a second
    // Completer for marginal gain, because the failure mode of the simpler
    // version is safe: the caller stamps the frequency cap for an ad that may
    // not have displayed, i.e. the player sees FEWER ads. Every uncertainty in
    // this cap is steered the same way.
    return true;
  }
}

// Set once in main(), read everywhere. A mutable top-level global matching the
// app's existing convention (analytics, appWallpaperNotifier, authStatusNotifier)
// rather than a DI framework this codebase has never had. Defaults to the fake,
// so any path that runs before main() finishes wiring — or a test that never
// runs main() at all — is inert by construction.
AdService ads = const FakeAdService();
