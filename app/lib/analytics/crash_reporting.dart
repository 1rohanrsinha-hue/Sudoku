import 'package:firebase_crashlytics/firebase_crashlytics.dart';
// Provides FlutterError AND re-exports PlatformDispatcher from dart:ui — a
// separate dart:ui import here is dead (unnecessary_import).
import 'package:flutter/foundation.dart';

// HANDLER WIRING ONLY. The collection ON/OFF toggle
// (setCrashlyticsCollectionEnabled) now lives in applyConsent
// (analytics_service.dart), consent-gated — so a Settings consent revoke flips
// Crashlytics off LIVE this session, symmetric with analytics, and this function
// no longer touches the flag at all.
//
// Handlers install only when !kDebugMode, for two reasons:
//
// 1. Debug keeps Flutter's normal red-screen/console error behaviour untouched;
//    installing FlutterError.onError would replace it. (Debug also uses the REAL
//    project's native config — the emulator attach only reroutes Auth/Firestore
//    — so recording there would drown real-user crashes, but the collection flag
//    set false by applyConsent in debug is the belt to this braces.)
// 2. It makes the known iOS 26 physical-device DEBUG crash at Firebase init
//    (a Flutter/Dart-VM JIT bug, NOT our code — see CLAUDE.md) a non-event BY
//    CONSTRUCTION.
//
// Because the gate here is !kDebugMode (NOT consent), profile/release always
// have handlers up — so a Settings re-GRANT starts recording immediately with
// no relaunch gap. The consent flag flipped by applyConsent is the single gate:
// a live error is recorded only while that flag is true.
//
// ⚠️ iOS NATIVE crash frames are UNSYMBOLICATED: the dSYM-upload build phase
// lives in project.pbxproj, which is permanently unstaged in this repo, so it
// was deliberately NOT added. Dart errors (both handlers below) carry Dart
// stack traces and are unaffected — only native frames lose their symbols. See
// CLAUDE.md, Phase H; decide before submission.
Future<void> initCrashReporting() async {
  if (kDebugMode) return;
  final crashlytics = FirebaseCrashlytics.instance;

  // Framework errors (build/layout/paint) -> fatal reports.
  FlutterError.onError = crashlytics.recordFlutterFatalError;

  // Everything else that escapes to the platform dispatcher — async errors with
  // no zone handler, errors off the framework's path.
  PlatformDispatcher.instance.onError = (error, stack) {
    crashlytics.recordError(error, stack, fatal: true);
    return true;
  };
}
