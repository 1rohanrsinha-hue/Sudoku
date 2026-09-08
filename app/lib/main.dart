import 'dart:async';
import 'dart:math';
import 'dart:ui';
import 'package:audioplayers/audioplayers.dart';
import 'package:confetti/confetti.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show
        defaultTargetPlatform,
        kDebugMode,
        kProfileMode,
        TargetPlatform,
        visibleForTesting;
import 'package:engine/engine.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ads/ad_frequency.dart';
import 'ads/ad_service.dart';
import 'ads/banner_ad_slot.dart';
import 'iap/iap_service.dart';
import 'auth/firebase_options_dev.dart';
import 'firebase_options.dart';
import 'auth/auth_gate.dart';
import 'auth/auth_state.dart';
import 'analytics/analytics_service.dart';
import 'analytics/crash_reporting.dart';
import 'app_background.dart';
import 'stats_repository.dart';
import 'stats_screen.dart';
import 'settings_repository.dart';
import 'settings_screen.dart';
import 'game_state_repository.dart';
import 'persisted_game_state.dart';
import 'app_theme.dart';
import 'puzzle_loading.dart';
import 'puzzle_pool.dart';
import 'rules_screen.dart';
import 'difficulty_parsing.dart';
import 'uid_migration.dart';
import 'user_scope.dart';

final _themeModeNotifier = ValueNotifier<ThemeMode>(ThemeMode.light);
const _lightControlGray = Color(0xFFD0D0D0);
const _pauseOverlayTint = Color(0x4D000000);

// Cap on the debug-only Auth emulator attach in main(). Generous on purpose: a
// reachable emulator attaches in milliseconds, so this only ever elapses when
// the emulator is unreachable — and there it is a launch delay, not a launch
// failure, which is the entire point. See the attach site for why a plain
// try/catch does not cover this.
const _kEmulatorAttachTimeout = Duration(seconds: 5);

// Cap on the UMP consent-info network round-trip in main(). MUST bound the
// await: requestConsentInfoUpdate fetches over the network and can HANG (not
// throw) when unreachable — and this runs before runApp, so an unbounded await
// is the black-screen-before-first-frame hazard (same shape as the emulator
// attach above). On timeout we fail closed (consent denied) and launch anyway,
// which also honours "ads must never block or degrade play" when offline.
const _kConsentTimeout = Duration(seconds: 5);

// AssetSource paths are relative to the 'assets/' prefix audioplayers applies,
// so this resolves to assets/sounds/applause.mp3. The file itself is supplied
// separately — see assets/sounds/README.md. Until it lands, play() throws and
// _playApplause swallows it, so the win flow is unaffected.
const _kApplauseAsset = 'sounds/applause.mp3';

// False only if configuring the silent-switch-respecting audio session failed
// (see main()). Gates playback: better silent than loud over a muted phone.
bool _audioSessionReady = true;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Firebase init runs unconditionally in all modes (behind firebaseReady):
  // AuthGate is the app's front door and needs Firebase everywhere, not just
  // debug.
  //
  // On iOS and Android the native GoogleService-Info.plist / google-services.
  // json AUTO-INITIALIZE the [DEFAULT] app before main() runs (iOS from the
  // plist, Android via firebase-common's FirebaseInitProvider). So a default
  // app usually already exists here, and calling initializeApp(options:) again
  // throws [core/duplicate-app] — which, swallowed as "non-fatal", would leave
  // firebaseReady false, skip initAuthState(), and hang AuthGate on its loader
  // at unknown forever. Two layers handle this: (1) a Firebase.apps.isEmpty
  // fast-path that skips re-init when the native app is already visible (e.g.
  // hot restart), and (2) — because iOS's native auto-init is ASYNC and can
  // land between that check and our initializeApp, losing the race — a catch
  // that treats a 'duplicate-app' error as success, since it means [DEFAULT]
  // already exists. Explicit init only actually runs where there's no native
  // auto-init at all (tests / web / desktop).
  //
  // Options apply ONLY to that explicit-init fallback. The native auto-init
  // always uses the real project (from the plist/json), so in debug the
  // [DEFAULT] app is the real project, NOT devFirebaseOptions — but the
  // emulator attach below force-routes ALL Auth/Firestore traffic to localhost
  // regardless of project, so debug still exercises the emulator (just
  // namespaced under the real project id instead of demo-sudoku-app).
  // devFirebaseOptions therefore only takes effect as an offline-safe fallback
  // on a no-native-config platform.
  //
  // Wrapped in try/catch: a genuine init failure must never crash launch —
  // worst case Firebase doesn't init and authStatusNotifier stays at unknown
  // (initAuthState is guarded below).
  var firebaseReady = false;
  try {
    if (Firebase.apps.isEmpty) {
      final options = kDebugMode
          ? devFirebaseOptions
          : DefaultFirebaseOptions.currentPlatform;
      await Firebase.initializeApp(options: options);
    }
    firebaseReady = true;
  } on FirebaseException catch (e, st) {
    // 'duplicate-app' means [DEFAULT] already exists — Firebase IS initialized.
    // iOS's native auto-init (async FirebaseApp.configure from the plist) can
    // complete AFTER the isEmpty check but BEFORE our initializeApp, so the
    // guard can lose that race and this throws anyway. That's the SUCCESS
    // state, not a failure: mark ready so initAuthState() still runs (the
    // emulator attach below then binds the existing [DEFAULT] app as usual).
    // Any OTHER FirebaseException is a genuine init failure — left non-fatal.
    if (e.code == 'duplicate-app') {
      firebaseReady = true;
    } else {
      debugPrint('Firebase init failed (non-fatal): $e\n$st');
    }
  } catch (e, st) {
    debugPrint('Firebase init failed (non-fatal): $e\n$st');
  }

  if (firebaseReady && kDebugMode) {
    try {
      // Firestore FIRST: useFirestoreEmulator is synchronous — it only writes
      // settings, it cannot block — so doing it here keeps Firestore pointed at
      // the emulator even when the Auth attach below times out.
      FirebaseFirestore.instance.useFirestoreEmulator(emulatorHost, 8080);
      // useAuthEmulator's await is a genuine launch hazard, and the try/catch
      // wrapping it does NOT cover the failure that actually happens: when the
      // emulator refuses the connection, the native call HANGS rather than
      // throwing, and a hang is not a throw. main() then never returns, runApp
      // is never called, and you get a bare black activity with no Flutter
      // frame and no error in the log — no wallpaper, no splash, nothing.
      //
      // Seen for real on the Android emulator: the Firebase emulators default
      // to binding localhost, the Android emulator reaches the host Mac via
      // 10.0.2.2, and a loopback-bound service refuses that as an external
      // connection. (Fixed properly by "host": "0.0.0.0" in firebase.json —
      // this timeout is the belt to that braces.) It also fires for the much
      // more ordinary case of simply forgetting to start the emulators.
      //
      // The timeout degrades that to "Firebase unreachable, app still
      // launches": AuthGate falls through to LoginScreen and sign-in fails with
      // a visible network error, which is a debuggable state. Timing out does
      // not cancel the underlying native call — it abandons it — but a late
      // completion lands on an already-completed future and is discarded, so
      // there is no unhandled-error path here.
      //
      // Debug-only: release never attaches an emulator at all.
      await FirebaseAuth.instance
          .useAuthEmulator(emulatorHost, 9099)
          .timeout(_kEmulatorAttachTimeout);
    } on TimeoutException catch (e, st) {
      debugPrint(
        'Firebase Auth emulator attach timed out after '
        '${_kEmulatorAttachTimeout.inSeconds}s — is the emulator running, and '
        'is it bound to 0.0.0.0? Continuing without it (non-fatal): $e\n$st',
      );
    } catch (e, st) {
      debugPrint('Firebase emulator connect failed (non-fatal): $e\n$st');
    }
  }

  // Ordering contract (see auth_state.dart): initAuthState() must run after
  // Firebase.initializeApp() (and useAuthEmulator in dev) completes.
  // Guarded on firebaseReady since authStateChanges() throws if Firebase
  // never initialized.
  if (firebaseReady) initAuthState();

  if (firebaseReady) {
    // Analytics, Crashlytics, and ads/analytics tracking all wait on the user's
    // consent, resolved HERE before runApp so no tracking fires ahead of it.
    // GA4 has no delete — a poisoned property cannot be cleaned up — so every
    // lever below fails CLOSED.
    //
    // NOTE the !kDebugMode gates do NOT fully seal the property: PROFILE is
    // kDebugMode == false, so profile builds — which is how this app is verified
    // on device on BOTH platforms — DO write to real GA4. A console-side
    // internal-traffic filter covers that, and has its own fragility. See
    // CLAUDE.md, Phase H.

    // Fail-closed defaults, declared OUTSIDE both trys so a throw/timeout in
    // either leaves them safe. attGranted is not-applicable on Android (no ATT),
    // so it starts true there; only iOS gates ad consent on it.
    var consentGranted = false;
    var attGranted = defaultTargetPlatform != TargetPlatform.iOS;

    // CONSENT TRY — its own try. A UMP failure/timeout must NOT bleed into the
    // analytics catch, and must NEVER hang before runApp (see _kConsentTimeout).
    try {
      final params = ConsentRequestParameters(
        // Debug-only: force the EEA form so the flow can be exercised. It only
        // applies to a REGISTERED test device — UMP prints the device's hashed
        // id to the log on first run; paste it into testIdentifiers to actually
        // see the form. Empty until then (an invented id does nothing).
        consentDebugSettings: kDebugMode
            ? ConsentDebugSettings(
                debugGeography: DebugGeography.debugGeographyEea,
                testIdentifiers: const [], // TODO(rohan): device hash from first-run log
              )
            : null,
      );
      // requestConsentInfoUpdate is callback-based; bridge it to a Future so it
      // can be timeout-bounded. Guard both listeners against double-completion.
      final completer = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        params,
        () {
          if (!completer.isCompleted) completer.complete();
        },
        (FormError e) {
          if (!completer.isCompleted) completer.completeError(e);
        },
      );
      await completer.future.timeout(_kConsentTimeout);
      await ConsentForm.loadAndShowConsentFormIfRequired((FormError? e) {
        if (e != null) {
          debugPrint('UMP consent form dismissed with error: ${e.message}');
        }
      });
      final status = await ConsentInformation.instance.getConsentStatus();
      consentGranted = status == ConsentStatus.obtained;
    } catch (e, st) {
      // Fail closed: consentGranted stays false. Own debugPrint, distinct from
      // the analytics catch, so a UMP failure and an analytics-init failure are
      // never confused in the log.
      debugPrint(
        'UMP consent resolution failed (non-fatal, fail-closed): $e\n$st',
      );
    }

    // ANALYTICS TRY — consumes the booleans. The ccd5c99 order is preserved
    // across the applyConsent boundary: traffic_type (here) is awaited BEFORE
    // applyConsent's setAnalyticsCollectionEnabled and its global assign.
    try {
      // Handler wiring only — the collection flag is owned by applyConsent
      // (lever c), so Crashlytics flips off live on a Settings revoke.
      await initCrashReporting();
      // Marks PROFILE-build events as internal so a GA4 data filter can exclude
      // them from the real property. Profile is the culprit: debug collects
      // nothing, release must never set this, and profile is both kDebugMode ==
      // false (so it DOES collect) and exactly how this app is device-verified.
      // kProfileMode is automatic and cannot be forgotten the way a hand-flipped
      // const would be. Must be an EVENT parameter (the GA4 filter cannot read a
      // user-scoped dimension) and must be set BEFORE applyConsent enables
      // collection, so nothing collects unlabeled. (first_open/session_start
      // fire before Dart runs and may land unlabeled — small residue, expected.)
      if (kProfileMode) {
        await FirebaseAnalytics.instance.setDefaultEventParameters(const {
          'traffic_type': 'internal',
        });
      }
      // Phase 1: ad params computed from attGranted, which is still false on iOS
      // here (ATT is not asked until after the first frame — see below).
      await applyConsent(consentGranted: consentGranted, attGranted: attGranted);
    } catch (e, st) {
      // Non-fatal, same posture as Firebase init above: telemetry must never be
      // the reason the app fails to launch. `analytics` stays the no-op.
      debugPrint('Analytics/Crashlytics init failed (non-fatal): $e\n$st');
    }

    // ATT — Phase 2, iOS only, AFTER the first frame. ATT no-ops if the app is
    // not yet active, so it CANNOT run in main() before runApp. On grant,
    // re-apply to upgrade adUserData/adPersonalization (setConsent is built for
    // repeat calls). ⚠️ ATT also no-ops silently AND Apple rejects the build
    // until NSUserTrackingUsageDescription is added to Info.plist (separate
    // follow-up) — so device ATT verification is pending that key.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final status =
            await AppTrackingTransparency.requestTrackingAuthorization();
        if (status == TrackingStatus.authorized) {
          attGranted = true;
          await applyConsent(
            consentGranted: consentGranted,
            attGranted: attGranted,
          );
        }
      });
    }
  }

  // Ads — the single assignment site for the `ads` global, and the SDK's first
  // and only init call.
  //
  // Deliberately OUTSIDE the `if (firebaseReady)` block above. Ads do not need
  // Firebase, and gating them on it would make adPersonalizationAllowed's
  // fail-closed default unreachable: Firebase dies -> the whole UMP block is
  // skipped -> consent never resolves -> the default (false) stands -> ads still
  // serve, NON-personalized. That is the intended degradation, and it only works
  // if init runs out here.
  //
  // NOT awaited. An unbounded await before runApp is this project's documented
  // black-screen hazard (see _kConsentTimeout, and the useAuthEmulator hang that
  // *hangs* rather than throws, so its try/catch never fires). initialize() is
  // fire-and-forget; GoogleAdService.loadBanner awaits the stored Future itself,
  // so no ad can be requested before the SDK is up.
  //
  // The ccd5c99 ordering rule is untouched by construction: this adds nothing to
  // the setDefaultEventParameters -> setAnalyticsCollectionEnabled -> global
  // assign chain, and sits after the whole block that contains it.
  ads = GoogleAdService();
  unawaited(ads.initialize());

  // The Remove-Ads entitlement — the single assignment site for the `iap`
  // global, and the one call that establishes the app-lifetime purchase
  // subscription.
  //
  // ⛔ DELIBERATELY OUTSIDE `if (firebaseReady)`, for a different reason than
  // ads above. An entitlement needs no Firebase at all: it is persisted in the
  // device-global SettingsRepository, not in any uid-scoped store, precisely
  // because a purchase belongs to the store account rather than the Firebase
  // uid. Gating it on Firebase health would show ads to a player who had paid
  // to remove them whenever Firebase init failed — the worst possible
  // degradation direction for a paid feature.
  //
  // NOT awaited, same black-screen hazard as ads.initialize(). initEntitlement
  // subscribes first and then reads the persisted flag under its own bounded,
  // fail-open timeout; until it resolves the entitlement sits at its false
  // seed, so ads show. A paying player briefly seeing ads is the acceptable
  // direction; the paid tier being given away free is not.
  iap = StoreIapService();
  unawaited(initEntitlement());

  // MUST be set before any AudioPlayer is created, and is the whole reason the
  // win applause honours the iOS silent switch.
  //
  // audioplayers defaults to respectSilence: false, which maps to the iOS
  // AVAudioSession `playback` category — that category deliberately IGNORES the
  // silent switch, so a muted phone would still clap out loud in a quiet room.
  // respectSilence: true maps to `ambient` instead: silenced by the hardware
  // switch, and mixable, so it also stops us from killing whatever music or
  // podcast the player already had running. Do not "simplify" this away.
  try {
    await AudioPlayer.global.setAudioContext(
      AudioContextConfig(respectSilence: true).build(),
    );
  } catch (e, st) {
    // Non-fatal, and deliberately so: audio is a garnish. If the session can't
    // be configured we would rather ship a game with no applause than a game
    // that won't launch — but we must NOT fall through to a default context
    // that plays through silent mode, so _playApplause stays gated on this
    // having succeeded.
    _audioSessionReady = false;
    debugPrint('Audio session config failed (non-fatal): $e\n$st');
  }

  // One-time uid -> guest data migration for the requireAuth flip. MUST run
  // before the first uid-scoped repository read, which is
  // SelectionScreen.initState's GameStateRepository(_scope).load() — so
  // anywhere before runApp qualifies, and here it shares the SharedPreferences
  // instance that SettingsRepository is about to open anyway. Awaited (not
  // unawaited) precisely because the ordering against that first read is the
  // whole point.
  //
  // Not a black-screen hazard despite being an await before runApp: this is a
  // local platform channel with no network call in it, unlike the two awaits
  // that earned that warning (useAuthEmulator, which HANGS rather than throws
  // when the emulator is unreachable, and the UMP consent round-trip). It also
  // cannot throw — migrateUidDataToGuest swallows everything by contract.
  await migrateUidDataToGuest(await SharedPreferences.getInstance());

  final settings = await SettingsRepository().load();
  _themeModeNotifier.value = settings.darkMode
      ? ThemeMode.dark
      : ThemeMode.light;
  appWallpaperNotifier.value = AppWallpaper.fromStorageKey(settings.wallpaper);
  runApp(const SudokuApp());
}

class _GameSnapshot {
  final Board board;
  final List<List<Set<int>>> notes;
  const _GameSnapshot(this.board, this.notes);
}

class SudokuApp extends StatelessWidget {
  const SudokuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeModeNotifier,
      builder: (context, themeMode, _) => ValueListenableBuilder<AppWallpaper>(
        valueListenable: appWallpaperNotifier,
        builder: (context, wallpaper, _) {
          final active = wallpaper != AppWallpaper.none;
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            // Two observers, ALWAYS attached (not gated on the no-op): a consent
            // swap of the `analytics` global silences logging at call time, not by
            // detaching. routeObserver drives RouteAware — SelectionScreen is an
            // AuthGate swapped child, not a pushed route, so it logs itself via a
            // subscription; screenViewObserver logs screen_view for every NAMED
            // pushed/replaced route. See analytics_service.dart.
            navigatorObservers: [routeObserver, screenViewObserver],
            theme: active ? AppTheme.wallpaper : AppTheme.light,
            darkTheme: active ? AppTheme.wallpaper : AppTheme.dark,
            themeMode: active ? ThemeMode.dark : themeMode,
            home: const AuthGate(),
          );
        },
      ),
    );
  }
}

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.config,
    required this.targetDifficulty,
    this.resumeFrom,
    this.pregenerated,
    this.hintBudget = 3,
    this.mistakeLimit = 3,
  });

  final GridConfig config;
  final Difficulty targetDifficulty;
  final PersistedGameState? resumeFrom;

  /// A puzzle already generated (typically on a background isolate — see
  /// puzzle_loading.dart) before this screen was pushed. When present,
  /// _initFresh uses it directly instead of generating synchronously.
  final DifficultyResult? pregenerated;

  /// Budgets for a FRESH game, resolved from settings by the caller
  /// (SelectionScreen._onPlay) and passed in — NOT read here, since _initFresh
  /// runs synchronously in initState and would race an async settings load.
  /// Ignored on the resume path: _restoreFromSnapshot takes both from the
  /// snapshot so a resumed game keeps the budget it started with.
  final int hintBudget;
  final int mistakeLimit;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final GridConfig _config;
  late Board _puzzle;
  late Board _solution;
  late List<List<bool>> _isGiven;
  late List<List<Set<int>>> _notes;
  (int, int)? _selected;
  bool _notesMode = false;
  bool _sameNumberHighlight = true;
  bool _timerVisible = true;
  bool _completed = false;
  bool _failed = false;
  // True only for a re-run of a puzzle the player has ALREADY seen — the
  // game-over dialog's "Play this again". Such a run records started/completed
  // normally but can NEVER set a best time (see _checkWin): the board is known,
  // so the time is not earned. This is also why the WIN dialog deliberately has
  // no replay button — a replay after a win is a memorisation run.
  //
  // AUDITABILITY: TWO legitimate write sites, both correct — the gameplay
  // assignment in _onResetGame's setState (from its asReplay arg) AND the
  // restore in _restoreFromSnapshot (from snap.isReplay). Consumed for the
  // best-time DECISION in exactly ONE place (_checkWin's eligibleForBestTime);
  // _saveGame also reads it, but only to serialize it (v4). A THIRD write site
  // is the smell — same discipline as _profileCheck's ??= in auth_gate.dart.
  // Note _onResetGame with asReplay:false (Settings > Reset current game) CLEARS
  // it, which is correct: reset is a fresh attempt, not a replay, and a stale
  // true would silently bar a best time.
  //
  // PERSISTED as of schema v4: PersistedGameState carries an isReplay field,
  // written in _saveGame and read back in _restoreFromSnapshot — so a replay
  // that is backgrounded and resumed comes back AS a replay and still cannot set
  // a best time. This closes the resumed-replay gap that was accepted under v3.
  bool _isReplay = false;
  bool _isNewBestTime = false;
  bool _paused = false;
  bool _gameStarted = false;
  bool _showErrors = true;
  bool _soundEnabled = true;
  late Difficulty _difficulty;
  int _boardVersion = 0;
  final Random _rng = Random();
  final _puzzleService = PuzzleService();
  int _mistakeCount = 0;
  int _mistakeLimit = 3;
  int _hintsRemaining = 3;
  int _hintBudget = 3;
  // Hints earned from rewarded ads this game. Counts UP and is never spent —
  // _hintsRemaining is what a hint spends. It exists so _checkWin can derive
  // hintsUsed accurately once _hintsRemaining can exceed _hintBudget: the old
  // (_hintBudget - _hintsRemaining) went NEGATIVE the moment a grant pushed the
  // count above the budget. Persisted at schema v5 (a hint granted before
  // backgrounding must still count at completion).
  int _hintsGranted = 0;
  // The per-game ceiling on ad-granted hints. Without it the offer is
  // UNLIMITED: nothing stops a player watching rewarded ads back-to-back until
  // the board is effectively solved for them, which makes the hint budget (and
  // the mistake limit it partners) meaningless. Keyed on _hintsGranted, which is
  // persisted at schema v5 — so the cap survives a resume and cannot be farmed
  // by backgrounding. Resets to 0 with _hintsGranted on a fresh game and a
  // reset, so it is genuinely per-game.
  static const _kMaxRewardedHintsPerGame = 2;
  Duration _elapsedAtRestore = Duration.zero;

  late Stopwatch _stopwatch;
  Timer? _ticker;
  // True from just before a rewarded ad is handed to the SDK until it is off
  // screen. Deliberately NOT _paused: that flag drives the anti-cheat overlay
  // and blocks digit entry, neither of which belongs on a player who chose to
  // watch an ad — they would come back to a "Tap to resume" wall they never
  // asked for. This one only freezes the clock, and suppresses the lifecycle
  // auto-pause (see didChangeAppLifecycleState).
  bool _rewardedAdShowing = false;

  final List<_GameSnapshot> _undoStack = [];
  final List<_GameSnapshot> _redoStack = [];

  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnimation;
  late final ConfettiController _confettiController;
  late final AudioPlayer _applausePlayer;
  (int, int)? _shakingCell;

  @override
  void initState() {
    super.initState();
    _config = widget.config;
    if (widget.resumeFrom != null) {
      if (!_restoreFromSnapshot(widget.resumeFrom!)) {
        unawaited(GameStateRepository(currentUserScope()).clear());
        _initFresh();
      }
    } else {
      _initFresh();
    }
    _shakeController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _shakeAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 6.0), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 6.0, end: -6.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -6.0, end: 3.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 3.0, end: -2.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -2.0, end: 0.0), weight: 1),
    ]).animate(_shakeController);
    _confettiController = ConfettiController(
      duration: const Duration(seconds: 3),
    );
    // Applause is scoped to the game screen: leaving mid-clap (New Game, or
    // backing out of a won board) disposes the player and cuts the sound, which
    // is what you want — it should never outlive the confetti that prompted it.
    _applausePlayer = AudioPlayer()..setReleaseMode(ReleaseMode.stop);

    SettingsRepository().load().then((s) {
      if (mounted) {
        setState(() {
          _timerVisible = s.timerVisible;
          _sameNumberHighlight = s.sameNumberHighlight;
          _showErrors = s.showErrors;
          _soundEnabled = s.soundEnabled;
        });
      }
    });
    WidgetsBinding.instance.addObserver(this);

    // Bank the exit interstitial now, at game START, so it is ready long before
    // the game ends and the show is instant. A game starting means an exit is
    // coming; a player who never starts one never costs a request. Loading is
    // NOT showing, so this does not touch "never on app launch before any user
    // action" — the only show-trigger is a played game ending
    // (_maybeShowExitInterstitial).
    //
    // Unawaited and un-guarded: it touches no context and no setState (same
    // shape as _maybeRefillPool), and preloadInterstitial never throws. One
    // preload site is enough — the service nulls its banked ad on show, so the
    // NEXT game's initState re-banks. A replay right after a shown ad finds
    // nothing banked, which the 3-minute cap would have blocked anyway.
    if (!adsRemoved) unawaited(ads.preloadInterstitial());

    // ⚠️ NOT gated on adsRemoved, unlike the interstitial one line above — and
    // the difference is the point, not an oversight. Remove-Ads kills banner and
    // interstitial; REWARDED REMAINS opt-in, so a player who paid can still
    // choose to watch one for a hint. See the carve-out note in ad_service.dart.
    //
    // setState on completion so the offer button un-greys the moment an ad
    // lands: this resolves AFTER the first build, so without the rebuild the
    // button would sit disabled until some unrelated setState happened to fire.
    //
    // Capped-out games skip the request entirely — efficiency, not correctness
    // (the button is greyed by the cap either way). This matters most on the
    // RESUME path: _restoreFromSnapshot can hydrate _hintsGranted straight to
    // the cap, so without this gate every resume of a maxed-out game would bank
    // an ad the player can never watch.
    if (_hintsGranted < _kMaxRewardedHintsPerGame) {
      unawaited(_preloadRewarded());
    }
  }

  Future<void> _preloadRewarded() async {
    await ads.preloadRewarded();
    if (mounted) setState(() {});
  }

  // The reward grant. Called ONLY from inside onUserEarnedReward (see
  // showRewardedIfReady) — never on show, never on dismiss. A player who opens
  // the ad and backs out early earns nothing, enforced by the plugin's own event
  // separation rather than by a guard here.
  //
  // _hintsGranted counts UP beside _hintsRemaining and is never spent: it is
  // what keeps _checkWin's hintsUsed honest once the count can exceed the
  // budget. Increment BOTH or the derivation silently breaks.
  void _onRewardEarned() {
    if (!mounted) return;
    // Defense in depth against the per-game cap, mirroring _onHint's own
    // `if (_hintsRemaining <= 0) return;` — that guard is also redundant with a
    // disabled button, and is there for the same reason: the counter's ceiling
    // is enforced where the counter is mutated, not only where it is offered.
    if (_hintsGranted >= _kMaxRewardedHintsPerGame) return;
    setState(() {
      _hintsRemaining++;
      _hintsGranted++;
    });
    _saveGame();
  }

  Future<void> _onWatchAdForHint() async {
    // Freeze the clock BEFORE the ad goes up. The player is being shown an ad we
    // offered; charging them elapsed time for taking it would penalise using the
    // feature, and best times are what that time feeds.
    //
    // ⚠️ The un-freeze CANNOT hang off this await. showRewardedIfReady resolves
    // on DISPATCH — while the ad is still on screen — so resuming after the
    // await would resume mid-ad and defeat the whole point. It hangs off
    // onDismissed instead, plus the two backstops noted in
    // _resumeAfterRewardedAd.
    _rewardedAdShowing = true;
    _stopwatch.stop();
    _ticker?.cancel();
    _ticker = null;

    final dispatched = await ads.showRewardedIfReady(
      onEarned: _onRewardEarned,
      // Fires on dismissal (reward earned OR bailed out early — both end here)
      // and on failure-to-show. This is the real "ad is off screen" moment.
      onDismissed: _resumeAfterRewardedAd,
    );
    // A false return means nothing was dispatched, so onDismissed will never
    // fire and cleanup is ours (the interface says so explicitly). Without this
    // the clock would stay frozen forever on a no-ad-banked or show-threw tap.
    if (!dispatched) _resumeAfterRewardedAd();

    // Re-bank for the next one regardless of whether a reward was earned — the
    // ad is spent either way (one-shot). The setState inside re-greys the button
    // until a new ad lands, so it always reflects real availability. Skipped
    // once the cap is reached: the second grant is the last, and banking a third
    // ad nobody can watch is a request for nothing.
    if (_hintsGranted < _kMaxRewardedHintsPerGame) {
      unawaited(_preloadRewarded());
    }
  }

  // Releases the ad-only clock freeze. Reachable from THREE places — the
  // onDismissed callback (primary), the false-return path in
  // _onWatchAdForHint, and the lifecycle backstop — because a rewarded ad has
  // more than one way to end and a missed release strands the timer for the
  // rest of the game, which is worse than the bug this whole path fixes.
  //
  // ⚠️ THE CHECK-AND-CLEAR ON THE FIRST TWO LINES IS WHAT MAKES THAT SAFE, and
  // it must stay first. On Android the ad runs in its own Activity, so
  // onDismissed and the AppLifecycleState.resumed backstop BOTH fire on a normal
  // dismissal; clearing the flag before doing anything makes the second call a
  // guaranteed no-op. Without it the second call would restart an already-
  // running stopwatch and leak a second ticker.
  void _resumeAfterRewardedAd() {
    if (!_rewardedAdShowing) return;
    _rewardedAdShowing = false;
    if (!mounted) return;
    // Anything that legitimately owns the clock while the ad was up wins: a real
    // pause (lifecycle or the pause button) keeps its stopped stopwatch, and a
    // terminal state keeps its frozen final time. Restarting here would run the
    // clock behind the pause overlay, or past the end of a finished game.
    if (_paused || _completed || _failed) return;
    _stopwatch.start();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {});
    });
    setState(() {});
  }

  // Fire-and-forget interstitial at the completion / abandon breakpoint —
  // CLAUDE.md's "at natural breakpoints only (after completion/abandon...)".
  // Called from the three sites that END a played game and return toward
  // SelectionScreen: the completion dialog's New Game, the game-over dialog's
  // New Game, and confirmed abandon.
  //
  // ⚠️ CALLED AFTER navigation, never before, and NEVER awaited by the caller.
  // That ordering is what makes "ads must NEVER block or degrade play" true by
  // construction rather than by care: the exit has already happened, so no ad —
  // slow, absent, or broken — can delay it. The ad lands over SelectionScreen, a
  // static view, with GameScreen already torn down.
  //
  // ⚠️ NOT hooked to "the dialog was dismissed". The game-over dialog's OTHER
  // action, "Play this again", also dismisses it — and returns to a LIVE BOARD,
  // not to SelectionScreen. A dismiss-level hook would drop a fullscreen ad onto
  // a fresh puzzle, i.e. mid-puzzle, which the ad rules forbid outright. The
  // three New-Game/abandon buttons are hooked individually for exactly that
  // reason; do not "simplify" this into one dialog-level hook.
  //
  // No context, no setState, no mounted guard needed — same precedent as
  // _maybeRefillPool and the unawaited GameStateRepository().clear().
  void _maybeShowExitInterstitial() {
    unawaited(() async {
      // Records that this game happened AND returns whether the cap allows an
      // ad, reading the games count from BEFORE this game (so game #1 skips).
      // False on first game, inside the 3-minute window, or any read failure.
      if (!await const AdFrequency().onGameEnded()) return;
      // Only stamp the cap if an ad was actually handed to the SDK. A no-fill
      // must not burn the window — that would silently suppress the next one.
      if (await ads.showInterstitialIfReady()) {
        await const AdFrequency().recordShown();
      }
    }());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _shakeController.dispose();
    _confettiController.dispose();
    unawaited(_applausePlayer.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // ⚠️ A REWARDED AD IS NOT THE PLAYER LEAVING — and on Android the OS cannot
    // tell the difference. google_mobile_ads presents a fullscreen ad in its OWN
    // Activity, so ours goes to `paused` and this observer would fire the full
    // _onPause: anti-cheat overlay up, "Tap to resume" waiting on the other
    // side of an ad the player opted into. (iOS presents in-app and may never
    // leave `resumed`, which is why the two platforms behaved differently here.)
    // _rewardedAdShowing is the one thing that distinguishes them; the clock is
    // already frozen by _onWatchAdForHint, so nothing is lost by skipping.
    if (_rewardedAdShowing) {
      // The backstop half: on Android `resumed` arrives when the ad Activity
      // closes, so it doubles as an ad-is-gone signal in case onDismissed never
      // arrives. Safe to fire alongside onDismissed — _resumeAfterRewardedAd
      // check-and-clears its flag, so whichever lands second does nothing. On
      // iOS this simply never fires and onDismissed carries the whole job.
      if (state == AppLifecycleState.resumed) _resumeAfterRewardedAd();
      return;
    }
    if (state == AppLifecycleState.paused && _gameStarted) {
      _onPause();
    } else if (state == AppLifecycleState.inactive && _gameStarted) {
      _saveGame();
    }
  }

  void _initFresh() {
    final result = widget.pregenerated ??
        _puzzleService.generateForDifficulty(
          widget.config,
          widget.targetDifficulty,
          rng: _rng,
        );
    _puzzle = result.puzzle;
    _solution = result.solution;
    _difficulty = result.actualGrade;
    // Fresh-game budgets come from the caller (settings-resolved), not read
    // here — see GameScreen.hintBudget/mistakeLimit.
    _hintBudget = widget.hintBudget;
    _mistakeLimit = widget.mistakeLimit;
    _hintsRemaining = _hintBudget;
    // Explicit rather than trusting the field initializer, matching the line
    // above: _initFresh is the fresh-game contract, and every per-game counter
    // it owns is seeded here where they can be read together.
    _hintsGranted = 0;
    _isGiven = List.generate(
      _config.size,
      (r) => List.generate(_config.size, (c) => !_puzzle.isEmpty(r, c)),
    );
    _notes = List.generate(
      _config.size,
      (_) => List.generate(_config.size, (_) => <int>{}),
    );
    _stopwatch = Stopwatch()..start();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {});
    });
  }

  bool _restoreFromSnapshot(PersistedGameState snap) {
    final graded = parseDifficulty(snap.gradedDifficulty);
    if (graded == null) return false;

    _difficulty = graded;
    final size = _config.size;
    _puzzle = Board.fromList(_config, snap.board);
    _solution = Board.fromList(_config, snap.solution);
    _isGiven = List.generate(
      size,
      (r) => List.generate(size, (c) => snap.given[r * size + c] == 1),
    );
    _notes = List.generate(
      size,
      (r) => List.generate(size, (c) => Set<int>.of(snap.notes[r][c])),
    );
    _undoStack.addAll(
      snap.undo.map((s) => _GameSnapshot(s.toBoard(_config), s.toNotes(size))),
    );
    _redoStack.addAll(
      snap.redo.map((s) => _GameSnapshot(s.toBoard(_config), s.toNotes(size))),
    );
    _mistakeCount = snap.mistakeCount;
    // The persisted JSON key was renamed 'hints' -> 'hintsRemaining' at schema
    // v4; the PersistedGameState field is still named hintCount (a cosmetic
    // field rename was deliberately left out of scope). _hintsRemaining hydrates
    // from snap.hintCount, which now serializes under the 'hintsRemaining' key.
    _hintsRemaining = snap.hintCount;
    // Budgets restored FROM THE SNAPSHOT, never re-read from current settings —
    // a resumed game keeps the budget it started with even if the menu changed.
    _hintBudget = snap.hintBudget;
    _mistakeLimit = snap.mistakeLimit;
    // Restored, not recomputed: a hint granted by a rewarded ad BEFORE the app
    // was backgrounded must still count at completion, or the resumed game
    // reports a wrong (possibly negative) hintsUsed. This is the read side that
    // makes persisting it worth anything — see the v5 note in
    // persisted_game_state.dart.
    _hintsGranted = snap.hintsGranted;
    _gameStarted = snap.gameStarted;
    // The gap-closing line: a resumed replay comes back AS a replay, so it stays
    // ineligible for a best time. Second (legitimate) write site — see the field.
    _isReplay = snap.isReplay;
    _elapsedAtRestore = Duration(milliseconds: snap.elapsedMs);
    _boardVersion = 1;
    _paused = snap.paused;
    _stopwatch = Stopwatch();
    if (!snap.paused) {
      _stopwatch.start();
      _ticker = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
    return true;
  }

  _GameSnapshot _snapshot() => _GameSnapshot(
    _puzzle.copy(),
    List.generate(
      _config.size,
      (r) => List.generate(_config.size, (c) => Set.of(_notes[r][c])),
    ),
  );

  void _pushUndo() {
    _undoStack.add(_snapshot());
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _redoStack.add(_snapshot());
      final s = _undoStack.removeLast();
      _puzzle = s.board;
      _notes = List.generate(
        _config.size,
        (r) => List.generate(_config.size, (c) => Set.of(s.notes[r][c])),
      );
      _boardVersion++;
    });
    _saveGame();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _undoStack.add(_snapshot());
      final s = _redoStack.removeLast();
      _puzzle = s.board;
      _notes = List.generate(
        _config.size,
        (r) => List.generate(_config.size, (c) => Set.of(s.notes[r][c])),
      );
      _boardVersion++;
    });
    _saveGame();
  }

  void _onCellTap(int row, int col) {
    setState(() {
      _selected = (_selected == (row, col)) ? null : (row, col);
    });
  }

  void _onPause() {
    if (_completed || _failed) return;
    setState(() => _paused = true);
    _stopwatch.stop();
    _ticker?.cancel();
    _saveGame();
  }

  void _onResume() {
    if (_completed || _failed) return;
    setState(() => _paused = false);
    _stopwatch.start();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {});
    });
    _saveGame();
  }

  Widget _pauseOverlayContent(ColorScheme cs) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.play_circle_outline_rounded, size: 56, color: cs.primary),
        const SizedBox(height: 12),
        Text(
          'Tap to resume',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  void _onDigit(int digit) {
    if (_failed || _completed) return;
    if (_paused) return;
    if (_selected == null) return;
    final (r, c) = _selected!;
    if (_isGiven[r][c]) return;

    if (_notesMode) {
      if (!_puzzle.isEmpty(r, c)) return;
      _pushUndo();
      setState(() {
        if (!_notes[r][c].add(digit)) _notes[r][c].remove(digit);
        _boardVersion++;
      });
      _saveGame();
      return;
    }

    // Skip no-op so it doesn't pollute the undo stack.
    if (_puzzle.valueAt(r, c) == digit) return;

    if (!_gameStarted) {
      _gameStarted = true;
      StatsRepository(
        currentUserScope(),
      ).recordGameStarted(_config.size, _difficulty);
      // Fires on a REPLAY too: _onResetGame(asReplay: true) re-arms
      // _gameStarted, so a replay's first digit re-enters this gate. That is
      // deliberate and matches stats — a replay is a real game session.
      unawaited(
        analytics.logGameStarted(
          difficulty: _difficulty,
          gridSize: _config.size,
        ),
      );
    }
    _pushUndo();
    setState(() {
      _puzzle.setValue(r, c, digit);
      _notes[r][c].clear();
      if (_solution.valueAt(r, c) != digit) _mistakeCount++;
      _boardVersion++;
    });
    if (_soundEnabled) HapticFeedback.lightImpact();
    if (!_puzzle.isValidPlacement(r, c, digit)) {
      _shakingCell = (r, c);
      _shakeController.forward(from: 0.0);
    }
    _checkLoss();
    // _checkWin is async now; its synchronous prefix sets _completed = true
    // before it yields, so the following _saveGame()'s completed-guard still
    // suppresses the terminal-move save exactly as before.
    unawaited(_checkWin());
    _saveGame();
  }

  void _onErase() {
    if (_selected == null) return;
    final (r, c) = _selected!;
    if (_isGiven[r][c]) return;
    if (_notesMode && _notes[r][c].isEmpty) return;
    if (!_notesMode && _puzzle.isEmpty(r, c)) return;
    _pushUndo();
    setState(() {
      if (_notesMode) {
        _notes[r][c].clear();
      } else {
        _puzzle.setValue(r, c, 0);
      }
      _boardVersion++;
    });
    _saveGame();
  }

  String get _difficultyLabel {
    final n = _difficulty.name;
    return n[0].toUpperCase() + n.substring(1);
  }

  // Digits the player has placed size-many times — greyed in the number pad.
  //
  // Counts PLACED cells, NOT cells that match the solution. This is deliberate
  // and must not be "improved" into a correctness check: counting correctness
  // would leak the solution. A player could place nine 7s, see the button stay
  // black, and learn for free that one of them is wrong — a free error-checker
  // that defeats the mistake-limit mechanic entirely. The button reflects what
  // the player DID, not what is true.
  //
  // Givens fall in for free (they are non-zero cells in _puzzle like any other).
  // Notes do NOT count: they live in _notes, which this never reads. Threshold
  // is _config.size, so 6×6 works without a special case.
  Set<int> _exhaustedDigits() {
    final counts = List<int>.filled(_config.size + 1, 0);
    for (var r = 0; r < _config.size; r++) {
      for (var c = 0; c < _config.size; c++) {
        final v = _puzzle.valueAt(r, c);
        if (v != 0) counts[v]++;
      }
    }
    final exhausted = <int>{};
    for (var d = 1; d <= _config.size; d++) {
      if (counts[d] >= _config.size) exhausted.add(d);
    }
    return exhausted;
  }

  // Deliberately swallows everything. A missing asset (it isn't checked in yet),
  // a codec failure, an audio session another app is hogging — none of that is
  // allowed to interrupt a win. The player has just solved the puzzle; the game
  // must celebrate regardless of whether the speaker cooperates.
  Future<void> _playApplause() async {
    if (!_audioSessionReady) return;
    try {
      await _applausePlayer.play(AssetSource(_kApplauseAsset));
    } catch (e, st) {
      debugPrint('Applause playback failed (non-fatal): $e\n$st');
    }
  }

  Future<void> _checkWin() async {
    if (_completed || _failed) return;
    if (!_puzzle.isSolved) return;
    // Win transition stays SYNCHRONOUS and FIRST — runs before any await.
    // The guard above makes this once-only, so confetti fires exactly on the
    // winning move and no rebuild/restore/resume path can re-blast it.
    _completed = true;
    _confettiController.play();
    _stopwatch.stop();
    _ticker?.cancel();
    unawaited(GameStateRepository(currentUserScope()).clear());
    if (_soundEnabled) {
      HapticFeedback.mediumImpact();
      // Fired here, alongside play(), so the applause and the confetti start on
      // the same frame — the clip is cut to the controller's 3s duration rather
      // than stopped on a second timer.
      unawaited(_playApplause());
    }
    // Locals captured before the async gap below.
    final elapsed = _stopwatch.elapsed + _elapsedAtRestore;
    final difficulty = _difficulty;
    final gridSize = _config.size;
    // ONE read of _isReplay, two consumers: the best-time gate below and the
    // analytics event. The invariant is the single ASSIGNMENT site
    // (_onResetGame) — see the field.
    final isReplay = _isReplay;
    // (budget + granted) - remaining, NOT (budget - remaining). A rewarded ad
    // (+1 hint) can push _hintsRemaining ABOVE _hintBudget, which made the old
    // form report a NEGATIVE hintsUsed into GA4 — and GA4 has no delete. Adding
    // the granted count restores the invariant the derivation always assumed:
    // total hints available this game minus the ones still in hand.
    final hintsUsed = (_hintBudget + _hintsGranted) - _hintsRemaining;

    // Logged here simply because every value it needs is already captured in
    // this block and there is nothing to wait for. This is NOT a teardown
    // protection: unawaited() drops the handle, it does not make the call
    // complete, so an in-flight logEvent dies with the isolate whether it
    // started before or after the await. (Firebase Analytics buffers locally,
    // which is what actually carries events across a normal teardown.)
    unawaited(
      analytics.logGameCompleted(
        difficulty: difficulty,
        gridSize: gridSize,
        elapsedSeconds: elapsed.inSeconds,
        hintsUsed: hintsUsed,
        isReplay: isReplay,
      ),
    );
    // Fast local shared_preferences read+write — no perceptible delay before
    // the dialog. isNewBest is computed where the record is written (see
    // StatsRepository), so the label can never disagree with whether a best
    // time was actually stored.
    //
    // Hints no longer disqualify a solve: hint usage is deliberately NOT passed
    // to recordGameCompleted any more. Every completion competes for the best
    // time — EXCEPT a replay,
    // which is a second run at a board the player has already seen and so
    // records the completion without ever setting the record. isNewBest comes
    // back false there, which suppresses the dialog's "New best time!" line for
    // free — one condition, not two to keep in sync.
    final isNewBest = await StatsRepository(
      currentUserScope(),
    ).recordGameCompleted(
      gridSize,
      difficulty,
      elapsed,
      eligibleForBestTime: !isReplay,
    );
    // Async gap above — bail if the screen was torn down during it. (The await
    // also naturally defers the dialog past the current build frame, so the
    // old addPostFrameCallback is no longer needed.)
    if (!mounted) return;
    _isNewBestTime = isNewBest;
    _showCompletionDialog();
  }

  void _showCompletionDialog() {
    final cs = Theme.of(context).colorScheme;
    // In wallpaper mode the default dialog surface is translucent (~15%), so
    // the photo shows through and the smaller text is hard to read. Give it an
    // opaque dark card there. Light/dark modes already have an opaque, legible
    // surface, so leave those on the theme default (null).
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Puzzle Solved!',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$_difficultyLabel · ${_config.size}×${_config.size}',
              style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            Text(
              _elapsedDisplay,
              style: TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w700,
                letterSpacing: 3,
                color: cs.primary,
              ),
            ),
            const SizedBox(height: 8),
            if (_isNewBestTime) ...[
              Text(
                'New best time!',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: cs.primary,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(
              'Great work!',
              style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          ElevatedButton(
            // Navigate FIRST, ad SECOND — see _maybeShowExitInterstitial. The
            // exit is synchronous and cannot be delayed by the ad; the ad then
            // lands over SelectionScreen with this screen already torn down.
            onPressed: () {
              Navigator.of(context).popUntil((route) => route.isFirst);
              _maybeShowExitInterstitial();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: cs.primary,
              foregroundColor: cs.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text(
              'New Game',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  void _checkLoss() {
    if (_failed || _completed) return;
    if (_mistakeCount < _mistakeLimit) return;
    _failed = true;
    _stopwatch.stop();
    _ticker?.cancel();
    unawaited(GameStateRepository(currentUserScope()).clear());
    if (_soundEnabled) HapticFeedback.mediumImpact();
    unawaited(
      analytics.logGameFailed(
        difficulty: _difficulty,
        gridSize: _config.size,
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showGameOverDialog();
    });
  }

  void _showGameOverDialog() {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Game Over',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
        ),
        content: Text(
          'You have made $_mistakeLimit mistakes.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant),
        ),
        actionsAlignment: MainAxisAlignment.center,
        // AlertDialog lays its actions out in an OverflowBar, i.e. a ROW that
        // only wraps when it overflows. To put "Play this again" reliably UNDER
        // "New Game" on every width, the two are one Column in a single action
        // slot rather than two action entries.
        //
        // This second option exists on the GAME-OVER dialog ONLY, never on the
        // win dialog: replaying a board you just SOLVED is a memorisation run,
        // and letting it set a best time would hand the player a record they did
        // not earn. Losing is the check that keeps the replay honest — and even
        // here the replay cannot take a best time (see _isReplay).
        actions: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton(
                // Navigate FIRST, ad SECOND — see _maybeShowExitInterstitial.
                onPressed: () {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                  _maybeShowExitInterstitial();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: cs.primary,
                  foregroundColor: cs.onPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text(
                  'New Game',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                // Pops the dialog only (it is the topmost route), leaving the
                // GameScreen mounted — the same _GameScreenState, the same
                // puzzle and solution already in memory. Nothing is generated.
                //
                // ⚠️ DELIBERATELY NO INTERSTITIAL HERE, unlike New Game above.
                // This returns the player to a LIVE BOARD, not toward
                // SelectionScreen — an ad here is mid-puzzle, which the ad rules
                // forbid, and it interrupts someone who just asked to replay NOW.
                // This is also why the ad hooks the two buttons individually
                // rather than the dialog's dismissal, which would catch both.
                onPressed: () {
                  Navigator.of(context).pop();
                  _onResetGame(asReplay: true);
                },
                style: TextButton.styleFrom(foregroundColor: cs.primary),
                child: const Text(
                  'Play this again',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String get _elapsedDisplay {
    final e = _stopwatch.elapsed + _elapsedAtRestore;
    final m = e.inMinutes;
    final s = e.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  bool get _hasEmptyCell {
    for (var r = 0; r < _config.size; r++) {
      for (var c = 0; c < _config.size; c++) {
        if (!_isGiven[r][c] && _puzzle.isEmpty(r, c)) return true;
      }
    }
    return false;
  }

  void _onHint() {
    if (_hintsRemaining <= 0) return;
    // Prefer the selected cell if it's a non-given empty cell.
    int? tr, tc;
    if (_selected != null) {
      final (r, c) = _selected!;
      if (!_isGiven[r][c] && _puzzle.isEmpty(r, c)) {
        tr = r;
        tc = c;
      }
    }
    // Otherwise auto-pick the first empty non-given cell in row-major order.
    if (tr == null) {
      outer:
      for (var r = 0; r < _config.size; r++) {
        for (var c = 0; c < _config.size; c++) {
          if (!_isGiven[r][c] && _puzzle.isEmpty(r, c)) {
            tr = r;
            tc = c;
            break outer;
          }
        }
      }
    }
    if (tr == null) return;
    final r = tr, c = tc!;
    _pushUndo();
    setState(() {
      _puzzle.setValue(r, c, _solution.valueAt(r, c));
      _notes[r][c].clear();
      _hintsRemaining--;
      _selected = (r, c);
      _boardVersion++;
    });
    // hints_remaining is POST-DECREMENT: this runs after the setState above, so
    // hints_remaining: 2 means the player has 2 hints LEFT, not that they had 2
    // when they tapped. The param name does not disambiguate that — do not
    // reverse-engineer it out of GA4 later.
    unawaited(
      analytics.logHintUsed(
        difficulty: _difficulty,
        gridSize: _config.size,
        hintsRemaining: _hintsRemaining,
      ),
    );
    // See _onDigit: _checkWin's sync prefix sets _completed before it yields,
    // so _saveGame's completed-guard still suppresses the terminal-move save.
    unawaited(_checkWin());
    _saveGame();
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        // Named so screenViewObserver can log a screen_view — an unnamed route
        // logs NOTHING. Same name as the selection-screen push: one screen
        // reached two ways is one screen in the data.
        settings: const RouteSettings(name: 'settings'),
        builder: (_) => SettingsScreen(
          inGame: true,
          onResetGame: _onResetGame,
          onThemeModeChanged: (isDark) {
            _themeModeNotifier.value = isDark
                ? ThemeMode.dark
                : ThemeMode.light;
          },
          onWallpaperChanged: (w) => appWallpaperNotifier.value = w,
        ),
      ),
    );
    if (!mounted) return;
    final s = await SettingsRepository().load();
    if (!mounted) return;
    setState(() {
      _timerVisible = s.timerVisible;
      _sameNumberHighlight = s.sameNumberHighlight;
      _showErrors = s.showErrors;
      _soundEnabled = s.soundEnabled;
    });
  }

  // Rebuilds the SAME puzzle from its original position — no generation, no
  // isolate, no loading screen. The board's givens are recovered from the
  // _isGiven mask (a load-time snapshot) rather than from _puzzle, which play
  // has mutated in place.
  //
  // Two callers, one path:
  //   asReplay: false — Settings > Reset current game. Same session continued.
  //   asReplay: true  — the game-over dialog's "Play this again". A NEW session
  //                     against a known board: it re-arms _gameStarted so the
  //                     first digit records a `started` (CLAUDE.md's rule is
  //                     first-digit-entered, NOT button-press — an immediately
  //                     abandoned replay must not count), and sets _isReplay so
  //                     the run can never take a best time.
  //
  // The default keeps this assignable to SettingsScreen's VoidCallback.
  void _onResetGame({bool asReplay = false}) {
    // Cancel any existing ticker before touching the stopwatch or creating a
    // new one — guards against orphaned timers regardless of prior pause state.
    _ticker?.cancel();
    _ticker = null;
    unawaited(GameStateRepository(currentUserScope()).clear());
    _stopwatch
      ..stop()
      ..reset()
      ..start();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {});
    });
    setState(() {
      for (var r = 0; r < _config.size; r++) {
        for (var c = 0; c < _config.size; c++) {
          if (!_isGiven[r][c]) _puzzle.setValue(r, c, 0);
        }
      }
      _notes = List.generate(
        _config.size,
        (_) => List.generate(_config.size, (_) => <int>{}),
      );
      _undoStack.clear();
      _redoStack.clear();
      // A reset is a fresh attempt at the SAME puzzle with the SAME budget —
      // not a settings re-read. _hintBudget/_mistakeLimit are deliberately kept.
      _hintsRemaining = _hintBudget;
      // MUST zero alongside _hintsRemaining, and the two are a pair: the line
      // above re-seeds to _hintBudget (NOT budget+granted), so a reset discards
      // any ad-granted hints. Leaving _hintsGranted set would then make
      // hintsUsed = (budget + granted) - budget = granted, i.e. report hints the
      // player never got to use on this attempt. Reset the fresh attempt to a
      // clean slate: no granted hints, none counted.
      _hintsGranted = 0;
      _mistakeCount = 0;
      _completed = false;
      _failed = false;
      // The stopwatch is reset above, but elapsed time carried in from a RESUMED
      // session lives here, not in the stopwatch — without this, resetting a
      // resumed game restarts the clock at the restored elapsed time instead of
      // zero. Pre-existing bug on the reset path, not a replay-only concern.
      _elapsedAtRestore = Duration.zero;
      // A replay is a NEW session against a known board: re-arm the once-per-
      // game `started` gate so the first digit records it. A plain reset keeps
      // _gameStarted as-is — it is the same session continued, already counted.
      if (asReplay) _gameStarted = false;
      // The ONLY assignment site — see the field. false here (the default) is
      // what clears a stale replay when the player resets after replaying.
      _isReplay = asReplay;
      _isNewBestTime = false;
      _paused = false;
      _selected = null;
      _shakingCell = null;
      _boardVersion++;
    });
  }

  void _saveGame() {
    if (_completed || _failed) return;
    unawaited(
      GameStateRepository(currentUserScope()).save(
        PersistedGameState(
          gridSize: _config.size,
          board: List.generate(
            _config.size * _config.size,
            (i) => _puzzle.valueAt(i ~/ _config.size, i % _config.size),
          ),
          solution: List.generate(
            _config.size * _config.size,
            (i) => _solution.valueAt(i ~/ _config.size, i % _config.size),
          ),
          given: List.generate(
            _config.size * _config.size,
            (i) => _isGiven[i ~/ _config.size][i % _config.size] ? 1 : 0,
          ),
          notes: List.generate(
            _config.size,
            (r) => List.generate(
              _config.size,
              (c) => _notes[r][c].toList()..sort(),
            ),
          ),
          undo: _undoStack
              .map(
                (s) =>
                    PersistedSnapshot.fromParts(s.board, s.notes, _config.size),
              )
              .toList(),
          redo: _redoStack
              .map(
                (s) =>
                    PersistedSnapshot.fromParts(s.board, s.notes, _config.size),
              )
              .toList(),
          elapsedMs: (_stopwatch.elapsed + _elapsedAtRestore).inMilliseconds,
          mistakeCount: _mistakeCount,
          mistakeLimit: _mistakeLimit,
          hintCount: _hintsRemaining,
          hintBudget: _hintBudget,
          hintsGranted: _hintsGranted,
          gameStarted: _gameStarted,
          targetDifficulty: widget.targetDifficulty.name,
          gradedDifficulty: _difficulty.name,
          paused: _paused,
          isReplay: _isReplay,
        ),
      ),
    );
  }

  void _onExitGame() {
    // ⚠️ NO INTERSTITIAL on this branch, deliberately. A game "counts as
    // started" only once the player enters their first number (CLAUDE.md's
    // Player-statistics rules — idle opens don't count), so this exit is not a
    // played game at all: the player opened a board and left without touching
    // it. An ad here would be an ad for a game that never happened. Only the
    // CONFIRMED-abandon branch below is a real breakpoint.
    if (!_gameStarted) {
      Navigator.popUntil(context, (r) => r.isFirst);
      return;
    }
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Abandon this game?',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        content: const Text('Your progress will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFD32F2F),
            ),
            child: const Text('Abandon'),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true && mounted) {
        unawaited(GameStateRepository(currentUserScope()).clear());
        // Navigate FIRST, ad SECOND — see _maybeShowExitInterstitial. A
        // confirmed abandon of a STARTED game is a played game ending and
        // returning toward SelectionScreen, i.e. a real breakpoint. (Cancel and
        // barrier-dismiss both land here as confirmed != true and do nothing —
        // the player stays in the game, so there is no breakpoint and no ad.)
        Navigator.popUntil(context, (r) => r.isFirst);
        _maybeShowExitInterstitial();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      // Body wrapped in a Stack so full-screen win confetti can paint above
      // the page content (and behind the completion-dialog route). The
      // AppBackground subtree below is deliberately left un-re-indented to keep
      // this a scoped diff — it's one level shallow relative to the new Stack.
      body: Stack(
        children: [
          AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: SizedBox(
                  height: 40,
                  child: Stack(
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _completed
                            ? const SizedBox.shrink()
                            : IconButton(
                                icon: const Icon(Icons.close_rounded),
                                color: cs.onSurfaceVariant,
                                iconSize: 22,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 40,
                                  minHeight: 40,
                                ),
                                onPressed: _onExitGame,
                              ),
                      ),
                      Center(
                        child: _timerVisible
                            ? Text(
                                _elapsedDisplay,
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 2,
                                  color: cs.onSurface,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: _completed
                            ? const SizedBox.shrink()
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Pause/Resume now sits BEFORE Settings
                                  // (position swap only). This is the same
                                  // toggle as before — it still swaps its own
                                  // icon and handler on _paused; only where it
                                  // sits in the row changed.
                                  IconButton(
                                    icon: Icon(
                                      _paused
                                          ? Icons.play_arrow_rounded
                                          : Icons.pause_rounded,
                                      color: cs.onSurfaceVariant,
                                    ),
                                    iconSize: 24,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 40,
                                      minHeight: 40,
                                    ),
                                    onPressed: _paused ? _onResume : _onPause,
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.settings_outlined),
                                    color: cs.onSurfaceVariant,
                                    iconSize: 22,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 40,
                                      minHeight: 40,
                                    ),
                                    onPressed: _openSettings,
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: _StatusTable(
                        difficultyLabel: _difficultyLabel,
                        mistakeCount: _mistakeCount,
                        mistakeLimit: _mistakeLimit,
                        hintsRemaining: _hintsRemaining,
                        hintBudget: _hintBudget,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Flexible(
                      fit: FlexFit.loose,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: ValueListenableBuilder<AppWallpaper>(
                            valueListenable: appWallpaperNotifier,
                            builder: (context, wallpaper, _) {
                              final wallpaperActive =
                                  wallpaper != AppWallpaper.none;
                              final boardStack = ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Stack(
                                  children: [
                                    SudokuGrid(
                                      config: _config,
                                      puzzle: _puzzle,
                                      isGiven: _isGiven,
                                      notes: _notes,
                                      selected: _selected,
                                      highlightedDigit:
                                          (_sameNumberHighlight &&
                                              _selected != null)
                                          ? _puzzle.valueAt(
                                              _selected!.$1,
                                              _selected!.$2,
                                            )
                                          : 0,
                                      showErrors: _showErrors,
                                      boardVersion: _boardVersion,
                                      shakeAnimation: _shakeAnimation,
                                      shakingCell: _shakingCell,
                                      onCellTap: _onCellTap,
                                      wallpaperActive: wallpaperActive,
                                    ),
                                    if (_paused)
                                      GestureDetector(
                                        onTap: _onResume,
                                        child: wallpaperActive
                                            ? Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  Container(
                                                    color: Theme.of(
                                                      context,
                                                    ).scaffoldBackgroundColor,
                                                  ),
                                                  ImageFiltered(
                                                    imageFilter:
                                                        ImageFilter.blur(
                                                          sigmaX: 24,
                                                          sigmaY: 24,
                                                        ),
                                                    child: Image.asset(
                                                      wallpaper.assetPath!,
                                                      fit: BoxFit.cover,
                                                    ),
                                                  ),
                                                  Container(
                                                    color: _pauseOverlayTint,
                                                  ),
                                                  Center(
                                                    child: _pauseOverlayContent(
                                                      cs,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : Container(
                                                color: Theme.of(
                                                  context,
                                                ).scaffoldBackgroundColor,
                                                alignment: Alignment.center,
                                                child: _pauseOverlayContent(cs),
                                              ),
                                      ),
                                  ],
                                ),
                              );
                              if (wallpaper == AppWallpaper.none) {
                                return boardStack;
                              }
                              return FrostedPanel(
                                tint: wallpaperBoardTint,
                                borderRadius: 8,
                                child: boardStack,
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ValueListenableBuilder<AppWallpaper>(
                      valueListenable: appWallpaperNotifier,
                      builder: (context, wallpaper, _) {
                        final row1 = Row(
                          children: [
                            Expanded(
                              child: Center(
                                child: _ControlButton(
                                  icon: Icons.undo,
                                  label: 'Undo',
                                  onTap: _undoStack.isEmpty ? null : _undo,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Center(
                                child: _ControlButton(
                                  icon: Icons.redo,
                                  label: 'Redo',
                                  onTap: _redoStack.isEmpty ? null : _redo,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Center(
                                child: _ControlButton(
                                  icon: Icons.lightbulb_outline,
                                  label: 'Hint',
                                  onTap:
                                      (_paused ||
                                          _failed ||
                                          _hintsRemaining <= 0 ||
                                          !_hasEmptyCell)
                                      ? null
                                      : _onHint,
                                ),
                              ),
                            ),
                          ],
                        );
                        // Erase moved here from the number pad, into the left
                        // slot that was already sitting empty — freeing the pad
                        // to be a single row of nine digits. Notes stays in the
                        // centre slot, so the block's balance is unchanged.
                        //
                        // Living in the controls block also means erase now
                        // picks up the disabled treatment its neighbours have:
                        // in the pad it was tappable while paused or failed
                        // (_onErase has no such guard of its own), which was a
                        // latent gap. Guarded here to match Undo/Redo/Hint.
                        final row2 = Row(
                          children: [
                            Expanded(
                              child: Center(
                                child: _ControlButton(
                                  icon: Icons.backspace_outlined,
                                  label: 'Erase',
                                  onTap: (_paused || _failed || _completed)
                                      ? null
                                      : _onErase,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Center(
                                child: _NotesToggle(
                                  active: _notesMode,
                                  onToggle: () =>
                                      setState(() => _notesMode = !_notesMode),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            // The watch-ad-for-a-hint offer, in the slot that
                            // was sitting empty — same move Erase made into the
                            // empty left slot above, no layout surgery.
                            //
                            // A SEPARATE control, deliberately not a mode of the
                            // Hint button: _ControlButton derives enabled purely
                            // from onTap != null, so making Hint swap identity
                            // at 0 would render it ENABLED while still labelled
                            // "Hint" and then play an ad — a tap-trap. Two
                            // controls that do two things read as two things.
                            //
                            // ⚠️ THE TWO HINT COUNTERS GATE THIS BUTTON
                            // DIFFERENTLY, and the asymmetry is the design:
                            //
                            //   • _hintsRemaining (the SPEND counter) does NOT
                            //     gate it. The offer is the player's to take
                            //     whenever they want it, including at 0 left —
                            //     that is precisely when they want it — and a
                            //     "4/3" strip after a grant is an honest count,
                            //     not a bug (hintsUsed accounts for it via
                            //     _hintsGranted).
                            //   • _hintsGranted (the GRANT counter) DOES gate
                            //     it, at _kMaxRewardedHintsPerGame. Ungated,
                            //     the offer is unlimited: back-to-back ads
                            //     until the board is handed over, which empties
                            //     the hint budget and the mistake limit of
                            //     meaning. Capping earned-per-game bounds that
                            //     without ever taking away a hint already
                            //     granted.
                            //
                            // Greys out when no ad is banked, rather than
                            // no-op'ing on tap: this is OPT-IN, so a player who
                            // asks and gets silence is worse off than one who
                            // saw it was unavailable. Disabled is not an error
                            // message — "proceed normally with no error shown"
                            // is satisfied.
                            Expanded(
                              child: Center(
                                child: _ControlButton(
                                  icon: Icons.ondemand_video_outlined,
                                  label: '+1 Hint',
                                  onTap:
                                      (_paused ||
                                          _failed ||
                                          _completed ||
                                          _hintsGranted >=
                                              _kMaxRewardedHintsPerGame ||
                                          !ads.rewardedReady)
                                      ? null
                                      : _onWatchAdForHint,
                                ),
                              ),
                            ),
                          ],
                        );
                        final controls = Column(
                          children: [row1, const SizedBox(height: 6), row2],
                        );
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                          child: wallpaper == AppWallpaper.none
                              ? controls
                              : FrostedPanel(
                                  tint: cs.surface,
                                  borderRadius: 12,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 4,
                                  ),
                                  child: controls,
                                ),
                        );
                      },
                    ),
                    ValueListenableBuilder<AppWallpaper>(
                      valueListenable: appWallpaperNotifier,
                      builder: (context, wallpaper, _) {
                        // Recomputed every build rather than cached: every
                        // mutation path (digit, erase, undo, redo, hint,
                        // restore) already goes through setState, so a derived
                        // value costs 81 int reads and can never go stale — a
                        // cached counter would have to be invalidated on all six.
                        final pad = NumberPad(
                          config: _config,
                          onDigit: _onDigit,
                          exhausted: _exhaustedDigits(),
                        );
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
                          child: wallpaper == AppWallpaper.none
                              ? pad
                              : FrostedPanel(
                                  tint: cs.surface,
                                  borderRadius: 12,
                                  padding: const EdgeInsets.all(6),
                                  child: pad,
                                ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
          // Full-screen win confetti: above the page content, BEHIND the
          // completion dialog (a Navigator overlay route). Inert until
          // _checkWin calls play(); outside the board Stack so it's never
          // clipped, and never touches the pause overlay / wallpaper path.
          Align(
            alignment: Alignment.topCenter,
            child: ConfettiWidget(
              confettiController: _confettiController,
              blastDirectionality: BlastDirectionality.explosive,
              shouldLoop: false,
              numberOfParticles: 40,
              minimumSize: const Size(12, 12),
              maximumSize: const Size(22, 30),
              gravity: 0.25,
              emissionFrequency: 0.05,
              colors: const [
                Colors.red,
                Colors.blue,
                Colors.green,
                Colors.orange,
                Colors.purple,
                Colors.pink,
                Colors.amber,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Board ─────────────────────────────────────────────────────────────────────

class SudokuGrid extends StatelessWidget {
  const SudokuGrid({
    super.key,
    required this.config,
    required this.puzzle,
    required this.isGiven,
    required this.notes,
    required this.selected,
    required this.highlightedDigit,
    required this.showErrors,
    required this.boardVersion,
    required this.shakeAnimation,
    required this.shakingCell,
    required this.onCellTap,
    this.wallpaperActive = false,
  });

  final GridConfig config;
  final Board puzzle;
  final List<List<bool>> isGiven;
  final List<List<Set<int>>> notes;
  final (int, int)? selected;
  final int highlightedDigit;
  final bool showErrors;
  final int boardVersion;
  final Animation<double> shakeAnimation;
  final (int, int)? shakingCell;
  final void Function(int row, int col) onCellTap;
  final bool wallpaperActive;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final gridColors = wallpaperActive
        ? _GridColors.wallpaper()
        : (brightness == Brightness.dark
              ? _GridColors.dark()
              : _GridColors.light());
    return LayoutBuilder(
      builder: (context, constraints) {
        final cellSize = constraints.maxWidth / config.size;
        return GestureDetector(
          onTapDown: (details) {
            final col = (details.localPosition.dx / cellSize).floor().clamp(
              0,
              config.size - 1,
            );
            final row = (details.localPosition.dy / cellSize).floor().clamp(
              0,
              config.size - 1,
            );
            onCellTap(row, col);
          },
          child: CustomPaint(
            size: Size(constraints.maxWidth, constraints.maxHeight),
            painter: _GridPainter(
              config: config,
              puzzle: puzzle,
              isGiven: isGiven,
              notes: notes,
              selected: selected,
              highlightedDigit: highlightedDigit,
              showErrors: showErrors,
              boardVersion: boardVersion,
              shakeAnimation: shakeAnimation,
              shakingCell: shakingCell,
              colors: gridColors,
            ),
          ),
        );
      },
    );
  }
}

class _GridColors {
  const _GridColors({
    required this.zoneHighlight,
    required this.selectedCell,
    required this.sameNumberHighlight,
    required this.noteText,
    required this.thinLine,
    required this.thickLine,
    required this.givenText,
    required this.enteredText,
    required this.conflictText,
  });

  final Color zoneHighlight;
  final Color selectedCell;
  final Color sameNumberHighlight;
  final Color noteText;
  final Color thinLine;
  final Color thickLine;
  final Color givenText;
  final Color enteredText;
  final Color conflictText;

  factory _GridColors.light() => _GridColors(
    zoneHighlight: const Color(0xFFD4E4FF),
    selectedCell: const Color(0xFF9BBFFF),
    sameNumberHighlight: const Color(0xFFFFF3E0),
    noteText: const Color(0xFF7A90B0),
    thinLine: Colors.grey.shade400,
    thickLine: Colors.black,
    givenText: Colors.black,
    enteredText: const Color(0xFF1A6FC4),
    conflictText: const Color(0xFFD32F2F),
  );

  factory _GridColors.dark() => _GridColors(
    zoneHighlight: const Color(0xFF1A2840),
    selectedCell: const Color(0xFF1E3C6E),
    sameNumberHighlight: const Color(0xFF2A2010),
    noteText: const Color(0xFF5A7294),
    thinLine: const Color(0xFF2E3450),
    thickLine: const Color(0xFFCDD3E8),
    givenText: const Color(0xFFE4E8F5),
    enteredText: const Color(0xFF4A9FE4),
    conflictText: const Color(0xFFEF5350),
  );

  // Same as .dark() except the grid lines: dark-toned lines disappear against
  // a busy wallpaper photo, so thin cell lines get a soft white and thick
  // box/outer lines get full white, keeping the thin/thick hierarchy visible.
  factory _GridColors.wallpaper() => _GridColors(
    zoneHighlight: const Color(0xFF1A2840),
    selectedCell: const Color(0xFF1E3C6E),
    sameNumberHighlight: const Color(0xFF2A2010),
    noteText: const Color(0xFF5A7294),
    thinLine: const Color(0xB3FFFFFF),
    thickLine: Colors.white,
    givenText: const Color(0xFFE4E8F5),
    enteredText: const Color(0xFF4A9FE4),
    conflictText: const Color(0xFFEF5350),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _GridColors &&
          zoneHighlight == other.zoneHighlight &&
          selectedCell == other.selectedCell &&
          sameNumberHighlight == other.sameNumberHighlight &&
          noteText == other.noteText &&
          thinLine == other.thinLine &&
          thickLine == other.thickLine &&
          givenText == other.givenText &&
          enteredText == other.enteredText &&
          conflictText == other.conflictText;

  @override
  int get hashCode => Object.hash(
    zoneHighlight,
    selectedCell,
    sameNumberHighlight,
    noteText,
    thinLine,
    thickLine,
    givenText,
    enteredText,
    conflictText,
  );
}

class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.config,
    required this.puzzle,
    required this.isGiven,
    required this.notes,
    required this.selected,
    required this.highlightedDigit,
    required this.showErrors,
    required this.boardVersion,
    required this.shakeAnimation,
    required this.shakingCell,
    required this.colors,
  }) : super(repaint: shakeAnimation);

  final GridConfig config;
  final Board puzzle;
  final List<List<bool>> isGiven;
  final List<List<Set<int>>> notes;
  final (int, int)? selected;
  final int highlightedDigit;
  final bool showErrors;
  final int boardVersion;
  final Animation<double> shakeAnimation;
  final (int, int)? shakingCell;
  final _GridColors colors;

  static const _thin = 1.0;
  static const _thick = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final n = config.size;
    final cellSize = size.width / n;

    // 1. Cell backgrounds.
    if (selected != null) {
      final (selRow, selCol) = selected!;
      final selBox = config.boxIndex(selRow, selCol);
      final zonePaint = Paint()..color = colors.zoneHighlight;
      final selPaint = Paint()..color = colors.selectedCell;
      final sameNumPaint = Paint()..color = colors.sameNumberHighlight;

      for (var r = 0; r < n; r++) {
        for (var c = 0; c < n; c++) {
          if (r == selRow && c == selCol) {
            canvas.drawRect(_cellRect(r, c, cellSize), selPaint);
          } else if (highlightedDigit != 0 &&
              puzzle.valueAt(r, c) == highlightedDigit) {
            canvas.drawRect(_cellRect(r, c, cellSize), sameNumPaint);
          } else if (r == selRow ||
              c == selCol ||
              config.boxIndex(r, c) == selBox) {
            canvas.drawRect(_cellRect(r, c, cellSize), zonePaint);
          }
        }
      }
    }

    // 2. Grid lines.
    final thinPaint = Paint()
      ..color = colors.thinLine
      ..strokeWidth = _thin
      ..style = PaintingStyle.stroke;
    final thickPaint = Paint()
      ..color = colors.thickLine.withAlpha(179)
      ..strokeWidth = _thick
      ..style = PaintingStyle.stroke;

    for (var col = 0; col <= n; col++) {
      final x = col * cellSize;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        _lineWeight(col, n, config.boxCols, thinPaint, thickPaint),
      );
    }
    for (var row = 0; row <= n; row++) {
      final y = row * cellSize;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        _lineWeight(row, n, config.boxRows, thinPaint, thickPaint),
      );
    }
    final borderInset = _thick / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          borderInset,
          borderInset,
          size.width - _thick,
          size.height - _thick,
        ),
        const Radius.circular(8),
      ),
      thickPaint,
    );

    // 3. Cell content — value or notes.
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        final v = puzzle.valueAt(r, c);
        if (v != 0) {
          _drawValue(canvas, r, c, v, cellSize);
        } else if (notes[r][c].isNotEmpty) {
          _drawNotes(canvas, r, c, notes[r][c], cellSize);
        }
      }
    }
  }

  void _drawValue(Canvas canvas, int r, int c, int v, double cellSize) {
    final given = isGiven[r][c];
    final conflict = showErrors && !given && !puzzle.isValidPlacement(r, c, v);
    final isShaking =
        shakingCell != null && r == shakingCell!.$1 && c == shakingCell!.$2;
    final xShake = isShaking ? shakeAnimation.value : 0.0;

    final tp = TextPainter(
      text: TextSpan(
        text: '$v',
        style: TextStyle(
          fontSize: cellSize * 0.62,
          fontWeight: given ? FontWeight.w700 : FontWeight.w500,
          color: given
              ? colors.givenText
              : conflict
              ? colors.conflictText
              : colors.enteredText,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    tp.paint(
      canvas,
      Offset(
        c * cellSize + (cellSize - tp.width) / 2 + xShake,
        r * cellSize + (cellSize - tp.height) / 2,
      ),
    );
  }

  void _drawNotes(
    Canvas canvas,
    int r,
    int c,
    Set<int> cellNotes,
    double cellSize,
  ) {
    // Mini-grid: digit d occupies position (row, col) derived from GridConfig
    // box geometry so the layout adapts to both 6×6 and 9×9.
    final noteW = cellSize / config.boxCols;
    final noteH = cellSize / config.boxRows;
    final noteFontSize = cellSize * 0.22;

    for (final d in cellNotes) {
      final noteRow = (d - 1) ~/ config.boxCols;
      final noteCol = (d - 1) % config.boxCols;

      final tp = TextPainter(
        text: TextSpan(
          text: '$d',
          style: TextStyle(
            fontSize: noteFontSize,
            fontWeight: FontWeight.w500,
            color: colors.noteText,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      tp.paint(
        canvas,
        Offset(
          c * cellSize + noteCol * noteW + (noteW - tp.width) / 2,
          r * cellSize + noteRow * noteH + (noteH - tp.height) / 2,
        ),
      );
    }
  }

  Rect _cellRect(int row, int col, double cellSize) =>
      Rect.fromLTWH(col * cellSize, row * cellSize, cellSize, cellSize);

  Paint _lineWeight(int idx, int n, int boxDim, Paint thin, Paint thick) {
    if (idx == 0 || idx == n || idx % boxDim == 0) return thick;
    return thin;
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.selected != selected ||
      old.highlightedDigit != highlightedDigit ||
      old.showErrors != showErrors ||
      old.boardVersion != boardVersion ||
      old.shakingCell != shakingCell ||
      old.colors != colors;
}

// ── Status row ────────────────────────────────────────────────────────────────

class _StatusTable extends StatelessWidget {
  const _StatusTable({
    required this.difficultyLabel,
    required this.mistakeCount,
    required this.mistakeLimit,
    required this.hintsRemaining,
    required this.hintBudget,
  });

  final String difficultyLabel;
  final int mistakeCount;
  final int mistakeLimit;
  final int hintsRemaining;
  final int hintBudget;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatusColumn(label: 'Difficulty', value: difficultyLabel),
        ),
        Expanded(
          child: _StatusColumn(
            label: 'Mistakes',
            value: '$mistakeCount/$mistakeLimit',
          ),
        ),
        Expanded(
          child: _StatusColumn(
            label: 'Hints',
            value: '$hintsRemaining/$hintBudget',
          ),
        ),
      ],
    );
  }
}

class _StatusColumn extends StatelessWidget {
  const _StatusColumn({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
      ],
    );
  }
}

// ── Toolbar buttons (Undo / Redo) ─────────────────────────────────────────────

class _ControlButton extends StatelessWidget {
  const _ControlButton({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final enabled = onTap != null;
    final fgColor = enabled
        ? (brightness == Brightness.light ? Colors.black : cs.onSurfaceVariant)
        : (brightness == Brightness.light
              ? const Color(0xFF757575)
              : cs.outline);
    final bgColor = brightness == Brightness.light
        ? _lightControlGray
        : cs.surface;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: brightness == Brightness.light
              ? null
              : Border.all(color: cs.outline, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: fgColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: fgColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Notes toggle ──────────────────────────────────────────────────────────────

class _NotesToggle extends StatelessWidget {
  const _NotesToggle({required this.active, required this.onToggle});

  final bool active;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final iconLabelColor = active ? Colors.white : cs.onSurfaceVariant;
    return GestureDetector(
      onTap: onToggle,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: active ? cs.primary : cs.surface,
          borderRadius: BorderRadius.circular(8),
          border: active ? null : Border.all(color: cs.outline, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.edit_outlined, size: 20, color: iconLabelColor),
            const SizedBox(width: 5),
            Text(
              'Notes',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: iconLabelColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Number pad ────────────────────────────────────────────────────────────────

class NumberPad extends StatelessWidget {
  const NumberPad({
    super.key,
    required this.config,
    required this.onDigit,
    required this.exhausted,
  });

  final GridConfig config;
  final void Function(int digit) onDigit;
  // Digits already placed size-many times. Greyed, but still TAPPABLE — grey
  // means "you've used all of them", not "forbidden". See _exhaustedDigits.
  final Set<int> exhausted;

  @override
  Widget build(BuildContext context) {
    // One row at BOTH sizes: nine digits at 9×9, six at 6×6. The 9×9 pad used
    // to be a two-row Column (1–5 / 6–9 + erase) — it was never a wrap that
    // overflowed, it was laid out that way deliberately, and Amit asked for a
    // single row of nine.
    //
    // Erase is NOT in this pad any more (at either size): nine digits plus
    // erase is ten buttons, which lands around 24pt each on a small phone —
    // under Apple's 44pt minimum target. It now sits beside Notes in the
    // controls block above, which had two empty slots going spare. Keeping 6×6
    // consistent with 9×9 matters more than leaving it untouched — one erase,
    // one place, at both sizes.
    //
    // Nine across is tight: the gap tightens to 4 at 9×9 (from 6) to buy back
    // width. Measured worst case on a 375pt screen in wallpaper mode (which
    // costs the most padding): ~33pt per button against a ~16pt digit glyph.
    final gap = config.size >= 9 ? 4.0 : 6.0;
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          for (int d = 1; d <= config.size; d++) ...[
            if (d != 1) SizedBox(width: gap),
            Expanded(
              child: _PadButton(
                label: '$d',
                exhausted: exhausted.contains(d),
                onTap: () => onDigit(d),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// Digits only. The icon variant went away with erase's move to the controls
// block — it was the sole caller that ever passed one.
class _PadButton extends StatelessWidget {
  const _PadButton({
    required this.label,
    required this.onTap,
    this.exhausted = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool exhausted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final isLight = brightness == Brightness.light;
    // Exhausted reuses _ControlButton's DISABLED palette (0xFF757575 in light,
    // cs.outline otherwise) rather than a fresh grey — that pair is already
    // shipping on disabled Undo/Redo/Hint and is therefore proven legible in
    // wallpaper mode, where a new colour would be a gamble against a photo
    // behind a frosted panel.
    //
    // Note the deliberate ambiguity: this is the disabled COLOUR on a button
    // that stays fully tappable. Grey here means "you've placed all of these",
    // not "you may not press this". onTap is untouched, by design.
    final fgColor = exhausted
        ? (isLight ? const Color(0xFF757575) : cs.outline)
        : (isLight ? Colors.black : cs.onSurface);
    // No decoration, by design: these buttons have no fill in any mode today.
    // Amit's light-grey / action-fill request is DEFERRED and out of scope for
    // this batch — this change is layout only. Do not add a fill here.
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w600,
            color: fgColor,
          ),
        ),
      ),
    );
  }
}

// ── Selection screen ───────────────────────────────────────────────────────────

class SelectionScreen extends StatefulWidget {
  const SelectionScreen({super.key, this.userScope});

  // Test seam. NULL in production — the scope resolves via currentUserScope(),
  // exactly as before. A widget test pumps this screen with no Firebase app
  // initialized, where that call throws [core/no-app]; passing a literal scope
  // is what makes the screen poppable in isolation. @visibleForTesting makes
  // the analyzer flag any production call site that ever passes it.
  @visibleForTesting
  final String? userScope;

  @override
  State<SelectionScreen> createState() => _SelectionScreenState();
}

class _SelectionScreenState extends State<SelectionScreen> with RouteAware {
  // A getter, deliberately NOT a cached `late final`: currentUserScope() stays
  // re-evaluated per use, so no stale uid survives a sign-out or an account
  // deletion while this screen is still mounted. Production behaviour is
  // bit-identical to the three direct currentUserScope() calls this replaced.
  String get _scope => widget.userScope ?? currentUserScope();

  int _gridSize = 9;
  Difficulty _difficulty = Difficulty.medium;
  PersistedGameState? _savedGame;
  bool _starting = false;
  final Random _seedRng = Random();

  // The route this screen's RouteAware is subscribed to (home '/' in the normal
  // path, or the unnamed post-signup route). Tracked so a repeated
  // didChangeDependencies re-subscribes only when the route actually changes —
  // subscribe() re-fires didPush(), which would otherwise double-log 'selection'.
  ModalRoute<dynamic>? _subscribedRoute;

  // How long a fresh generation is given to finish before the loading screen
  // appears. Below this, Play navigates straight into GameScreen with no
  // spinner ever shown — avoids flicker on the common (Easy/Hard-typical) fast
  // case. Above it, we're genuinely in the Medium/Expert-tail case and the
  // spinner is warranted.
  static const _kLoadingThreshold = Duration(milliseconds: 350);

  static const _difficulties9x9 = [
    Difficulty.beginner,
    Difficulty.easy,
    Difficulty.medium,
    Difficulty.hard,
    Difficulty.expert,
  ];
  static const _difficulties6x6 = [
    Difficulty.beginner,
    Difficulty.easy,
    Difficulty.medium,
    Difficulty.hard,
  ];

  List<Difficulty> get _availableDifficulties =>
      _gridSize == 9 ? _difficulties9x9 : _difficulties6x6;

  @override
  void initState() {
    super.initState();
    _reloadSavedGame();
  }

  // SelectionScreen is not a pushed route (AuthGate swaps it in as a child of
  // home), so a NavigatorObserver's didPush never sees it and screenViewObserver
  // cannot log it. Instead it subscribes to routeObserver and logs itself:
  // didPush fires on first arrival (subscribe() calls it immediately), and
  // didPopNext fires on RETURN from GameScreen/Settings/etc. — which is the
  // undercount fix the old initState-only log could not do (initState runs once
  // per mount, and returning here never remounts this screen).
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is ModalRoute<dynamic> && route != _subscribedRoute) {
      if (_subscribedRoute != null) routeObserver.unsubscribe(this);
      _subscribedRoute = route;
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void didPush() => unawaited(analytics.logScreenView('selection'));

  @override
  void didPopNext() => unawaited(analytics.logScreenView('selection'));

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    super.dispose();
  }

  void _reloadSavedGame() {
    GameStateRepository(_scope).load().then((s) {
      if (mounted) setState(() => _savedGame = s);
    });
  }

  void _onGridSizeChanged(int size) {
    setState(() {
      _gridSize = size;
      if (size == 6 && _difficulty == Difficulty.expert) {
        _difficulty = Difficulty.hard;
      }
    });
  }

  Future<void> _onPlay() async {
    // Synchronous re-entrancy guard: Dart is single-threaded, so a second
    // tap's callback cannot begin running until this one yields at its first
    // await below — this check (plus setState below, both before that first
    // await) is what actually prevents a double-tap firing two concurrent
    // generations, independent of whether the button has visually
    // re-rendered as disabled yet.
    if (_starting) return;
    final config = _gridSize == 9 ? GridConfig.classic9() : GridConfig.six();
    final target = _difficulty;
    unawaited(GameStateRepository(_scope).clear());

    setState(() => _starting = true);

    // Budgets for a FRESH game, resolved ONCE here and threaded into GameScreen
    // — never read inside GameScreen, whose _initFresh runs synchronously in
    // initState and would race this async load. The resume path ignores these
    // and uses the snapshot's budgets instead.
    final settings = await SettingsRepository().load();
    final hintBudget = settings.hintCount;
    final mistakeLimit = settings.mistakeLimit;

    // Pool read — slow 9×9 tiers only. A hit needs no generation future and
    // no threshold race at all; a miss (or a non-pooled tier) falls straight
    // through to the existing generate-and-race path below, unchanged.
    DifficultyResult? pooled;
    if (PuzzlePool.isSlowTier(config, target)) {
      final entry = await PuzzlePool().take(config, target);
      pooled = entry?.toDifficultyResult(config);
    }

    if (pooled != null) {
      if (!mounted) return;
      setState(() => _starting = false);
      await _navigateToGame(
        context,
        config,
        target,
        pooled,
        hintBudget: hintBudget,
        mistakeLimit: mistakeLimit,
      );
      _reloadSavedGame();
      _maybeRefillPool(config, target);
      return;
    }

    final seed = _seedRng.nextInt(0xFFFFFF);
    final future = generatePuzzleInBackground(config, target, seed);

    DifficultyResult? result;
    try {
      await Future.any([
        future.then((r) => result = r),
        Future.delayed(_kLoadingThreshold),
      ]);
    } catch (_) {
      // Generation threw during the race window — fall through to the
      // slow-path push below, which re-awaits `future` and shows the same
      // retry UI a later failure would. One error path, not two.
    }
    if (!mounted) return;
    setState(() => _starting = false);

    final fast = result;
    if (fast != null) {
      await _navigateToGame(
        context,
        config,
        target,
        fast,
        hintBudget: hintBudget,
        mistakeLimit: mistakeLimit,
      );
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(
          settings: const RouteSettings(name: 'game_loading'),
          builder: (_) => GameLoadingScreen(
            initialFuture: future,
            config: config,
            targetDifficulty: target,
            onResult: (ctx, r) => _navigateToGame(
              ctx,
              config,
              target,
              r,
              replace: true,
              hintBudget: hintBudget,
              mistakeLimit: mistakeLimit,
            ),
          ),
        ),
      );
    }
    _reloadSavedGame();
    _maybeRefillPool(config, target);
  }

  // Fire-and-forget: tops up the slow-tier bucket after this game's own
  // navigation has already resolved, so refill's compute() isolate runs
  // while the player is on the freshly-loaded board — never adds latency to
  // the read it replenishes. No in-flight guard: a rare concurrent
  // double-fire briefly overshoots a bucket to 3, which PuzzlePool.refill's
  // store-don't-drop design already tolerates — cheaper than adding state to
  // guard a non-problem. Called identically from both _onPlay tails (hit and
  // miss) so exactly one refill fires per game start, enforced by control
  // flow (the hit branch returns early) rather than a flag.
  void _maybeRefillPool(GridConfig config, Difficulty target) {
    if (!PuzzlePool.isSlowTier(config, target)) return;
    unawaited(PuzzlePool().refill(config, target));
  }

  // Single shared navigation tail — every FRESH-game path (pool hit, fast
  // generation, slow generation via GameLoadingScreen) funnels through here.
  // (Resume does not: _onResume pushes GameScreen directly.)
  //
  // ⚠️ THIS IS NOT THE INTERSTITIAL SEAM, despite reading like the obvious one.
  // This comment used to claim it was; it was wrong, and the reasons are worth
  // keeping so nobody re-proposes it:
  //
  //   1. It STACKS. On the slow path this is called from the onResult closure
  //      BELOW, which runs inside GameLoadingScreen while the spinner is on
  //      screen — a fullscreen ad there covers the spinner and then
  //      pushReplacement fires underneath it.
  //   2. It DELAYS a ready game. On the pool-hit and fast paths the puzzle is
  //      already generated and in hand, so an ad before navigating is pure added
  //      latency on a game that was ready to play — "ads must NEVER block or
  //      degrade play".
  //
  // The interstitial hooks the COMPLETION/ABANDON breakpoint instead, where the
  // game is already over and nothing is generating — see
  // _maybeShowExitInterstitial in _GameScreenState.
  Future<void> _navigateToGame(
    BuildContext context,
    GridConfig config,
    Difficulty target,
    DifficultyResult result, {
    bool replace = false,
    required int hintBudget,
    required int mistakeLimit,
  }) {
    final route = MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'game'),
      builder: (_) => GameScreen(
        config: config,
        targetDifficulty: target,
        pregenerated: result,
        hintBudget: hintBudget,
        mistakeLimit: mistakeLimit,
      ),
    );
    return replace
        ? Navigator.pushReplacement(context, route)
        : Navigator.push(context, route);
  }

  void _onResume() {
    if (_starting) return;
    final saved = _savedGame!;
    final config = saved.gridSize == 9
        ? GridConfig.classic9()
        : GridConfig.six();
    final diff = parseDifficulty(saved.targetDifficulty);
    if (diff == null) {
      unawaited(GameStateRepository(_scope).clear());
      setState(() => _savedGame = null);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        // Same 'game' name as the fresh-game push: resume lands the player on
        // the same screen, and splitting it would fragment the funnel.
        settings: const RouteSettings(name: 'game'),
        builder: (_) => GameScreen(
          config: config,
          targetDifficulty: diff,
          resumeFrom: saved,
        ),
      ),
    ).then((_) => _reloadSavedGame());
  }

  @override
  Widget build(BuildContext context) {
    final snap = _savedGame;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      // The banner lives here, NOT as the last child of the Column below. Play
      // is that Column's last child, so a banner appended there would be its
      // immediate neighbour — one thumb-overshoot from the primary button, which
      // is the accidental-tap trap CLAUDE.md's ad rules forbid. As a
      // bottomNavigationBar it is laid out BELOW the body, so the body's SafeArea
      // and its 24px Padding terminate above it and Play keeps its full
      // breathing room. Structural separation, not a tuned gap.
      //
      // SafeArea(top: false): bottomNavigationBar does NOT auto-inset, and
      // targetSdk 36 means Android 15+ force-enables edge-to-edge — without this
      // the banner sits under the gesture pill. Only the bottom inset is this
      // widget's business, hence top: false.
      //
      // This is the ONLY banner surface. There is no results SCREEN — completion
      // is a dialog over GameScreen, i.e. over the board — so the second banner
      // surface CLAUDE.md's ad rules allow does not exist yet to put one on.
      bottomNavigationBar: const SafeArea(
        top: false,
        child: BannerAdSlot(),
      ),
      body: AppBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                // The wordmark and the icons share a Row; the subtitle sits
                // BELOW it, outside. That is the whole point: the icons align to
                // the wordmark and the subtitle cannot influence them, because
                // it is not in their row.
                //
                // .center here is exact, not a fudge. The row's height is the
                // 48px button box; the wordmark's line box is ~34.5px, so
                // centring lands its cap-height centre at ~24.3px against the
                // icons' glyph-box centre at 24.0px — a ~0.3px difference, on
                // every device, with no constant to tune.
                //
                // Do NOT "fix" this with CrossAxisAlignment.baseline: FittedBox
                // reports its child's UNSCALED baseline (see
                // RenderFittedBox.computeDryBaseline — it says so in as many
                // words), and this wordmark is scaled on every phone narrower
                // than a Pro Max. Baseline alignment here would align against a
                // number that does not describe what is painted.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Splendid Sudoku',
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'Fraunces',
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ),
                    // Every gap in this group comes from IconButton's Material
                    // defaults: a 24px glyph centred in a 48x48 box, i.e. 12px
                    // of dead padding on every side. That left the book's ink
                    // only 12px from the wordmark while the gear's ink sat 12px
                    // INSIDE the row's right edge, on top of the 24px screen
                    // padding — asymmetric by 12px in both directions, from one
                    // cause. Translating the whole group by exactly that 12px
                    // ((48 - 24) / 2) pulls the gear's ink flush to the padding
                    // and opens the same 12px in front of the book. One offset,
                    // both halves. Transform does not affect layout, so the
                    // group's 144px width is unchanged.
                    //
                    // The buttons are ADJACENT — no spacers. Their own 12px of
                    // dead padding per side already yields a 24px ink gap, so an
                    // explicit gap on top of that just spreads the group out
                    // until it stops reading as one. The glyphs have unequal INK
                    // widths (menu_book fills its box, bar_chart has internal
                    // whitespace, settings is a circle), so the ink gaps still
                    // read slightly uneven — deliberately NOT corrected
                    // per-glyph: equalising what you SEE would put the tap
                    // targets on an uneven pitch, and touch beats optics here.
                    Transform.translate(
                      offset: const Offset(12, 0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.menu_book_outlined),
                            color: cs.onSurfaceVariant,
                            tooltip: 'Rules',
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                settings: const RouteSettings(name: 'rules'),
                                builder: (_) => const RulesScreen(),
                              ),
                            ),
                          ),
                          // Statistics sits BEFORE Settings (position swap only
                          // — same handlers, icons and tooltips, just reordered).
                          IconButton(
                            icon: const Icon(Icons.bar_chart_rounded),
                            color: cs.onSurfaceVariant,
                            tooltip: 'Statistics',
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                settings: const RouteSettings(
                                  name: 'statistics',
                                ),
                                builder: (_) => const StatisticsScreen(),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.settings_outlined),
                            color: cs.onSurfaceVariant,
                            tooltip: 'Settings',
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                settings: const RouteSettings(name: 'settings'),
                                builder: (_) => SettingsScreen(
                                  inGame: false,
                                  onThemeModeChanged: (isDark) {
                                    _themeModeNotifier.value = isDark
                                        ? ThemeMode.dark
                                        : ThemeMode.light;
                                  },
                                  onWallpaperChanged: (w) =>
                                      appWallpaperNotifier.value = w,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                // No SizedBox above this: the row's height is the 48px button
                // box against a ~34.5px wordmark, so centring already leaves
                // ~6.75px of air under the wordmark — close to the 4px this
                // used to have explicitly. Adding another 4 on top would
                // over-space it.
                Text(
                  'Choose your puzzle',
                  style: TextStyle(fontSize: 17, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 36),
                Text(
                  'GRID SIZE',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurfaceVariant,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _SizeOption(
                        size: 6,
                        selected: _gridSize == 6,
                        onTap: () => _onGridSizeChanged(6),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _SizeOption(
                        size: 9,
                        selected: _gridSize == 9,
                        onTap: () => _onGridSizeChanged(9),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 36),
                Text(
                  'DIFFICULTY',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurfaceVariant,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final d in _availableDifficulties)
                      _DifficultyChip(
                        difficulty: d,
                        selected: _difficulty == d,
                        onTap: () => setState(() => _difficulty = d),
                      ),
                  ],
                ),
                const Spacer(),
                if (snap != null) ...[
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: OutlinedButton(
                      onPressed: _starting ? null : _onResume,
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: cs.primary, width: 2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Resume · ${snap.gridSize}×${snap.gridSize} '
                        '${snap.gradedDifficulty[0].toUpperCase()}'
                        '${snap.gradedDifficulty.substring(1)}',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: cs.primary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: _starting ? null : _onPlay,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: cs.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Play',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SizeOption extends StatelessWidget {
  const _SizeOption({
    required this.size,
    required this.selected,
    required this.onTap,
  });

  final int size;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 64,
        decoration: BoxDecoration(
          color: selected ? cs.primary : cs.surface,
          borderRadius: BorderRadius.circular(12),
          border: selected ? null : Border.all(color: cs.outline, width: 1.5),
        ),
        alignment: Alignment.center,
        child: Text(
          '$size×$size',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _DifficultyChip extends StatelessWidget {
  const _DifficultyChip({
    required this.difficulty,
    required this.selected,
    required this.onTap,
  });

  final Difficulty difficulty;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label =
        difficulty.name[0].toUpperCase() + difficulty.name.substring(1);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? cs.primary : cs.surface,
          borderRadius: BorderRadius.circular(20),
          border: selected ? null : Border.all(color: cs.outline, width: 1.5),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
