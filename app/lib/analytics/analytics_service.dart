import 'package:engine/engine.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/widgets.dart';

// The ONE place this app talks to Firebase Analytics. Gameplay code calls the
// `analytics` global below and never imports firebase_analytics — that is the
// whole point of the indirection, and it is what CLAUDE.md's Conventions ask
// for ("keep ad and IAP code isolated behind interfaces"; same discipline).
//
// CONSENT (next batch) GATES THIS SURFACE IN ONE PLACE: swap the global to
// NoopAnalyticsService and/or call setAnalyticsCollectionEnabled(false). Do NOT
// gate at the five call sites — a missed one is a silent consent violation.
//
// GA4 PARAMETER TYPES: parameters must be String or num. A bool is NOT a legal
// parameter value and is silently DROPPED, so `is_replay` is sent as an int
// 1/0, not a bool. Anything added here must obey the same rule.
abstract class AnalyticsService {
  Future<void> logGameStarted({
    required Difficulty difficulty,
    required int gridSize,
  });

  Future<void> logGameCompleted({
    required Difficulty difficulty,
    required int gridSize,
    required int elapsedSeconds,
    required int hintsUsed,
    required bool isReplay,
  });

  Future<void> logGameFailed({
    required Difficulty difficulty,
    required int gridSize,
  });

  Future<void> logHintUsed({
    required Difficulty difficulty,
    required int gridSize,
    required int hintsRemaining,
  });

  Future<void> logScreenView(String screenName);
}

// The state before main() wires Firebase up, and the state if Firebase init
// FAILS (firebaseReady == false). Analytics must never be the reason the app
// doesn't start, so every method is a no-op and nothing throws.
class NoopAnalyticsService implements AnalyticsService {
  const NoopAnalyticsService();

  @override
  Future<void> logGameStarted({
    required Difficulty difficulty,
    required int gridSize,
  }) async {}

  @override
  Future<void> logGameCompleted({
    required Difficulty difficulty,
    required int gridSize,
    required int elapsedSeconds,
    required int hintsUsed,
    required bool isReplay,
  }) async {}

  @override
  Future<void> logGameFailed({
    required Difficulty difficulty,
    required int gridSize,
  }) async {}

  @override
  Future<void> logHintUsed({
    required Difficulty difficulty,
    required int gridSize,
    required int hintsRemaining,
  }) async {}

  @override
  Future<void> logScreenView(String screenName) async {}
}

class FirebaseAnalyticsService implements AnalyticsService {
  FirebaseAnalyticsService(this._analytics);

  final FirebaseAnalytics _analytics;

  @override
  Future<void> logGameStarted({
    required Difficulty difficulty,
    required int gridSize,
  }) => _analytics.logEvent(
    name: 'game_started',
    parameters: {'difficulty': difficulty.name, 'grid_size': gridSize},
  );

  @override
  Future<void> logGameCompleted({
    required Difficulty difficulty,
    required int gridSize,
    required int elapsedSeconds,
    required int hintsUsed,
    required bool isReplay,
  }) => _analytics.logEvent(
    name: 'game_completed',
    parameters: {
      'difficulty': difficulty.name,
      'grid_size': gridSize,
      'elapsed_seconds': elapsedSeconds,
      'hints_used': hintsUsed,
      // int, not bool — see the GA4 note at the top of this file.
      'is_replay': isReplay ? 1 : 0,
    },
  );

  @override
  Future<void> logGameFailed({
    required Difficulty difficulty,
    required int gridSize,
  }) => _analytics.logEvent(
    name: 'game_failed',
    parameters: {'difficulty': difficulty.name, 'grid_size': gridSize},
  );

  @override
  Future<void> logHintUsed({
    required Difficulty difficulty,
    required int gridSize,
    required int hintsRemaining,
  }) => _analytics.logEvent(
    name: 'hint_used',
    parameters: {
      'difficulty': difficulty.name,
      'grid_size': gridSize,
      'hints_remaining': hintsRemaining,
    },
  );

  @override
  Future<void> logScreenView(String screenName) =>
      _analytics.logScreenView(screenName: screenName);
}

// Returns null for the HOME route, which suppresses its screen_view.
//
// This is not cosmetic. AuthGate IS the home route ('/'), and it SWAPS its
// child between LoginScreen, the welcome/verification/profile screens, and
// SelectionScreen without ever pushing a route. So '/' does not name one
// screen — it names five, depending on auth state. Logging it would file
// whatever the user is actually looking at under a meaningless '/'. Popping
// back from GameScreen fires didPop on the home route, so this WOULD fire
// routinely.
//
// SelectionScreen therefore logs itself via a RouteAware subscription to
// routeObserver (see its didPush/didPopNext in main.dart). Do not "fix" this by
// mapping '/' to 'selection' — that would mislabel the auth screens as the
// selection screen.
String? _screenNameOrNull(RouteSettings settings) {
  final name = settings.name;
  if (name == null || name == '/') return null;
  return name;
}

// Screen-view logging + RouteAware plumbing. Two SEPARATE objects, both attached
// to MaterialApp.navigatorObservers (see main.dart):
//
//   routeObserver      — the built-in RouteObserver that RouteAware widgets
//                        subscribe to. SelectionScreen is NOT a pushed route
//                        (AuthGate swaps it in as a child of home), so a
//                        NavigatorObserver's didPush never sees it; it subscribes
//                        here and logs itself on didPush/didPopNext instead.
//   screenViewObserver — logs a screen_view for every NAMED pushed/replaced
//                        route, reading the `analytics` global AT CALL TIME so a
//                        consent no-op swap silences it centrally.
//
// Kept SEPARATE (not one class extending RouteObserver) so the built-in
// RouteObserver's RouteAware dispatch is never at the mercy of a forgotten
// super.didPush() call. ScreenViewObserver extends NavigatorObserver, whose
// didPush/didReplace are empty, so it needs no super call.
//
// didReplace is NOT optional: 'game' (when it replaces the loading screen) and
// the post-signup 'welcome' both arrive via pushReplacement, which fires
// didReplace, not didPush.
final RouteObserver<ModalRoute<dynamic>> routeObserver =
    RouteObserver<ModalRoute<dynamic>>();

final ScreenViewObserver screenViewObserver = ScreenViewObserver();

class ScreenViewObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _log(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null) _log(newRoute);
  }

  void _log(Route<dynamic> route) {
    final name = _screenNameOrNull(route.settings);
    if (name != null) analytics.logScreenView(name);
  }
}

// Set once in main(), read everywhere. A mutable top-level global matching the
// app's existing convention (appWallpaperNotifier, authStatusNotifier) rather
// than a DI framework this codebase has never had. Defaults to the no-op, so
// any code path that runs before main() finishes wiring — or when Firebase
// failed to init — is safe by construction.
AnalyticsService analytics = const NoopAnalyticsService();

// Applies the resolved consent booleans to the call-time levers. Called from
// THREE sites so every entry point is symmetric: main()'s launch Phase 1, the
// post-first-frame ATT upgrade (main.dart), and the Settings "Manage consent"
// revoke/grant (settings_screen.dart). A Settings revoke therefore flips BOTH
// analytics AND Crashlytics off live this session — there is no path where one
// is off and the other on by entry point.
//
// Order is load-bearing (the ccd5c99 rule): setConsent -> collection toggles ->
// global assign. traffic_type (setDefaultEventParameters) is set in main()
// BEFORE this runs, so nothing collects unlabeled; the global is assigned LAST,
// so a throw anywhere here leaves it at the fail-closed no-op.
//
// ⚠️ POLICY, pending Amit's ruling: gating Crashlytics (lever c) on ad-consent
// may be over-tight — crash telemetry can often stand on legitimate interest,
// independent of ad/analytics consent. Held FAIL-CLOSED for now. To flip it,
// change the ONE crashlytics gate below to `!kDebugMode` alone; because BOTH the
// launch path and the revoke path go through applyConsent, that single change
// moves launch and revoke together (the whole reason lever c lives here, not in
// main()).
Future<void> applyConsent({
  required bool consentGranted,
  required bool attGranted,
}) async {
  final fa = FirebaseAnalytics.instance;
  // Hoisted so lever (d) below and adPersonalizationAllowed are fed by ONE
  // expression and cannot drift apart. Same split-brain discipline as
  // _clampBudget and the wallpaper default: two consumers of the same rule get
  // the same value by construction, not by both being edited correctly.
  final adPersonalization = consentGranted && attGranted;
  // Google Consent Mode signals — lever (d). Always called (granted OR denied):
  // a denied state sends cookieless pings, which is the point. The three
  // Web-only params (functionality/personalization/security storage) are omitted
  // — no-ops on iOS/Android per firebase_analytics 12.4.3 source.
  // adUserData/adPersonalization additionally require ATT on iOS; attGranted is
  // true/not-applicable on Android.
  await fa.setConsent(
    analyticsStorageConsentGranted: consentGranted,
    adStorageConsentGranted: consentGranted,
    adUserDataConsentGranted: adPersonalization,
    adPersonalizationSignalsConsentGranted: adPersonalization,
  );
  // Lever (c) — Crashlytics collection. See the POLICY note above.
  await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(
    !kDebugMode && consentGranted,
  );
  // Lever (b) — analytics collection.
  await fa.setAnalyticsCollectionEnabled(!kDebugMode && consentGranted);
  // Lever (a) — the global gameplay reads. Fail-closed no-op without consent.
  analytics = consentGranted
      ? FirebaseAnalyticsService(fa)
      : const NoopAnalyticsService();
  // The resolved value the ad layer reads (see adPersonalizationAllowed below).
  // Written LAST, alongside lever (a), so it inherits applyConsent's last-write
  // property exactly: fail-closed at launch (a throw above leaves the false
  // default), but STALE on a revoke if a throw lands before this line. That
  // asymmetry is the batch-3 consent design's, mirrored here deliberately — it
  // is not an ad-batch decision to make, and diverging from lever (a) would be.
  _adPersonalizationAllowed = adPersonalization;
}

// Whether personalized ads may be requested — UMP consent AND (on iOS) ATT,
// which is the same rule lever (d) applies, from the same expression.
//
// Read by the ad layer (ads/ad_service.dart) to set AdRequest.nonPersonalizedAds.
// Written ONLY by applyConsent, so all three of its call sites (launch, the
// post-first-frame ATT grant, and the Settings revoke) move this in lockstep
// with levers (a)-(d) — there is no second source of truth to keep in agreement.
//
// Defaults to FALSE, and that default is load-bearing: applyConsent is called
// only from inside main()'s `if (firebaseReady)` block, so a Firebase init
// failure means consent never resolves at all. Ads still serve in that case —
// they do not need Firebase — and this default is what makes them serve
// NON-personalized rather than optimistically personalized.
bool _adPersonalizationAllowed = false;
bool get adPersonalizationAllowed => _adPersonalizationAllowed;
