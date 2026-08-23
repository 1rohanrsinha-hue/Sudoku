import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, ValueNotifier;
import 'package:in_app_purchase/in_app_purchase.dart';

import '../settings_repository.dart';
import 'iap_ids.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE REMOVE-ADS IAP SERVICE — the single surface that talks to the store.
//
// ⛔ THE INTERFACE IS THE GATE, exactly as AdService's is: UI code calls a
// method here and reads a single entitlement signal (the `adsRemoved` getter in
// ads/ad_service.dart, flipped by commit 4 to read the field this service
// writes). No screen constructs a PurchaseParam, subscribes to purchaseStream,
// or calls buy/restore/complete directly. The plugin's purchase symbols live in
// THIS FILE and nowhere else.
//
// ⭐ STREAM-SHAPED, NOT CALLBACK-SHAPED — the ONE deliberate divergence from the
// AdService idiom, forced by the plugin and named rather than pattern-matched.
// `buyNonConsumable` and `restorePurchases` return WITHOUT the outcome; the
// outcome (purchased / restored / pending / error) arrives asynchronously on a
// broadcast `purchaseStream`, INCLUDING updates from a previous app session at
// startup. So the entitlement cannot be delivered through a method's return the
// way a rewarded ad's onEarned callback is. The service owns an app-lifetime
// subscription established at launch, and the entitlement write happens on
// stream delivery. A UI buy/restore tap is a fire-and-forget INITIATOR; its
// result comes back on the stream, never through its Future.
// ═══════════════════════════════════════════════════════════════════════════

/// The store-facing surface. One implementation talks to the real plugin
/// ([StoreIapService]); the default global is the inert [FakeIapService], so
/// `flutter test` (which never runs `main()`) links the plugin without calling
/// into it, exactly as [FakeAdService] does for ads.
abstract class IapService {
  /// Whether the underlying store can be reached. False means offline or a
  /// device with no store.
  Future<bool> isAvailable();

  /// Kicks off the purchase flow for the Remove-Ads non-consumable. Returns
  /// after DISPATCH, not after outcome: the result lands on the purchase
  /// stream. Never throws to the caller.
  Future<void> buyRemoveAds();

  /// Kicks off a restore of prior purchases. Like [buyRemoveAds], the outcome
  /// (a `restored` entitlement, or nothing) lands on the stream; this Future
  /// completing means the restore was REQUESTED, not that anything was found.
  /// The UI shows a neutral "Restore complete" on this returning, never gated
  /// on an entitlement that may or may not arrive later.
  Future<void> restorePurchases();
}

// ── The inert default ────────────────────────────────────────────────────────
//
// The state before `main()` wires the real service, and the state under
// `flutter test`. Every method is inert: the store is never available, buy and
// restore do nothing, no platform channel is touched. So the entitlement stays
// at its fail-open seed (ads shown) and no test accidentally reaches the store.
class FakeIapService implements IapService {
  const FakeIapService();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<void> buyRemoveAds() async {}

  @override
  Future<void> restorePurchases() async {}
}

/// The global. Defaults to the inert fake; `main()` replaces it with the real
/// service before `runApp`. Matches the `ads` / `analytics` convention exactly
/// — a mutable top-level global, not a DI framework this codebase has never
/// had. Any path that never runs `main()` is inert by construction.
IapService iap = const FakeIapService();

// ═══════════════════════════════════════════════════════════════════════════
// THE ENTITLEMENT — a module-level bool, seeded false, with ONE writer.
//
// ⛔ THE SAME SHAPE AS `_adPersonalizationAllowed` (analytics/analytics_service
// .dart), NOT AdService's instance shape: a private field, a public getter, and
// exactly one function that writes it. `adsRemoved` (ads/ad_service.dart) is
// flipped by commit 4 to read `removeAdsEntitled` below; its six existing read
// sites are untouched, only the getter's body changes.
//
// ⛔ SEED FALSE IS FAIL-OPEN, AND THAT IS THE SAFE DIRECTION. False = ads show.
// The suite never runs the launch load (widget_test pumps SelectionScreen
// directly, never main()), so this must be correct at its declaration for any
// test that mounts a banner. The failure direction is "a paying player briefly
// sees ads until the load resolves", NEVER "the paid tier is given away free".
//
// ⭐ ONE WRITER: [_applyEntitlement]. Both terminal paths — a purchased/restored
// stream delivery AND the launch-time load of the persisted flag — route
// through it. There is no second assignment site.
// ═══════════════════════════════════════════════════════════════════════════

/// How long the launch-time entitlement read may take before the fail-open seed
/// stands. Its own const, beside its user — NOT in main.dart, which would force
/// this service to import the entry point. Private and `_k`-prefixed, matching
/// `_kConsentTimeout` / `_kEmulatorAttachTimeout`.
const _kEntitlementLoadTimeout = Duration(seconds: 2);

bool _removeAdsEntitled = false;

/// Rebuilds any listener (the Settings Remove-Ads row) when the entitlement
/// flips. Set ONLY by [_applyEntitlement], so it inherits the single-writer
/// guarantee: one field, one notifier, one writer. Seeded false to match
/// [_removeAdsEntitled]. ValueNotifier suppresses same-value notifies, so the
/// false->false launch-load and teardown calls are harmless.
final ValueNotifier<bool> removeAdsEntitledListenable = ValueNotifier<bool>(
  false,
);

/// Read by `ads/ad_service.dart`'s `adsRemoved` getter. The single source of
/// truth for whether ads are removed.
bool get removeAdsEntitled => _removeAdsEntitled;

/// The ONE writer. Sets the in-memory field and, when [persist] is true (a real
/// purchase/restore, not the launch re-read of what is already stored),
/// persists it so the entitlement survives relaunch.
Future<void> _applyEntitlement(bool entitled, {required bool persist}) async {
  _removeAdsEntitled = entitled;
  removeAdsEntitledListenable.value = entitled;
  if (persist) {
    // Through the same device-global SettingsRepository the flag is read from
    // at launch, so the field and the persisted value never disagree.
    final repo = SettingsRepository();
    final current = await repo.load();
    await repo.save(current.copyWith(removeAds: entitled));
  }
}

// ── The real service + the app-lifetime subscription ─────────────────────────
//
// ⛔ THE SUBSCRIPTION IS MODULE-LEVEL AND LIVES BESIDE ITS LAYER, matching
// auth/auth_state.dart's — not in a widget's initState, and not in main.dart.
// `initEntitlement()` establishes it (idempotent); `disposeEntitlement()`
// cancels and resets, mirroring `disposeAuthState()`.

StreamSubscription<List<PurchaseDetails>>? _purchaseSubscription;
bool _entitlementInitialized = false;

/// The real store-backed service.
class StoreIapService implements IapService {
  final InAppPurchase _plugin = InAppPurchase.instance;

  @override
  Future<bool> isAvailable() => _plugin.isAvailable();

  @override
  Future<void> buyRemoveAds() async {
    try {
      final response = await _plugin.queryProductDetails({kRemoveAdsProductId});
      if (response.notFoundIDs.contains(kRemoveAdsProductId) ||
          response.productDetails.isEmpty) {
        // ⚠️ THIS IS THE EXPECTED PATH TODAY. No console product exists yet, so
        // the id comes back in notFoundIDs and the tap does nothing visible.
        // That is the shipped-inert state, not a bug.
        debugPrint(
          'Remove-Ads product not found (non-fatal): ${response.notFoundIDs}',
        );
        return;
      }
      final param = PurchaseParam(productDetails: response.productDetails.first);
      // Non-consumable: the outcome lands on the stream, not here.
      await _plugin.buyNonConsumable(purchaseParam: param);
    } catch (e, st) {
      debugPrint('buyRemoveAds threw (non-fatal): $e\n$st');
    }
  }

  @override
  Future<void> restorePurchases() async {
    try {
      // Restores replay on the stream as `restored`; this call only requests.
      await _plugin.restorePurchases();
    } catch (e, st) {
      debugPrint('restorePurchases threw (non-fatal): $e\n$st');
    }
  }
}

/// Establishes the app-lifetime purchase subscription and applies the persisted
/// entitlement at launch. Idempotent. Called by `main()` OUTSIDE every
/// `firebaseReady` guard — an entitlement needs no Firebase, and gating it on
/// Firebase health would show ads to a paying player after an init failure.
///
/// [load] and [purchaseStream] are injectable so the path is drivable under
/// test: `InAppPurchase.instance`'s constructor starts an UNAWAITED connection
/// Future that rejects in-zone under `flutter_test`. ⚠️ Injection makes the
/// subscribe/grant path TESTABLE; it does NOT fix that rejection in production,
/// where `main()` still calls with no argument and still touches the singleton.
Future<void> initEntitlement({
  Future<SettingsData> Function()? load,
  Stream<List<PurchaseDetails>>? purchaseStream,
}) async {
  if (_entitlementInitialized) return;

  // Subscribe FIRST, so a previous-session purchase replayed at startup is
  // caught. Two distinct failure shapes:
  // ⚠️ SYNC: .instance / .purchaseStream / .listen can throw synchronously
  //   (e.g. a missing platform registration). The try below catches it —
  //   fail-open, so an unreachable store does not abort init.
  // ⛔ ASYNC: the singleton's constructor also starts an UNAWAITED connection
  //   Future that rejects AFTER the expression returns. A sync try CANNOT
  //   catch that; injecting [purchaseStream] avoids constructing the singleton
  //   at all, which is a test seam, NOT a production fix.
  try {
    _purchaseSubscription =
        (purchaseStream ?? InAppPurchase.instance.purchaseStream).listen(
          _onPurchaseUpdates,
          onError: (Object error, StackTrace st) {
            debugPrint('purchaseStream error (non-fatal): $error\n$st');
          },
        );
  } catch (error, stackTrace) {
    debugPrint(
      'purchaseStream subscribe failed (non-fatal, fail-open): '
      '$error\n$stackTrace',
    );
  }

  // ⛔ LATCH HERE, not before the subscription: a subscribe throw above leaves
  // this false so a later call retries, while a post-success second call finds
  // it true and no-ops.
  _entitlementInitialized = true;

  // Apply what is already persisted (persist:false — a re-read, not a new
  // record). Bounded and fail-open: a throw or a never-resolve leaves the seed
  // false, so ads show.
  try {
    final settings = await (load ?? SettingsRepository().load)().timeout(
      _kEntitlementLoadTimeout,
    );
    await _applyEntitlement(settings.removeAds, persist: false);
  } catch (error, stackTrace) {
    debugPrint(
      'Entitlement load failed (non-fatal, fail-open): $error\n$stackTrace',
    );
  }
}

/// Cancels the subscription and resets module state. For test teardown and for
/// symmetry with `disposeAuthState()`; production never calls it.
///
/// ⭐ The reset goes THROUGH [_applyEntitlement] (persist:false), not a direct
/// field assignment, so that function stays the SINGLE writer.
Future<void> disposeEntitlement() async {
  await _purchaseSubscription?.cancel();
  _purchaseSubscription = null;
  _entitlementInitialized = false;
  await _applyEntitlement(false, persist: false);
}

/// The stream handler. Delivers entitlement on a purchased/restored update and
/// completes every pending-complete purchase, per the plugin's mandatory
/// `completePurchase` contract (skipping it re-delivers every launch, blocks
/// re-purchase on iOS, and auto-refunds after 3 days on Android).
Future<void> _onPurchaseUpdates(List<PurchaseDetails> purchases) async {
  for (final purchase in purchases) {
    if (purchase.productID != kRemoveAdsProductId) continue;

    if (purchase.status == PurchaseStatus.purchased ||
        purchase.status == PurchaseStatus.restored) {
      // A real grant — persist it so it survives relaunch.
      await _applyEntitlement(true, persist: true);
    } else if (purchase.status == PurchaseStatus.error) {
      debugPrint('Remove-Ads purchase error (non-fatal): ${purchase.error}');
    }
    // pending / canceled: no entitlement change; nothing to do.

    if (purchase.pendingCompletePurchase) {
      await InAppPurchase.instance.completePurchase(purchase);
    }
  }
}
