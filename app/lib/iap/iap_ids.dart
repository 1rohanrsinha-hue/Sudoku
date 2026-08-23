// The Remove-Ads IAP product identifier.
//
// ⛔ ONE FLAT STRING, BOTH PLATFORMS, NOT bundle-rooted and NOT platform-split.
// Unlike the ad UNIT ids (ads/ad_ids.dart), a store PRODUCT id is chosen freely
// and the same string is registered in BOTH App Store Connect and Play Console,
// so there is no `defaultTargetPlatform` split here. It is deliberately NOT the
// reverse-DNS `com.sarus.sudokuApp.remove_ads` form: that shape looks
// bundle-rooted and would invite a later "fix" to match one platform's bundle
// id (iOS `com.sarus.sudokuApp` and Android `com.sarus.sudoku_app` genuinely
// differ), so a flat name carries no such implication.
//
// ⚠️ THE PREFIX IS `splendid_`, NOT the `sudoku_` of this app's prefs keys, AND
// THAT MISMATCH IS DELIBERATE. shared_preferences keys are per-app sandboxed,
// so `sudoku_setting_*` cannot collide with anything. Store product ids are
// not: Killer and Splendid publish under one console, where `sudoku_remove_ads`
// would be ambiguous between two sudoku apps. Killer's is `killer_remove_ads`;
// this one is its parallel, and the two must never be confused for each other
// or reused across the apps.
//
// ⚠️ THIS EXACT STRING MUST MATCH the product created in App Store Connect, in
// Play Console, and in any `.storekit` local-test config. A mismatch means
// `queryProductDetails` returns it in `notFoundIDs` and the purchase never
// offers. There is ONE source of truth for the string, and it is here.
//
// ⛔ IRREVERSIBLE ONCE A CONSOLE PRODUCT EXISTS. Neither store lets a product
// id be renamed or reused after creation.
const String kRemoveAdsProductId = 'splendid_remove_ads';
