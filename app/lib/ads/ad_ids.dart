import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

// AdMob identifiers. TWO different things wear the word "id" here and confusing
// them is how you ship a crash or an unserved ad:
//
//   APP ids  — already REAL, and deliberately NOT in this file. They live in the
//              native manifests (ios/Runner/Info.plist GADApplicationIdentifier
//              ~4371483678; android/app/src/main/AndroidManifest.xml
//              com.google.android.gms.ads.APPLICATION_ID ~8446460059), because
//              play-services-ads reads them at PROCESS START, before any Dart
//              runs. Swapped from Google's test app ids to the real ones at
//              547d686 and launch-verified on both platforms.
//   UNIT ids — Google's PUBLIC TEST units, below. The real ad units do not exist
//              in the AdMob console yet, and full serving is gated on payments
//              verification + app-ads.txt on the live company website regardless
//              (CLAUDE.md, Phase H -> PARKED STATE / CRITICAL PATH).
//
// Real App ids in the binary is NOT the same as ads being served. Both are true
// today: the ids are real, the serving is not live.
//
// kUseTestAds is THE SWAP POINT, and it is a documented marker rather than a
// live `kUseTestAds ? testId : realId` ternary ON PURPOSE. The real arm has no
// value to hold today, so a ternary would carry a permanently-dead arm and an
// empty placeholder string past the analyzer, buying nothing. The ternary lands
// in the serving batch, when both arms are real and neither is dead.
const kUseTestAds = true;

// Google's public test banner units, taken from google_mobile_ads 9.0.0's own
// example (example/lib/reusable_inline_example.dart) rather than from memory.
const _testBannerAndroid = 'ca-app-pub-3940256099942544/6300978111';
const _testBannerIos = 'ca-app-pub-3940256099942544/2934735716';

// Google's public test interstitial units, from the same source
// (example/lib/main.dart, the _createInterstitialAd site).
const _testInterstitialAndroid = 'ca-app-pub-3940256099942544/1033173712';
const _testInterstitialIos = 'ca-app-pub-3940256099942544/4411468910';

// Google's public test rewarded units, from the same source
// (example/lib/main.dart, the _createRewardedAd site).
const _testRewardedAndroid = 'ca-app-pub-3940256099942544/5224354917';
const _testRewardedIos = 'ca-app-pub-3940256099942544/1712485313';

// defaultTargetPlatform, NOT dart:io's Platform.isAndroid. This is correctness,
// not style: under flutter_test, Platform reports the HOST (macOS), so
// Platform.isAndroid would be false and the iOS branch would be taken silently.
// The rest of this app already reads defaultTargetPlatform for the same reason
// (main.dart, settings_screen.dart).
bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

String get bannerAdUnitId =>
    _isAndroid ? _testBannerAndroid : _testBannerIos;

String get interstitialAdUnitId =>
    _isAndroid ? _testInterstitialAndroid : _testInterstitialIos;

String get rewardedAdUnitId =>
    _isAndroid ? _testRewardedAndroid : _testRewardedIos;
