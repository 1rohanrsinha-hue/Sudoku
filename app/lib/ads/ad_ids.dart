import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

// AdMob identifiers. TWO different things wear the word "id" here and confusing
// them is how you ship a crash or an unserved ad:
//
//   APP ids  — NOT in this file. They live in the native manifests
//              (ios/Runner/Info.plist GADApplicationIdentifier ~4371483678;
//              android/app/src/main/AndroidManifest.xml
//              com.google.android.gms.ads.APPLICATION_ID ~8446460059), because
//              play-services-ads reads them at PROCESS START, before any Dart
//              runs. They are ~-separated (ca-app-pub-…~…). Swapped to the real
//              ones at 547d686 and launch-verified on both platforms.
//   UNIT ids — below, /-separated (ca-app-pub-…/…), one per format per platform.
//
// These are Splendid Sudoku's REAL production unit ids (AdMob units created
// 2026-08 under the two real Splendid apps — the iOS three under ~4371483678,
// the Android three under ~8446460059, each format confirmed against its own
// implementation guide in the console). Both id classes are now real: this file
// previously carried Google's PUBLIC TEST units and said the real ones did not
// exist yet, which the console work made false.
//
// ⚠️ REAL IDS ARE STILL NOT SERVED ADS. Full serving remains gated on payments
// verification + app-ads.txt on the live company website (CLAUDE.md, Phase H ->
// PARKED STATE / CRITICAL PATH). A real id in the binary and a filled ad
// request are different claims; only the first is true today.
//
// ⚠️ THE PUBLISHER PREFIX 8075481873387173 IS SHARED WITH KILLER SUDOKU — same
// AdMob account, different apps. What makes these Splendid's is the per-app
// SUFFIX, not the prefix. Do NOT "correct" the shared prefix to make the two
// repos differ; they are supposed to match there.
//
// ⚠️ FORMAT AND PLATFORM ARE NOT CHECKABLE BY THE COMPILER. A banner id sitting
// in an interstitial const builds clean, requests clean, and serves the wrong
// format — no error at build time or runtime. The pairing below is the only
// thing enforcing it; verify against the console, never by eye.
const _bannerAndroid = 'ca-app-pub-8075481873387173/4198292502';
const _bannerIos = 'ca-app-pub-8075481873387173/1955272548';

const _interstitialAndroid = 'ca-app-pub-8075481873387173/7151758903';
const _interstitialIos = 'ca-app-pub-8075481873387173/8481257646';

const _rewardedAndroid = 'ca-app-pub-8075481873387173/1724277600';
const _rewardedIos = 'ca-app-pub-8075481873387173/4389864197';

// defaultTargetPlatform, NOT dart:io's Platform.isAndroid. This is correctness,
// not style: under flutter_test, Platform reports the HOST (macOS), so
// Platform.isAndroid would be false and the iOS branch would be taken silently.
// The rest of this app already reads defaultTargetPlatform for the same reason
// (main.dart, settings_screen.dart).
bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

String get bannerAdUnitId =>
    _isAndroid ? _bannerAndroid : _bannerIos;

String get interstitialAdUnitId =>
    _isAndroid ? _interstitialAndroid : _interstitialIos;

String get rewardedAdUnitId =>
    _isAndroid ? _rewardedAndroid : _rewardedIos;
