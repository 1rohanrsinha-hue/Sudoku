import 'package:engine/engine.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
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

  // A LIST, not a nullable observer, so MaterialApp's call site needs no null
  // handling: empty for the no-op, one observer for the real thing.
  List<NavigatorObserver> get navigatorObservers;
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

  @override
  List<NavigatorObserver> get navigatorObservers => const [];
}

class FirebaseAnalyticsService implements AnalyticsService {
  FirebaseAnalyticsService(this._analytics);

  final FirebaseAnalytics _analytics;

  @override
  late final List<NavigatorObserver> navigatorObservers = [
    FirebaseAnalyticsObserver(
      analytics: _analytics,
      nameExtractor: _screenNameOrNull,
    ),
  ];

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
// SelectionScreen therefore logs itself explicitly (see its initState). Do not
// "fix" this by mapping '/' to 'selection' — that would mislabel the auth
// screens as the selection screen.
String? _screenNameOrNull(RouteSettings settings) {
  final name = settings.name;
  if (name == null || name == '/') return null;
  return name;
}

// Set once in main(), read everywhere. A mutable top-level global matching the
// app's existing convention (appWallpaperNotifier, authStatusNotifier) rather
// than a DI framework this codebase has never had. Defaults to the no-op, so
// any code path that runs before main() finishes wiring — or when Firebase
// failed to init — is safe by construction.
AnalyticsService analytics = const NoopAnalyticsService();
