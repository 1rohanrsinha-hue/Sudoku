import 'package:firebase_crashlytics/firebase_crashlytics.dart';
// Provides FlutterError AND re-exports PlatformDispatcher from dart:ui — a
// separate dart:ui import here is dead (unnecessary_import).
import 'package:flutter/foundation.dart';

// enabled == !kDebugMode. Collection is OFF in debug, deliberately:
//
// 1. Debug builds use the REAL project's native config (the emulator attach
//    only reroutes Auth/Firestore), so debug crashes would upload to the real
//    dashboard and drown the ones from real users.
// 2. It makes the known iOS 26 physical-device DEBUG crash at Firebase init
//    (a Flutter/Dart-VM JIT bug, NOT our code — see CLAUDE.md) a non-event BY
//    CONSTRUCTION rather than by hoping Crashlytics' handlers aren't up yet.
//
// The handlers are only installed when enabled, so debug keeps Flutter's normal
// red-screen/console error behaviour untouched.
//
// ⚠️ iOS NATIVE crash frames are UNSYMBOLICATED: the dSYM-upload build phase
// lives in project.pbxproj, which is permanently unstaged in this repo, so it
// was deliberately NOT added. Dart errors (both handlers below) carry Dart
// stack traces and are unaffected — only native frames lose their symbols. See
// CLAUDE.md, Phase H; decide before submission.
Future<void> initCrashReporting({required bool enabled}) async {
  final crashlytics = FirebaseCrashlytics.instance;
  await crashlytics.setCrashlyticsCollectionEnabled(enabled);
  if (!enabled) return;

  // Framework errors (build/layout/paint) -> fatal reports.
  FlutterError.onError = crashlytics.recordFlutterFatalError;

  // Everything else that escapes to the platform dispatcher — async errors with
  // no zone handler, errors off the framework's path.
  PlatformDispatcher.instance.onError = (error, stack) {
    crashlytics.recordError(error, stack, fatal: true);
    return true;
  };
}
