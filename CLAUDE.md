# CLAUDE.md — Sudoku App

Project context for Claude Code. This file is auto-loaded each session. It defines what we are building, the scope boundary, conventions, and the path to store submission. Read it fully before scaffolding or writing code.

**Historical record lives in [`docs/HISTORY.md`](docs/HISTORY.md)** — completed-phase narratives, per-commit rationale for shipped work, and postmortems of resolved issues. It is reference-only; you do **not** need to read it to work on this project. Everything live — conventions, working discipline, current status, open items, the active phase — is in THIS file. If a rule appears in both, **this file is canonical.**

---

## What this is

A cross-platform Sudoku game for **iOS and Android**, free-to-play and **ad-supported**, with an optional one-time **"Remove Ads"** in-app purchase. Built from `Developer_Specs_v1`. The deliverable is two shipped apps (App Store + Google Play).

**Build stack:** Flutter (single codebase, both stores). State serializes cleanly for auto-save now and cloud sync later.

**The scope of this project is Part 1 (MVP / Phase 1) only.** Everything in Part 2 is explicitly out of scope — see the bottom of this file. Do not build Part 2 features unless told to. If a request seems to pull in Part 2 work, flag it and confirm before proceeding.

---

## The single most important correctness rule

**Every generated puzzle, in either grid size, must have exactly ONE unique solution.** Non-negotiable. The generator must verify uniqueness with a backtracking solver before serving any puzzle; reject and regenerate any puzzle that fails. This is the thing the app is judged correct or broken on — treat it as such.

---

## Working discipline (load-bearing — read before touching anything)

These are the standing rules of how this project is worked. They are not history and they are not negotiable defaults — they are how every session operates. If a rule here is also alluded to inside a shipped-work entry in `docs/HISTORY.md`, **the copy here is the canonical one**; a cold session must never have to read the archive to learn a live rule.

### Two-session split (never merged)

Two Claude sessions run this project and are never merged. A **PLANNING session (chat)** plans work, reviews diffs, writes Claude Code prompts, and approves. A **CLAUDE CODE session** executes file changes only. Code grounds in the real files and proposes a plan before writing any code, and waits for explicit approval — it does not start coding on its own. Rohan runs all flutter / analyze / test / emulator / build commands himself in his terminal; Code never runs `flutter run`.

### Git

- **`git add` with explicit named paths only. NEVER `git add -A` and NEVER `git add .`**
- **One git operation at a time, each individually approved.** Never blanket-approve ("yes, don't ask again").
- **Verify staging with `git status --short`** before committing.
- **`app/ios/Runner.xcodeproj/project.pbxproj` stays permanently UNSTAGED.** It carries local-only signing-team and deployment-target changes. It is real and necessary, but it is never staged and never committed.
- **Push to `origin` at the end of each clean feature.**

### Before every commit

- **`flutter analyze` must be at 0** — real output, actually run and read, never assumed.
- **Run `flutter test`** when touching anything the suite at `app/test/` covers (notably `persisted_game_state_test.dart`).
- **NEVER run `dart format`.** It reflows the committed short-style code into tall-style and churns whole files. Hand-indent instead.

### Device verification — iOS

- **Simulator for debug builds.** Physical-device *debug* builds crash on the iOS 26 JIT bug (see the Known limitation under Auth module build status) — this is a Flutter/Dart-VM tooling bug, not our code.
- **Profile mode for on-device testing.** Release builds are AOT and share the profile-mode code path.

### Device verification — Android

**Android must be TESTED, not assumed.** This ships to two stores, and until 2026-07-13 every device rule in this file was iOS-shaped. The first real Android emulator run surfaced **three separate Android-only bugs, none of them visible from iOS**, all of which had been latent for months (`8694745`, `7b329cc`, `d82aada`). A feature working on the iOS simulator says nothing about Android. Run it.

**✅ PHYSICAL-DEVICE VERIFIED (2026-07-13) — Samsung Galaxy A04e (SM-A042F, Android 14 / API 34), PROFILE mode, real hardware.** Sign-in against the real Firebase project over HTTPS, board, wallpapers, number pad, controls, applause, confetti, transitions. No stutter. The A04e is a **deliberately hostile test device** — low-end, small, low-density. If it is smooth there it is smooth everywhere; keep using it rather than a flagship. (This also answered the number-pad touch-target question — see Known deviations.)

**✅ ENFORCED EDGE-TO-EDGE VERIFIED (2026-07-14) — Android emulator, `Medium_Phone_API_36.1`, Android 16 / API 36, debug mode. CLEAN. `6375d58` HOLDS under enforcement.** This is the path that actually ships: API 36 is above the API 35+ enforcement line **and** matches the app's own `targetSdk` 36, so enforced edge-to-edge ran on hardware for the first time. Coverage was **all five screens** (selection, game, settings, statistics, rules) across **all three modes** (light / dark / wallpaper) — including the three screens with **transparent AppBars** (settings, statistics, rules), which are what produced the original status-bar bug. Findings: system-bar icons correct in every mode (dark on light, light on dark/wallpaper); **no content drawn behind the status or nav bars anywhere**; the number pad **clears the gesture pill with room** on every screen in every mode; and Settings scrolled to its true bottom ("Delete Account") is fully reachable and clear of the nav bar. `6375d58` (`appOverlayStyle` in `app_background.dart`) is now **device-verified under enforcement, not merely reasoned.**

- **⚠️ AND THERE WAS NO CHAIN — record this, because this file told you to expect one.** The stacking warning (three Android bugs on 2026-07-13 — `8694745`, `7b329cc`, `d82aada` — each only visible once the one in front of it cleared, so "fixed the Android bug" was wrong three times running) was **the correct prior to hold, and it did not fire**: nothing was behind the first thing, because there was no first thing. **Do NOT delete the stacking warning on the strength of this** — one clean run is not evidence the prior was wrong, and it remains the right expectation for the next Android-shaped surprise. It was cheap to hold and it cost nothing to be wrong about.
- **"Android must be TESTED, not assumed" was VINDICATED here, not refuted.** The reasoning that `6375d58` *should* hold turned out to be correct — and that is **exactly why you run the test**, not a reason to have skipped it. A prediction confirmed by a device run and a prediction never checked are not the same claim, and only one of them can be written in this file as verified.

**⚠️ The A04e is API 34 — still BELOW the enforcement line, and this does NOT change.** Android 15+ (API 35+) **force-enables edge-to-edge** for `targetSdk >= 35`, and Flutter's default `targetSdk` is **36** — so the app ships into enforced edge-to-edge, while the only Android **physical hardware** we own (API 34) is on the *pre-enforcement* path. **The A04e cannot see an enforced-edge-to-edge regression**, and the clean API 36 run above does not give it that ability — that limitation is *why* the emulator run was needed, and it survives the run unchanged. **The A04e remains the right hostile device for touch and performance, and the wrong device for anything touching the system bars.** Anything that touches the system bars gets an API 35+ device or emulator, every time — not the A04e, and not reasoning.

**PROFILE is the correct mode for a physical Android device. DEBUG cannot work there, and that is not a bug.** `emulatorHost` is `127.0.0.1`, which **on a real phone means the phone itself**, and `10.0.2.2` is an *emulator-only* alias for the host machine. So a debug build on a physical Android phone **cannot reach the host Mac's Firebase emulator suite at all** — there is no host to reach. Profile is `kDebugMode == false`, so it skips the emulator attach entirely and talks to real Firebase over HTTPS, which is also the truer test. **Do not try to debug-build a physical Android phone against the emulator suite and conclude something is broken** — nothing is. (Same conclusion as iOS, different reason: iOS is profile-on-device because of the iOS 26 JIT crash; Android is profile-on-device because debug's emulator host is unreachable.)

**Getting a debug build to talk to the emulators (Android EMULATOR only — see above):**

- The Firebase emulators must be bound to **`0.0.0.0`** (set in `app/firebase.json`). They default to `localhost`, and the Android emulator reaches the host Mac via `10.0.2.2` — which arrives as an *external* connection that a loopback-bound service refuses. `0.0.0.0` is a superset of loopback, so iOS is unaffected.
- **Start them from `app/`**, not the repo root — that is where `firebase.json` lives, and `firebase emulators:start` will not pick it up otherwise.
- **Cleartext HTTP is permitted to `10.0.2.2` in the DEBUG source set only** (`android/app/src/debug/res/xml/network_security_config.xml` + `src/debug/AndroidManifest.xml`). Android blocks cleartext from API 28 and the emulator speaks plain HTTP; without this, sign-in dies with `Cleartext HTTP traffic to 10.0.2.2 not permitted`. **Do NOT hoist it to `src/main` and do NOT use `android:usesCleartextTraffic="true"`** — either applies to RELEASE, which is a security regression and a Play Store flag. Verify after a release build:
  ```
  grep -i "cleartext\|networkSecurityConfig" \
    app/build/app/intermediates/merged_manifests/release/processReleaseManifest/AndroidManifest.xml
  ```
  Empty output = nothing leaked. (Note the build output is under **`app/build/`**, not `app/android/app/build/`.)

**Symptom → cause, black screen on Android:**

- **Pure black, no wallpaper, and nothing in the log after the two `Mapping ... Emulator host "127.0.0.1" to "10.0.2.2"` lines** → **`main()` hung before `runApp`.** The `await useAuthEmulator(...)` blocks (it *hangs*, it does not throw, so its `try/catch` never fires) when the emulator is unreachable. Now capped by `_kEmulatorAttachTimeout` (5s), so this specific hang is fixed — but the *diagnostic* stands for any future pre-`runApp` await.
- **This is NOT `AuthStatus.unknown`**, which is the tempting read. That path renders `_AuthSplash`, which paints `AppBackground` — and a fresh install defaults to the Twilight Hills wallpaper, so it would show **the wallpaper**, not black. **Wallpaper = app is running and stuck at `unknown`. Black = `runApp` was never reached.** Distinguishing the two took a log read plus that wallpaper-default deduction; do not re-derive it.

**The emulator's disk fills up, and it fails DISHONESTLY.** `INSTALL_FAILED_INSUFFICIENT_STORAGE` reads like a cosmetic warning and is not: it **silently breaks the install** and black-screens the app, producing the same symptom as a real bug. This is what actually cost an hour on 2026-07-13. If Android is behaving inexplicably, **check the emulator's disk before debugging the code.** Wipe data and give the AVD **8 GB**.

### Documentation

- **CLAUDE.md is updated as its own paired `docs(claude):` commit after each code commit.** Code commit first, doc commit second.
- **Status markers stay honest.** Simulator-verified is not device-verified; logic-reviewed is not verified. If something was not actually run, say so.
- **If a constraint matters, it goes in CLAUDE.md — not only in a session handoff.** Handoffs are ephemeral; this file is what survives. Twice on 2026-07-14 a live constraint (the Play-side "assumptions untested / expect stacked Android bugs" warning, and the deferred number-pad button fills) existed ONLY in a handoff and was recovered by accident. At the end of a session, anything that would change what the next session DOES belongs here, in the section it affects. A handoff is a summary of a session; CLAUDE.md is the state of the project.

---

## Engine build status (pure-Dart package in `engine/`)

The engine is complete — a standalone pure-Dart package, fully unit-tested. All 5 components passing together via `dart run --enable-asserts`. Committed at git commit 057f83a.

- **GridConfig** (`lib/src/grid_config.dart`) — DONE. Immutable geometry descriptor (boxRows × boxCols → size, digits, box index/origin math). 38 tests passing. Verified correct for both 6×6 (2×3 boxes) and 9×9 (3×3 boxes).
- **Board** (`lib/src/board.dart`) — DONE. Mutable state (GridConfig + flat cell list), peer computation, placement validity, isComplete/isSolved, defensive copy, bounds-checked setValue. 38 tests passing.
- **Solver** (`lib/src/solver.dart`) — DONE. `solve` (backtracking + most-constrained-cell heuristic) and `countSolutions` (uniqueness checker that short-circuits at the limit — used by the generator on every dug hole). Includes an `_isLegal` up-front guard that rejects contradictory boards immediately (without it, an illegal starting position causes a near-exhaustive hang). 17 tests passing.
- **Generator** (`lib/src/generator.dart`) — DONE. Builds a random complete solution (seeded MRV with shuffled digits), then digs holes in random order, keeping each removal only when `countSolutions(limit: 2) == 1`. Returns `GeneratedPuzzle(puzzle, solution)`. Supports optional `targetClues` and `seed`. 11 tests passing.
- **Difficulty grading** (`lib/src/difficulty.dart`) — DONE. Technique-based grader: naked single, hidden single, naked pair, hidden pair, pointing pair/box-line reduction; grades by hardest technique required; stalled puzzles split by clue-count proxy (see Known deviations below). Tier mapping: 9×9 = all five tiers; 6×6 = Beginner→Hard only (never Expert). 27 tests passing.

**Phase A — Flutter scaffold complete and running on iOS simulator.**

---

## Auth module build status (`app/lib/auth/`) — REAL-PROJECT SWAP LANDED (connected to `sudoku-b934f`; debug still on emulator)

Pulled into Part 1 on 2026-07-06 (Amit-authorized — see Decisions #4 above). Scope is **auth + profile only** — email/password sign-in via Firebase Auth (no phone/SMS) and a profile (first name, last name, email, region) written to Firestore `users/{uid}`. Does **not** extend to cloud sync of stats/settings/saved-game state — those stay on `shared_preferences`, untouched.

> **Per-commit history for this module (Steps 0–6b, the wordmark/Fraunces work, the real-project swap, the duplicate-app fix, log out, Firestore rules, in-app + web account deletion, account-scoped local data, the account-email row, and the profile-read fix) has MOVED to [`docs/HISTORY.md`](docs/HISTORY.md).** What remains below is the live state: standing decisions, active limitations, and open TODOs.

- **Auth flow = email/password (✅ RESOLVED — Amit-approved 2026-07-08):** `create`/`signInWithEmailAndPassword` — the only flow that works fully against the Auth emulator today with zero deep-link infra. True 6-digit email OTP isn't native to firebase_auth (phone/SMS only); email-link's production path needs Hosting + `linkDomain` + Universal/App Links (Dynamic Links dead Aug 2025). This is a deviation from CLAUDE.md's earlier "email-OTP" wording — **Amit signed off on email/password over the originally-specced OTP on 2026-07-08.** Email VERIFICATION (`sendEmailVerification`) layers on top at real-project swap (needs only project access, not deep-linking).
- ⚠️ **Known limitation — debug mode crashes on physical iOS device (not our code):** on iOS 26, physical-device **debug** builds (JIT) crash with `EXC_BAD_ACCESS` on Firebase's native init — a Flutter/Dart-VM tooling bug ([flutter#184254](https://github.com/flutter/flutter/issues/184254) / [flutter#184533](https://github.com/flutter/flutter/issues/184533)), triggered by Firebase's native startup work, not caused by anything in this module. Device-verified: simulator debug works, phone **profile** mode works (both launch and run correctly against the real LAN IP + emulator); only phone **debug** crashes. Release builds are AOT, same code path as profile — **unaffected**, confirmed via the phone-profile test standing in for it. Dev workflow until Flutter fixes this upstream: **debug on the simulator** (full hot reload), **profile mode on the physical phone** for on-device-specific testing.
- **iOS deployment target bumped 13.0 → 16.0** (`ios/Podfile` platform line + all three project-level `IPHONEOS_DEPLOYMENT_TARGET` entries in `project.pbxproj`) — required to satisfy `cloud_firestore`'s 15.0 floor; 16.0 chosen over 15.0 to match this file's own already-documented `iOS target: iOS 16+` baseline rather than introduce a second number. The `project.pbxproj` edit rides along in that file's standing never-staged/never-committed status (alongside the local signing-team change) — real, necessary, but permanently local-only.
- **`TODO(verify)` — partially resolved by commit 6b:** `main.dart`'s Firebase init used to be wrapped in `if (kDebugMode) { ... }` (see Step 3 above), which meant **profile-mode builds skipped Firebase init entirely**. As of 6b, `Firebase.initializeApp` runs unconditionally (all modes, `firebaseReady`-guarded) — so `AuthGate` no longer breaks in profile/release builds. Emulator ATTACHMENT (`useAuthEmulator`/`useFirestoreEmulator`) stays debug-only, unchanged — there's still no real backend for profile/release to reach, so the original "phone profile mode works... against the real LAN IP + emulator" claim from the Known-limitation bullet above remains UNVERIFIED and was out of scope for 6b (which only device-tested the simulator). Narrower TODO than before — **now RESOLVED (2026-07-09):** the real-project swap landed and a real profile-build-on-device signup was verified end-to-end against the real backend (see the "Real-backend END-TO-END verification" bullet below), closing this.
- **`TODO(verify)` — now live, not dormant, as of 6b:** `AuthGate` is wired into `main.dart` and actively trusts `authStatusNotifier`'s cached-local-trust initial emission for real routing on every launch (previously this risk had no actual consumer). Confirmed acceptable: `AuthGate` is a UX router, not a hard security boundary — no operation in this app treats client auth state as authoritative for a security decision; Firestore/Storage rules remain the real enforcement point (Firestore rules now DEPLOYED + LIVE on the real project per the "Firestore security rules" bullet below). Flagged, not resolved — revisit only if/when server-side revocation ever becomes a real product requirement.
- **`requireAuth` const:** single named const (lives in `auth/auth_gate.dart`), default `true` (mandatory sign-in before `SelectionScreen`). **Amit approved this current mandatory approach (`true`) on 2026-07-08 as the decision for now — the flip to `false` (optional sign-in) stays a live option he can invoke pre-launch, not foreclosed.** `TODO(decision)`: if/when that flip happens, the `false` branch is an **acknowledged stub for now** — it may route straight to a bare `SelectionScreen()` with no sign-in affordance designed yet; that affordance only gets designed if/when the flag actually flips. Not building it speculatively.
- **`TODO(privacy-labels)`:** adding Firebase Auth + Firestore SDKs, and collecting name/email/region, changes what Phase H's Apple App Privacy label and Google Play Data Safety form must declare (new SDKs, new data types collected). Flagging now so the two workstreams stay in sync at Phase H time — nothing to build for this yet, just don't let Phase H's privacy-label pass forget this module exists.
- Module status: `AuthGate` is live (wired into `main.dart` since Step 6b) and the app is now connected to the real Firebase project through the full real-project swap + Firestore rules above, **verified end-to-end against the real backend on-device (2026-07-09)**. This section is updated as each further commit lands (mirrors the Engine/Phase A–H build-status pattern above).

---

## Flutter app build status (`app/`)

The Flutter app is scaffolded in `app/` with the engine wired as a path dependency
(`engine: path: ../engine` in `app/pubspec.yaml`). Confirmed running on iOS 26.2
simulator (iPhone 17 Pro Max, iOS 26.2).

**Repo:** single mono-repo at `sudoku-app/` (engine's separate `.git` was removed;
history folded in). Latest: `2370fdb` (background-isolate generation + loading screen).

**Phases B–G are COMPLETE.** Their per-phase logs and per-commit rationale — along with the shipped Status row, difficulty-targeting fix, mistake-limit/hint-budget work, configurable budgets, wallpaper & layout polish, generation performance + background isolate, puzzle pre-generation pool, win celebration, and wallpaper-mode dialog legibility — have MOVED to [`docs/HISTORY.md`](docs/HISTORY.md).

**Next task: Phase H — AdMob banner/interstitial/rewarded, Remove-Ads IAP (StoreKit + Play Billing + Restore Purchases), UMP + ATT consent, Firebase Analytics + Crashlytics.**

**Open threads:**
- ~~**In-game exit / new-game affordance:**~~ ✅ RESOLVED in Phase F — explicit `×` exit button with abandon confirm.
- ~~**Auto-save & resume (Phase G):**~~ ✅ RESOLVED — see Phase G COMPLETE above.
- **PROPOSED follow-up (Phase H) — delete the now-dead `_hintUsed` flag.** Hints no longer disqualify a solve (Decisions #2, reversed 2026-07-13), so **nothing reads `_hintUsed`**: it is still set by `_onHint`, cleared by `_onResetGame`, and round-tripped through `PersistedGameState.hintUsed`, but has no consumer. It was **deliberately NOT deleted** in that change: dropping the field means a saved-game schema bump (v3 → v4), and that version gate **hard-discards** existing saves — anyone mid-game on the prior build would lose it on upgrade, which was unacceptable for a build being handed to Amit. Delete it in Phase H alongside a schema bump that is happening anyway (the `hints` → `hintsRemaining` key rename is already parked there). Marked `TODO(phase-h)` at the field in `main.dart`.
- **PROPOSED follow-up — cache profile-completeness locally per-uid** to remove the cold-launch network dependency and delete the launch spinner. Today every launch of a signed-in user blocks routing on a Firestore `users/{uid}` read (`_SignedInGate`), because that read is what decides SelectionScreen vs profile completion; the welcome screen now covers the wait, but the dependency is still there. **The read is `ProfileService().fetchProfile(uid)` returning a `UserProfile?`, with `.isComplete` read off it** (`auth_gate.dart:97`, latched once per session via `??=`). Named here because `docs/HISTORY.md` still calls it `isProfileComplete` — the old signature — and that archive is verbatim-by-policy and is **not** being rewritten; this line is the canonical name. Caching "profile complete" in a per-uid `shared_preferences` key (account-scoped, same pattern as stats/settings) would make cold relaunch fully offline and let a timed-out read proceed safely. **Deliberately NOT done in the welcome-screen batch** (2026-07-13): it adds a new persisted key and a cache-invalidation surface (stale "complete" flag, server-side doc deletion) — that is a feature with its own correctness questions, not a cosmetic change, and it gets its own commit and its own thinking. Until then, an errored profile read still holds the welcome screen until restart (the pre-existing no-`hasError`-branch TODO in `auth_gate.dart`).

### Phase H — ACTIVE / NEXT (AdMob, IAP, consent, analytics)

**Scope:** AdMob banner/interstitial/rewarded, Remove-Ads IAP (StoreKit + Play Billing + Restore Purchases), UMP + ATT consent, Firebase Analytics + Crashlytics.

#### Workstream 1 — Firebase Analytics + Crashlytics — CODE COMPLETE (`44a0c66`), ⚠️ NOT DEVICE-VERIFIED

Five events (`game_started`, `game_completed`, `game_failed`, `hint_used`, screen views), all on **existing** call sites. Analytics sits behind `AnalyticsService` (`app/lib/analytics/analytics_service.dart`) — Firebase impl + no-op impl + a single global, assigned exactly once at `main.dart:175` (the only assignment in the tree; the declaration and its no-op default are `analytics_service.dart:183`). Crashlytics is in `analytics/crash_reporting.dart` (both Dart error handlers). Collection for BOTH is gated on `!kDebugMode`.

**⚠️ CONSENT IS NOT ONE LEVER — IT IS THREE. The earlier claim in this file ("consent gates the ENTIRE surface by flipping that ONE global") was FALSE, and false in the silent direction.** Believing it would ship a consent violation that produces no crash, no analyzer error and no failing test — just events collected without consent. The three levers, and what each one actually reaches:

- **(a) Swap the global to `NoopAnalyticsService`.** Reaches the **four events** (`game_started`, `game_completed`, `game_failed`, `hint_used`) and the **explicit `logScreenView('selection')`** at `main.dart:2270` — and only because those five read the global **at call time**.
- **(b) `setAnalyticsCollectionEnabled(false)` — the ONLY lever that reaches the `FirebaseAnalyticsObserver`. (a) CANNOT.** `navigatorObservers: analytics.navigatorObservers` (`main.dart:238`) is read **once, when `MaterialApp` builds**. The global is assigned in `main()` **before `runApp`**, and `SudokuApp` is a `StatelessWidget` whose only rebuild triggers are `_themeModeNotifier` and `appWallpaperNotifier` — **neither is touched by consent.** So swapping the global to the no-op leaves the **already-installed observer attached to the Navigator, still logging `screen_view` on every push.**
- **(c) `setCrashlyticsCollectionEnabled(false)` — separate, and must be called separately.** **Crashlytics is not behind the `analytics` global at all**: no interface, no no-op impl, no post-`main()` toggle. Nothing you do to `analytics` affects it.

**The SOURCE was right and the DOC was wrong** — `analytics_service.dart`'s own header comment already said "swap the global to `NoopAnalyticsService` **and/or** call `setAnalyticsCollectionEnabled(false)`"; this file's summary compressed the `and/or` away. Trust the header comment. **Still true, and still the reason the interface exists: never gate at the individual call sites** — a missed one is a silent consent violation. The three levers above are all central; none of them is a call site.

- **The "gameplay never imports `firebase_analytics`" line was a claim of fact and is NOT structurally true — it is a convention with nothing enforcing it.** `main.dart:6` imports `package:firebase_analytics/firebase_analytics.dart` directly (it needs `FirebaseAnalytics.instance` at line 173 to construct the service), and `main.dart` is also where every gameplay screen **and** every call site lives. The discipline currently **HOLDS** — all five call sites do go through the global — but no import barrier exists in the one file that would need it. **Do NOT "fix" the import**; it is load-bearing for the wiring in `main()`. Just know that nothing stops the next call site from reaching past the interface.

- **⚠️ STATUS: WIRED, NOT VERIFIED.** `flutter analyze` 0, `flutter test` 11/11, `flutter build apk --debug` OK. **No event, no screen view, and no crash report has been seen on a device or in a console.** Crashlytics onboards in the Firebase console **on first report** and has received none. Do NOT write "Crashlytics working" anywhere until a report lands.
- **✅ FIRST-PROFILE-RUN GATE — CLEARED on BOTH platforms (2026-07-14). The back-out risk is dead; the batch stays.** The gate existed because `firebase_core` moved **4.11.0 → 4.12.0** when the plugins were added and **stayed there** (the pinned plugins' `^4.11.0` is a floor, not a pin — nothing forces it down), while **Auth and Firestore were LIVE, real-backend verified, and had never run on 4.12.0.** The check was: confirm **sign-in AND the `users/{uid}` profile read still work** before concluding anything else, with `firebase_core` as first suspect and the batch backing out if either regressed. **Both confirmed, profile mode, physical hardware, real backend:** **iOS** (physical iPhone) — sign-in works, the profile read resolves, lands on `SelectionScreen`, no hang; **Android** (physical Samsung A04e, API 34) — same, no hang. **`firebase_core` 4.12.0 does NOT break Auth or Firestore.** Recorded rather than deleted because the reasoning is why it was checked — re-run this same check on any future `firebase_core` bump.
  - **⚠️ The gate clearing says the DEPENDENCY is safe. It says NOTHING about analytics, which is still WIRED, NOT VERIFIED** (see the STATUS bullet above — no event, no screen view, no crash report, and DebugView has not been run because it is blocked on GA4 access; see the internal-traffic-filter bullet below).
  - **⚠️ MISDIAGNOSIS TRAP, and this is exactly when someone hits it: the shared `try`.** `main.dart:162–181` awaits `initCrashReporting()` **first**, and all three lines (`initCrashReporting` → `setAnalyticsCollectionEnabled` → the `analytics = FirebaseAnalyticsService(...)` assignment) **share ONE `try`**. If Crashlytics init throws, the assignment is never reached and **`analytics` silently stays the no-op.** Symptom: **zero events in DebugView, and no error anywhere** — the catch only `debugPrint`s. Anyone debugging an empty DebugView will start at analytics; **the bug is one layer up.** Check the `debugPrint` before suspecting the events.
- **⚠️ `firebase_analytics` 12.4.4 / `firebase_crashlytics` 5.2.5 are BROKEN ON PUBLISH — held at 12.4.3 / 5.2.4.** They import `FirebasePlugin` from `firebase_core`, which 4.12.0 (the newest published) neither defines nor exports — renamed from `FirebasePluginPlatform` in a `firebase_core` that has not shipped, and they declared `^4.12.0` anyway. **This fails at LINK time, not ANALYZE time: `flutter analyze` was CLEAN and `flutter test` died with `Type 'FirebasePlugin' not found`.** The full diagnosis and the one-second grep that re-checks it live in a comment at the pins in `app/pubspec.yaml`. **Do not lift them on a green analyze.**
  - **⚠️ Wording correction — they are NOT "exact pins", they are HALF-OPEN RANGES.** `pubspec.yaml:69–70` read `'>=12.4.3 <12.4.4'` and `'>=5.2.4 <5.2.5'`. Semantically identical **today** (only 12.4.3 / 5.2.4 can satisfy them), so nothing is broken and **the constraints are correct as written — do not touch them.** But the earlier "exact pins, not carets" phrasing is what would let a future editor widen the upper bound believing it harmless, which **reopens the `FirebasePlugin` link break.** The upper bound IS the pin.
  - **✅ Re-verified 2026-07-14 against the real tree:** `firebase_core` resolves at **4.12.0** (`pubspec.lock`), and the re-check grep recorded in the `pubspec.yaml` comment was re-run against the pub-cache and **REPRODUCES the diagnosis** — 12.4.3 / 5.2.4 extend `FirebasePluginPlatform` (real, from `firebase_core_platform_interface` **7.1.0**); 12.4.4 / 5.2.5 extend `FirebasePlugin`, which `firebase_core` 4.12.0 does not export. **The pins are correct.**
- **⚠️ Screen views: an observer ALONE would have silently omitted the app's most-viewed screen.** `FirebaseAnalyticsObserver` sees only PUSHED routes — and (a) no route in this app had a name, so it would have logged **nothing**, and (b) `SelectionScreen` is not a route at all: `AuthGate` swaps it in as a child of `home`. Not a crash, not an analyzer error — **quietly wrong numbers we would have trusted.** Fixed with `RouteSettings` names on **8 pushes** + an explicit `logScreenView` in `SelectionScreen`, and a `nameExtractor` that returns null for `/` (the home route is five different screens depending on auth state). **Residual, known:** that explicit call is in `initState`, which runs once per MOUNT — returning from `GameScreen` does not remount `SelectionScreen`, so `selection` **undercounts** against `game`/`settings`. Do not read it as a true screen count. A `RouteAware` subscription is the real fix; it lands with the auth screens in the consent workstream.
  - **⚠️ "8 named" is right. "8 routes" is NOT — there are NINE, and the ninth is covered BY ACCIDENT.** `auth_gate.dart:530` — the `PageRouteBuilder` in `_PostSignupWelcome` that `pushReplacement`s into `SelectionScreen` — carries **no `settings:`**, so the observer logs nothing for it. It is only covered because that push mounts a **fresh** `SelectionScreen`, whose `initState` fires the explicit `logScreenView('selection')`. **Accident, not design, and nothing in the code says so.** A future change that stops remounting `SelectionScreen` on that path silently drops the signup funnel's last screen view.
  - **⚠️ For the RouteAware fix, before it is written: adding explicit logging to `WelcomeScreen` would DOUBLE-LOG.** The gate's `WelcomeScreen` (an `AuthGate` swapped child, no route) and the post-signup `'welcome'` push (`auth_gate.dart:358`, a **named** route the observer already sees) render **the SAME widget**. Only one of the two is a route. Log the widget and the named-route path fires twice.
- **⚠️ The `!kDebugMode` gate does NOT seal the GA4 property.** **PROFILE is `kDebugMode == false`**, and profile is exactly how this app is device-verified on BOTH platforms — so **verification runs write to the REAL GA4 property**, indistinguishable from real users. The gate kills the continuous source (every hot reload, every dev session), not the bounded one. **GA4 has no delete.**
- **⚠️ The GA4 internal-traffic filter is a LIVE FRAGILITY, not a fix — AND IT IS NOT ROHAN'S TO CONFIGURE. BLOCKED ON AMIT.** It is the console-side tool for the above. **The earlier claim here ("Rohan configures it — he has Firebase Admin") was FALSIFIED in the console on 2026-07-14: Firebase Admin is NOT GA4 access.** Firebase → Project settings → Users and permissions shows Rohan as **Editor + Firebase Admin**, and **amit.saxena@sarusinc.com as OWNER**, with "to modify users and permissions settings, ask a project owner." The GA property is `sudoku-b934f`, **property ID 544349648**, under **GA account 400149128** — **and Rohan is not a user on it.** **The ask (Amit-blocked, alongside the Play Console role and App Store Connect — see Store submission → Access/roles):** add **1.rohanrsinha@gmail.com** to **GA account 400149128, property 544349648, with EDITOR on the property.**
  - **⚠️ CONSEQUENCE — DebugView verification of Workstream 1 is BLOCKED on this.** That is why nothing in this workstream is device-verified: it is not that the check was skipped, it is that the console cannot be opened. Analytics stays **WIRED, NOT VERIFIED** until this access lands.
  - **The IP fragility is unchanged and still live once access does land:** the filter is **IP-based, and the testing IP is not stable** (two countries; a phone that may be on cellular). **If the IP changes, the filter SILENTLY STOPS FILTERING** — no error, no warning, just dev events landing in production data. Same failure shape as the screen-view finding above: quietly wrong data. Re-check the filter whenever the network changes.
- **⚠️ OPEN ITEM — iOS native crash frames are UNSYMBOLICATED. Decide BEFORE submission, not during.** Crashlytics' dSYM-upload build phase lives in `project.pbxproj`, which is **permanently unstaged**, so it was deliberately NOT added. Dart errors (both handlers) carry Dart stack traces and are unaffected — **only native iOS frames lose their symbols.** Three options: **(1)** leave it (current state); **(2)** add the build phase in Xcode locally — it would ride in `project.pbxproj`'s never-committed status, which makes **iOS symbolication a MACHINE-LOCAL property**, the same class of undocumented decision that produced the status-bar bug; **(3)** run `firebase crashlytics:symbols:upload` manually at release time — no pbxproj, but a step someone must remember.
- **Crashlytics Gradle plugin `3.0.7`** is read from `firebase_core`'s own `firebase:` block (`crashlytics_gradle_plugin_version`, the same field the FlutterFire CLI reads to write the `google-services` `4.4.4` line) — **not guessed.** Re-read it from that field on any `firebase_core` bump. Verified by a real APK build.

**⚠️ Expectation-setting for the Android half — read before estimating this phase.** The **Play-side assumptions in this repo are UNTESTED as a class**, not just individually: nothing here has been through a real Play submission. **`targetSdk` 36 and the Data Safety form are the two likeliest sites of the next Android-shaped surprise.** And expect them to **STACK, not to arrive as a single blocker** — the three Android bugs found on 2026-07-13 (`8694745`, `7b329cc`, `d82aada`) each only became *visible* once the one in front of it was cleared, so "fixed the Android bug" was wrong three times in a row. Budget for a chain, not a fix.

**✅ The enforced-edge-to-edge gap — the one concrete instance this block used to name — is CLOSED** (API 36 emulator, all five screens, all three modes, clean; see Device verification → Android). **⚠️ EVERYTHING ELSE ABOVE STANDS, AND IS NOT SOFTENED BY IT.** Do not read "edge-to-edge was fine" as "Android is fine." One gap closing is **not** evidence the others will close — the Play-side assumptions are still untested as a class, `targetSdk` 36 and the Data Safety form are still the two likeliest sites, and the stacking prior is still the right one to hold. The gap that closed is the one we went and *looked* at; the rest are still unlooked-at, which is the whole point.

**Deferred to Phase H:**
- **⚠️ OPEN DECISION, needed BEFORE store submission — Aurora Gradient starves the statistics tables in wallpaper mode, and the legibility gate never measured them.** The gate only ever measured the **board region**; the statistics tables, rules prose and settings rows are painted over the same wallpaper and were never measured at all. Aurora's grey difficulty labels are barely readable on its pale orange-pink band (observed, API 36 emulator, 2026-07-14). **This is a documented defect on a shipping screen with a shipping wallpaper, and it is NOT fixed.** Three ways out — **(1)** widen the gate to the app's other text surfaces and re-measure; **(2)** restrict or remove Aurora; **(3)** accept it. Pick one before the store listing goes out. Full write-up, including why Aurora was already the marginal one: **[`docs/ASSETS.md`](docs/ASSETS.md) → "⚠️ KNOWN HOLE — the gate only ever measured the BOARD"**. Recorded here as well as there specifically because an item living only in `ASSETS.md` will not be looked at during submission prep.
- **Saved-game schema v3 → v4 (one bump, three riders).** Do these together, since the version gate hard-discards existing saves and one bump should carry all of it: (a) delete the dead `_hintUsed` flag and `PersistedGameState.hintUsed`; (b) rename the persisted key `hints` → `hintsRemaining`; (c) **persist AND restore `_isReplay`** — add the `PersistedGameState` field, write it in `_saveGame`, and read it back in `_restoreFromSnapshot`. Adding the field alone is a no-op; **the restore side is what actually closes the resumed-replay best-time gap** in Known deviations.
- **Hint button badge** (remaining-count shown on the button itself): intentionally NOT built this session. The `N/3` strip counter plus the button disabling at 0 already cover it; a badge would be redundant right now. Revisit alongside rewarded-ad hints, when the button's role expands (watch-ad-for-hint) and a badge earns its place.
- **Rewarded-ad hints** (watch ad → +1 hint): confirmed Phase H feature. The budget model (`_hintsRemaining`) was chosen specifically to make this a ~one-line add (`_hintsRemaining++`).
- ~~An ad-granted hint will also set `_hintUsed = true`, disqualifying that game from best-time records~~ — **OBSOLETE as of 2026-07-13:** hints no longer disqualify a solve from best times at all (Decisions #2, reversed). An ad-granted hint therefore has no best-time consequence to design around; `_hintUsed` is now dead (see the open item below).
- **Loading-screen ↔ interstitial-ad coordination point:** the post-race navigation branch in `SelectionScreen._onPlay` (`app/lib/main.dart`) — where fast-path-vs-`GameLoadingScreen` is decided — is the natural hook for the new-game interstitial (CLAUDE.md's ad rules already call out "when starting a new game" as a valid breakpoint). Nothing ad-related built yet; just flagging the exact hook point so Phase H coordinates the ad and the generation spinner rather than colliding them.

### Architecture decisions (`app/lib/main.dart`)
- **Board rendering:** `CustomPaint` + `_GridPainter` (single canvas pass), not
  widget-per-cell. `GestureDetector` on the canvas with hit-testing:
  `cellSize = constraints.maxWidth / config.size`.
- **Givens:** tracked app-side as `List<List<bool>> _isGiven` — a snapshot of
  non-zero cells captured at load time. The engine's `Board` doesn't flag givens;
  the app layer owns that distinction.
- **Repaints:** `_boardVersion: int` increments on every value or notes change and
  is passed into `_GridPainter`; `shouldRepaint` checks it. Shake animation drives
  its own repaints via `super(repaint: shakeAnimation)` on the painter, independent
  of setState.
- **Notes:** `List<List<Set<int>>> _notes` parallel to the board; cleared on final
  value entry. Mini-grid positions use `config.boxRows/boxCols` so both 6×6 and 9×9
  lay out correctly without special-casing.
- **Hints:** `_solution` is a `Board` deep-copy of the generated solution, stored in
  `initState` alongside `_puzzle` (from `result.solution`). `_onHint` prefers the
  selected cell if it is a non-given empty cell, otherwise auto-picks the first empty
  non-given cell in row-major order. Calls `_pushUndo` before mutating so hints are
  fully reversible. Sets `_hintUsed = true` for Phase E best-time gating (distinct
  from `_hintsRemaining`, the 3-hint budget counter — see Post-Phase-G polish above).
- **Replay ("Play this again", `bf6e961`) — GAME-OVER dialog only, never the win dialog.** Rebuilds the same puzzle from `_isGiven` (play mutates `_puzzle` in place, so the mask is the original position), via `_onResetGame({bool asReplay = false})` — the single shared path for both reset and replay. A replay resets budgets to the GAME's own `_hintBudget`/`_mistakeLimit` (never a Settings re-read, same rule as resume) and re-arms `_gameStarted` so the first DIGIT records `started`, not the button press. **A replay can never set a best time:** `_isReplay` gates `StatsRepository.recordGameCompleted`'s new `eligibleForBestTime` (default `true`); `started`/`completed` still record. `isNewBest` is computed where the write happens, so the "New best time!" line is suppressed by the same condition — do not add a second one. **The invariant is `_isReplay`'s SINGLE ASSIGNMENT SITE (`_onResetGame`) — protect that, not a read count.** `_onResetGame`'s default `asReplay: false` is what CLEARS a stale replay when the player resets afterwards, and a second assignment site is what would let the flag go stale. (The old wording here said "exactly ONE read site (`_checkWin`)". That was a **proxy** for the real rule and it stopped being literally true the moment analytics needed the value too — `44a0c66` hoists it to one local inside `_checkWin` feeding both the best-time gate and `game_completed`, which is one field read with two consumers. It will stop being true again at the v4 bump. **Count the assignments; the reads are free.**) **Do NOT add this button to the win dialog** — replaying a board you just solved is a memorisation run, and it would hand the player a record they didn't earn. Losing is the check that keeps the replay honest.
- **New-game flow (D-4, superseded by the Generation performance work — see that section for full detail):** `SelectionScreen` is the root route (`SudokuApp.home`). Generation itself now lives in engine `PuzzleService.generateForDifficulty` (not app-layer `_GameScreenState._generateForDifficulty`, which no longer exists), and `SelectionScreen._onPlay` is async: it races `generatePuzzleInBackground` (runs on a background isolate via `compute()`) against `_kLoadingThreshold` (350ms) — under threshold, pushes `GameScreen` directly with the already-computed `pregenerated` result (no spinner); over threshold, pushes `GameLoadingScreen`, which awaits the same in-flight generation and `pushReplacement`s into `GameScreen` on success. `_difficulty` is set from `result.actualGrade` (computed once, inside the loop) rather than a separate re-grade call. 9×9's sweep now front-loads Medium at `(24 + step).clamp(24, 26)` and gives Hard a swept target (`30 - step * 2`, not `null`); 6×6 is unchanged — still an early-return single pass with `_difficulty` set from `widget.targetDifficulty` directly (see Known deviations). "New Game" in the completion dialog calls `Navigator.popUntil(route.isFirst)`, returning to `SelectionScreen`; the new `GameScreen` push creates a fresh `_GameScreenState`, so all per-game fields reinitialize in `initState` with no manual reset.
- **Stats persistence (E):** `StatsRepository` uses `shared_preferences` with stable string keys `sudoku_stats_{uid}_{gridSize}_{difficulty.name}` (e.g. `sudoku_stats_abc123_9_medium`) — **superseded `sudoku_stats_{gridSize}_{difficulty.name}`; uid-namespaced as of `fddb94d`**, see "Account-scoped local data" under Auth module build status; takes the uid as a constructor arg. Each value is a compact JSON blob `{"s":started,"c":completed,"b":bestTimeSecs}` — `b` omitted when null. Stats are keyed on `_difficulty`: actual graded difficulty for 9×9, requested tier for 6×6 (technique grader only yields Beginner on 6×6 — see Known deviations). `_gameStarted` bool in `_GameScreenState` gates the first-digit-entry `recordGameStarted` call (fires once per game session, never reversed).
- **Settings persistence (F):** `SettingsRepository` uses `shared_preferences` with stable keys `sudoku_setting_{name}` (e.g. `sudoku_setting_show_errors`). Four bool values, all default `true`. Loaded in `GameScreen.initState()` via `.then()`; reloaded after `await Navigator.push(settings)` on return. No auto-pause on settings open — timer runs during the brief settings visit (not cheating-relevant). `_showErrors` is rendering-only: gates the `conflict` local variable in `_GridPainter._drawValue` only.
- **Dark mode (pulled from Part 2 into Part 1 — COMPLETE):** `AppTheme.light` / `AppTheme.dark` in `app/lib/app_theme.dart` — M3 `ColorScheme.fromSeed().copyWith()` for both modes; `surfaceTint: Colors.transparent` disables elevation tinting. Module-level `_themeModeNotifier` (`ValueNotifier<ThemeMode>`, private to `main.dart`) drives `MaterialApp.themeMode`; pre-loaded from `SettingsRepository` before `runApp()` so dark-mode users see no light flash. Grid painter uses `_GridColors` struct (factory constructors `.light()` / `.dark()`, plus `.wallpaper()` — see below) chosen by `Theme.of(context).brightness` plus an explicit `wallpaperActive` flag. Toggle lives in Settings > APPEARANCE; wired into `SettingsScreen` via `onThemeModeChanged: ValueChanged<bool>?` callback (notifier stays private, avoids circular import). Two-way only (Light / Dark), default Light, moot while a wallpaper is active. Persisted as `darkMode: bool` in `SettingsData` under key `sudoku_setting_dark_mode`.
- **Wallpaper backgrounds (COMPLETE, see fuller section above):** `Column` non-flex children get **unbounded max-height** from Flutter — this is why the board's `AspectRatio` was never actually height-protected by the surrounding `Expanded` and could overflow on short devices; fixed by wrapping it in `Flexible(fit: FlexFit.loose)` specifically (not `Expanded`, which would stretch it into a non-square rectangle whenever there's vertical headroom). Worth remembering for any future layout work in this same `Column` — don't assume `Expanded` alone bounds a non-flex descendant's size.

---

## Testing rule (IMPORTANT — read before running any test)

- Run tests with **`dart run --enable-asserts test/<file>.dart`** in the **FOREGROUND only**. The `--enable-asserts` flag is required — plain `dart run` strips assert statements, causing assert-based tests (e.g. Board.setValue bounds checks) to silently pass when they should fire.
- **NEVER use `dart test`** — its harness stalls between tests on this machine (stalls are not code bugs; they're the harness). `dart run` on the test file executes the suite directly and works reliably.
- **Never background test processes and never poll output files in loops** — doing so spawned multiple stray dart VMs that pinned CPU and produced phantom "hangs." One blocking run at a time.
- If a run appears to hang: it is almost always either (a) stray leftover dart processes — check `ps aux | grep -i dart | grep -v grep` and `pkill -9 dart` — or (b) a genuine bad-input edge case in one specific test (time the suspect call directly in isolation before assuming the infrastructure is at fault).
- **Flutter app smoke test** (`app/test/widget_test.dart`): pumps **`SelectionScreen` directly** — `MaterialApp(home: SelectionScreen(userScope: 'test_uid'))`, with `SharedPreferences.setMockInitialValues({})` in `setUp` (the screen's `initState` loads the saved game through `GameStateRepository`) — and asserts it renders `'Play'`. Run via `flutter test test/widget_test.dart` from `app/`. Use as a quick regression gate after app-layer changes. This is separate from the engine tests above — `flutter test` works fine for Flutter widget tests; the `dart run` / no-`dart test` rule applies only to the engine package.
  - **It is a SCREEN-RENDER gate, NOT a launch gate — and it must not be "restored" to pumping `SudokuApp`.** It did pump `SudokuApp` until `c3eeaea`, and was therefore **red for months**: `SudokuApp.home` is `AuthGate` and `requireAuth` is a const `true`, so in a bare `pumpWidget` with no Firebase, `authStatusNotifier` sits at `AuthStatus.unknown` forever and `AuthGate` renders the deliberately content-less `_AuthSplash` — `SelectionScreen` is never reached. Even past that, `_SignedInGate` blocks routing on a Firestore `users/{uid}` read. A true launch test would have to fake **both** Firebase Auth **and** Firestore; that is a real piece of work with new dev dependencies, not a one-line finder fix. Nothing in the repo tests app launch today, and that is a known, accepted gap.
  - `SelectionScreen.userScope` is an `@visibleForTesting` optional override and **exists only for this test.** It is `null` in production, where the scope still resolves per-use via `currentUserScope()`. Do not pass it from production code — the analyzer will flag you if you do.
  - **This test catches a class of failure `flutter analyze` CANNOT SEE, and it has now done so for real.** The analyzer resolves the *declared* API surface; `flutter test` runs the CFE, which actually **LINKS** it — and the link is where a missing supertype explodes. On 2026-07-14 `flutter analyze` was **at 0** while `firebase_analytics` 12.4.4 was structurally unusable (`Type 'FirebasePlugin' not found`); the smoke test is the ONLY test that imports `main.dart`, so it is the only thing that would ever have caught it. **A green `flutter analyze` is not evidence that the app links.** Run `flutter test` before every commit that touches dependencies — not just when the suite's own subject changed. (Second time in two days this test has earned its keep; the first was the `c3eeaea` rewrite that made it able to pass at all.)

---

## Known deviations / post-launch

- **A resumed replay can set a best time (known, accepted gap, `bf6e961`).** `_isReplay` is **not persisted** — `PersistedGameState` has no field for it and the schema is frozen at v3 (a bump hard-discards existing saves). So a player who starts a replay, backgrounds, and resumes comes back as a NON-replay and can take a record on a board they've already seen. Accepted deliberately over the only schema-free alternative — suppressing autosave during a replay — which would destroy the board on backgrounding and break the "no data loss on backgrounding/foregrounding" requirement. Trading a guaranteed data-loss bug for a rare, deliberate-effort exploit is the wrong trade. **Fix rides in with the Phase H v4 bump** (see Phase H deferred list), not before.

- **Red digits and the mistake counter are DIFFERENT checks, and they diverge in both directions.** Not a bug — undocumented until now, and load-bearing for any user-facing copy about either.
  - **Red** (`_GridPainter._drawValue`, `main.dart`) = `showErrors && !given && !puzzle.isValidPlacement(r, c, v)`. `Board.isValidPlacement` (`engine/lib/src/board.dart`) walks `peersOf` and fails if any **peer** (same row, column, or box) already holds that value. It is a **self-consistency check on the board as it currently stands. The solution is never consulted.**
  - **The mistake counter** (`_onDigit`, `main.dart`) = `if (_solution.valueAt(r, c) != digit) _mistakeCount++`. It is a **correctness check against the hidden solution.**
  - **They diverge BOTH ways:** a wrong digit that happens to duplicate nothing is a **silent mistake** — it increments the counter and renders black. And a **correct** digit can render **red** by clashing with a wrong digit the player entered earlier, while not incrementing the counter at all.
  - Consequences: red is not "you made a mistake", and the mistake counter is not "count of red digits". `RulesScreen`'s copy states the true rule and deliberately does not equate them. Do not "fix" red to consult the solution — that would turn it into a free error-checker and defeat the mistake limit (same reasoning as the greyed-out number-pad digits). **Amit has been told and understands the divergence (2026-07-14) — specifically that a player can sit one mistake from losing with a board that looks completely clean, and that a correct digit can render red.** It is the design, not a bug; a later report of it as one should be closed against this line.

- **Number-pad button fills (light grey in light/wallpaper, action-fill in dark) — NOT built, and SIGNED OFF as deferred (Amit, 2026-07-14).** Amit asked for these, was told they were deferred, and **accepted the deferral.** This is not an oversight and not a to-do: **do not build them speculatively.** The pad ships as-is for Part 1. If they are ever revived it is a deliberate, asked-for change — not a helpful improvement.

- **Number-pad touch targets are under BOTH platform guidelines — deliberate, and now PHYSICALLY VERIFIED (2026-07-13).** The 9×9 pad is a single row of nine (Amit's explicit request, replacing an earlier two-row 1–5 / 6–9 layout). Measured worst case on a 375pt screen in wallpaper mode: **~33pt per button**, against Apple's 44pt minimum and Android's 48dp. Erase was moved out of the pad and into the controls block precisely because ten buttons would have driven this to ~24pt. This deviation had lived **only as a code comment in `_NumberPad.build` (`main.dart`)** — it is recorded here as of 2026-07-13.
  - **The guideline deviation stands. The usability concern behind it is ANSWERED.** Verified with a real finger on a **Samsung Galaxy A04e (SM-A042F, Android 14 / API 34)** — a low-end, small, low-density physical phone, chosen as a deliberately hostile test device. **No mis-taps.** The guideline number is still out of spec and an accessibility audit would still flag it; what is now known is that it does not actually mis-tap in the hand, on the worst hardware we have. Do not "fix" this by shrinking the digits or re-splitting the pad without asking — the single row is a product decision, not an oversight. **Erase-out-of-the-pad applies at BOTH grid sizes, 6×6 as well as 9×9 — Amit was told this consequence of his own single-row request and accepted it (2026-07-14).**

- **Hard-vs-Expert proxy (9×9):** the difficulty grader splits the stalled-puzzle bracket by clue count (clues ≤ 25 → Expert; > 25 → Hard) rather than real advanced-technique detection (X-Wing, Swordfish, XY-Wing, etc.). Marked `TODO(post-launch)` in `lib/src/difficulty.dart`. To be confirmed with Amit; first post-launch enhancement candidate.
- **6×6 difficulty is a clue-density proxy:** the technique-based grader reliably yields only Beginner for 6×6 regardless of clue count (confirmed by a 220-puzzle probe: easy=2, medium=0, hard=1 out of 220). Generation targets fixed clue-count band tops and `_difficulty` is set directly from the requested tier — no grade-match loop. Bands: Beginner=20, Easy=17, Medium=14, Hard=12 (practical floor=11, 100% unique-solution rate confirmed by probe). Distinct from 9×9 where real technique grading applies. Marked `TODO(post-launch)`.
- **9×9 Medium is structurally rare in the technique grader (mitigated, not eliminated):** a clue-count → grade yield probe (`probeMediumYield`, see Generation performance section above) showed Medium tops out at ~30% yield (at 24 clues) and is ~0% above 28 clues, across the full 24–34 range tested. This isn't a tuning miss — it's how the technique-based grader's difficulty boundaries fall on 9×9. A2 (`6fd2441`) mitigates it: front-loading the best-yield clue count and capping Medium's attempts at 25 dropped the fallback rate from 8–10% to 6% (both sweep directions were probed; 24-front-load won). The residual 6% fallback (serves Easy, per the existing `bestSoFar` tie-break-to-easier policy) and the generation wall-time tail are **not sweep-fixable** — real fixes are a pre-generation pool or improving the grader's Medium detection (see Post-launch code-health TODO below). Not a correctness bug; `bestSoFar` always serves a labeled puzzle.
- **iOS force-kill lifecycle save gap:** Swiping an app away directly from the app switcher without first backgrounding (swipe-to-home) may not fire `didChangeAppLifecycleState(paused/inactive)`, so a force-killed session can lose elapsed time accrued since the last mutation or pause. Normal backgrounding (swipe-to-home) and system-triggered suspensions are covered. Platform limitation, accepted for MVP. **Narrowed by `4be75ee`:** normal backgrounding now auto-pauses and freezes the timer (see Post-launch code-health TODO below), so this gap is now force-kill-only.
  - **Scope: the BOARD is never at risk — only the CLOCK is.** `_saveGame()` runs on every mutation (digit, note, erase, undo, redo, hint) as well as on pause and on lifecycle `inactive`, so cells, notes and undo history are already on disk. What a force-quit can lose is **only the elapsed time since the last move**, because elapsed time is written **as a side effect of mutations** rather than on its own cadence. Worst case is a player who sits and thinks for ten minutes, then force-quits: the board survives intact, the clock rolls back to their last move.
  - **Likely fix (not done):** persist elapsed time on a **timer** — piggyback the existing 1s ticker, writing `elapsedMs` periodically (or at a coarser interval, e.g. every 5–10s, to limit `shared_preferences` writes) instead of relying on a mutation to carry it. That reduces the worst-case loss to the flush interval and needs no schema change (`elapsedMs` is already a `PersistedGameState` field). Deferred, not attempted.
  - **User-facing:** `RulesScreen`'s Pause copy discloses this caveat honestly ("the board is still saved, but the clock may lose the seconds since your last move"). If this is ever fixed, that sentence must be updated too — it is the only place the limitation is stated TO THE PLAYER.

---

## Post-launch code-health TODO

These came out of a full deep-dive code review (engine + app layer) done this session. The codebase was found to be in good shape overall. A handful of items had real-world failure modes and were fixed immediately, across two review passes (`bd60304`, then `34d981b`/`2cf10c2`/`4be75ee`); everything else below is deliberately deferred to post-launch. (Distinct from "Known deviations" above: those are intentional product/difficulty decisions; this section is code-quality findings.)

**Deferred to post-launch:**
- **Board bounds checking:** `Board._index(row, col)` has no row/col range assert — only `setValue` asserts the value. An out-of-range row/col would either throw `RangeError` or silently read/write the wrong cell. No current caller passes bad coordinates, so it's latent. Cheap hardening: add `assert(row/col in [0, size))` to `_index`. Fold in opportunistically.
- **Peer-list allocation:** `Board.peersOf` allocates a new `Set` on every call; `isSolved` and the solver call it heavily. Fine at play-time (81 cells, win-check only), but it's the hot path during generation's attempt loop. **Update:** generation HAS since been profiled twice (`probe_9x9.dart`, see Generation performance section) — the actual bottleneck was the clue-sweep targets (Hard digging to near-minimal clues, Medium fishing a near-dead yield zone), not peer-list allocation; A1/A2 fixed both without touching this. Caching peer lists per `GridConfig` (they're static per geometry) remains a valid but now lower-priority optimization — do not touch pre-launch.
- **Solver reentrancy:** `Solver.countSolutions` uses instance-level mutable state (`_solutions`, `_solutionLimit`), so a `Solver` instance is not reentrant. Safe today (the generator uses its own solver serially, one call completing before the next), but shared/re-entrant/async use would corrupt silently. Either make `_count` pass counts via recursion params, or document the non-reentrancy. Low priority.
- **main.dart size / state management:** the whole game screen is a single ~1780-line `_GameScreenState` holding many bool flags with manual reset paths. It's cohesive and works, but it's the main architectural debt: every new terminal-state flag must be added to every guard AND to `_onResetGame` (the discipline that added `_failed` correctly this session). Post-launch, the natural refactor is extracting game state into a controller/`ChangeNotifier`, leaving the widget as pure render. Part-2-scale; do NOT attempt under the launch deadline.
- **Structural generation wall-time tail (Medium/Expert):** sparse-board `countSolutions` cost during digging — confirmed via `probe_9x9.dart` at N=50: Expert p90 ~7s/max ~17s, Medium p90 ~10s/max ~14s (measured on Mac in release mode; worse on phone). Proven NOT fixable by sweep tuning (two probe-verified rounds, both directions). Currently **hidden** from the user by the background-isolate loading screen (`2370fdb`) — the tail still costs real wall-clock/battery, it's just no longer visible as UI jank. Two real fixes were identified: (a) a pre-generation puzzle pool — **now COMPLETE**, all 3 steps landed (`ef089df`/`f669603`/`a87ca84`); see "Puzzle pre-generation pool" section above for full design/status. Note the pool *hides* this cost (pays it ahead in the background) rather than reducing it — the underlying generation cost below is unchanged. (b) improve `DifficultyGrader`'s Medium detection on 9×9 (real engine surgery — likely needs its own dedicated test suite given how load-bearing the grader's correctness is) — **remains deferred to post-launch**, not started.
- **`_kLoadingThreshold` (350ms, in `app/lib/main.dart`'s `_SelectionScreenState`) is a judgment call, not a measured optimum:** Easy/Hard median generation time is ~600ms, so the loading spinner will appear on some fast-tier games too, not just the genuinely slow Medium/Expert tail. Acceptable for now; if the spinner feels like it shows too often in practice, raising the threshold toward ~650ms keeps Easy/Hard spinner-free at the cost of a slightly longer silent wait on Play before either path resolves.

---

## Platform & technical baseline

| Item | Requirement |
|---|---|
| iOS target | iOS 16+ |
| Android target | Android 9 (API 28)+ |
| Orientation | Portrait primary (tablet/landscape is Part 2) |
| Offline | Core gameplay fully playable offline. Ads simply don't load offline and must NEVER block or degrade play |
| Persistence | Local on-device storage: game state, settings, stats, Remove-Ads purchase status |
| Screen support | Scale cleanly from iPhone SE up to large phones |
| Ad SDK | Google AdMob (mediation is Part 2) |
| Consent | Google UMP (GDPR) + Apple ATT prompt on iOS |
| Analytics | Firebase Analytics + Crashlytics |
| iOS build SDK | Must build with iOS & iPadOS 26 SDK or later (Apple enforcement since Apr 28 2026) |
| Android target API | Confirm current required `targetSdkVersion` at build time (rises yearly; was API 35 for new apps in 2025, API 36 following) |

---

## Engine architecture — build grid-size aware from day one

The generator, solver, conflict detection, highlighting, and unique-solution check must be **parameterized by grid geometry**, NOT hard-coded to 9×9. Box shape differs per size:

- **6×6** — numbers 1–6, six **2×3 rectangular** boxes.
- **9×9** — numbers 1–9, nine **3×3** boxes.

Box geometry (rows×cols per box) is a parameter the whole engine respects. This keeps 6×6 cheap and makes future variants straightforward. Do not assume square sub-boxes anywhere.

**Difficulty is governed by required solving techniques + clue count, not random clue removal alone.** "Beginner" must be genuinely gentle; "Expert" genuinely demanding.

- **9×9:** five levels — Beginner, Easy, Medium, Hard, Expert.
- **6×6:** subset — Beginner, Easy, Medium, Hard (hardest tiers add little in the smaller solution space).

Puzzles must feel instant. Pre-generate/cache a small pool per size in the background if needed.

---

## Part 1 feature checklist (the build scope)

### Grid & generation
- Player selects **grid size (6×6 / 9×9) and difficulty** when starting a new game.
- On-device generation for both sizes, no server call.
- Unique-solution verification before serving (see correctness rule above).

### Game board
- Renders selected size with heavier border lines delineating boxes.
- Scales to fill space cleanly at either size.
- Visual distinction between given/fixed numbers (uneditable) and user-entered numbers.
- Tap to select a cell; selected cell clearly highlighted.
- Readable and tappable on the smallest supported screen, both sizes.

### Number input
- On-screen number pad adapts to size: 1–6 (6×6) or 1–9 (9×9), plus erase/clear.
- **Notes / pencil-marks mode:** toggle for small candidate numbers; multiple per cell; entering a final answer clears that cell's notes.
- Only empty (non-given) cells accept input.

### Gameplay aids
- **Mistake/error detection:** flag conflicts with row/column/box (e.g. red). Setting to turn on/off.
- **Highlighting:** on selection, highlight row, column, box; optionally highlight same-number instances.
- **Undo / Redo:** unlimited (or generous).
- **Hints:** reveal correct value of a chosen/auto-selected cell. Track and optionally limit hint count per game (configurable).

### Game flow & state
- **New Game:** grid-size + difficulty selection.
- **Auto-save & Resume:** closing mid-game restores exact board state including notes, timer, undo history.
- **Pause/Resume:** pausing hides the board and stops the timer (anti-cheat).
- **Timer:** elapsed time shown during play; hideable via settings.
- **Win detection:** on correct complete fill, show completion screen (time, difficulty, congratulatory state).

### Player statistics (core — a launch feature)
Tracked and displayed **per difficulty level**, and **separately for 6×6 and 9×9**:
- **Best (fastest) completion time** — updates only on a successful completion beating the prior record for that level+size.
- **Success %** = (successful completions ÷ games started) × 100, per level+size.

Rules to remove ambiguity:
- A game **counts as started** once the player enters their first number (idle opens don't count).
- A game **counts as success** when completed correctly. It counts against success % when abandoned, when a new game is started without finishing, or on a fail (if a lose condition is later added).
- Present stats grouped by grid size (a 6×6 "Hard" best is not comparable to 9×9 "Hard").
- **RESOLVED — hinted games — ⚠️ REVERSED 2026-07-13 (Amit request), see Decisions #2:** a game completed using hints counts as a completion **and is now eligible for best-time records**. The earlier rule on this line (hinted solves excluded from best times, gate best-time updates on hint-free completion) is **superseded and no longer implemented** — there is one best time, and every completion competes for it. **One exception, and only one: a REPLAY** (game-over dialog → "Play this again", `bf6e961`) records `started` and `completed` but is **never** eligible for a best time — it is a second run at a board the player has already seen. This is **not** a hint rule; hints remain fully eligible.

Display: a Statistics screen listing each level's best time + success %, grouped by grid size. Optionally surface the relevant best time on the difficulty-selection screen as motivation.

### Settings (minimum)
- Toggle error detection.
- Toggle timer visibility.
- Toggle same-number highlighting.
- Toggle sound/vibration (basic).
- Reset/clear current game.
- Remove Ads / Restore Purchases access point.

### Non-functional
- Launch to usable state in under ~2s on mid-range hardware.
- No crashes or data loss on backgrounding/foregrounding mid-game.
- All gameplay works offline.
- Clean, uncluttered, all-ages UI.
- Keep the core loop (select cell → enter number → feedback) extremely responsive — this is what users judge the app on.

---

## Advertising (core — part of launch, not an afterthought)

**Guiding principle: ads generate revenue without ruining the concentration Sudoku requires.** Placement discipline protects retention, which protects long-term revenue.

Formats at launch:
- **Banner:** bottom of menu/home and results screens only. NEVER over or adjacent to the active puzzle board.
- **Interstitial:** at natural breakpoints only (after completion/abandon, when starting a new game). NEVER mid-puzzle. Frequency cap (e.g. ≤1 per 2–3 min, not on first session/game).
- **Rewarded (opt-in):** player chooses to watch for a benefit — extra hints, undo/continue, or a bonus puzzle. First-class part of the design.

UX rules:
- No ads during active solving.
- No accidental-tap traps; safe spacing around all controls; never flush against number pad or board.
- Interstitials skippable per network rules; never on app launch before any user action.
- If an ad fails to load (offline/no fill), proceed normally with no error shown.

Consent & compliance (required at launch):
- Google UMP consent flow + iOS ATT prompt before any tracking/personalized ads.
- Non-personalized ads as fallback when consent declined.
- Complete Google Play Data Safety + Apple App Privacy accurately for the ad SDKs.

**Remove Ads purchase:**
- One-time IAP permanently disabling all banner + interstitial ads. Rewarded ads remain (opt-in).
- Purchase status stored locally (cloud sync is Part 2).
- **Restore Purchases** option required (Apple).
- Must use Apple IAP/StoreKit and Google Play Billing — external payment links for digital goods are rejected.

---

## Analytics (yes, with disclosure)

Firebase Analytics + Crashlytics — a single analytics + crash stack covering both, integrating cleanly alongside AdMob. **Collecting usage statistics to improve future releases is standard and permitted on both stores, provided it is disclosed and handled correctly.** Collect privacy-friendly product analytics: games started/completed per difficulty+size, completion times, hint/undo usage, daily-challenge engagement, screen/feature usage, session length/retention, crash/performance, and ad interactions (impressions, rewarded-ad completions). Track ad metrics (eCPM, fill rate, ARPDAU) here too. This directly informs difficulty tuning, ad-frequency tuning, and feature decisions.

- Prefer **aggregate / pseudonymous** data. No names, contacts, precise location, or sensitive data — none of it is needed.
- Disclose consistently across Apple Privacy Nutrition Label + privacy manifest, Google Data Safety form, and the privacy policy.
- Honor ATT (iOS) and UMP consent before any tracking-based analytics/personalized ads; fall back to non-personalized/aggregate when declined.
- Data minimization + a stated retention period in the privacy policy. If accounts are added later (Part 2), wire analytics identifiers so they can be deleted alongside an account-deletion request.

---

## ✅ Audience decision — RESOLVED: general-audience

The app targets a **general audience** (not child-directed). This unlocks the **standard AdMob configuration** — normal banner, interstitial, and rewarded formats with full ad serving. Google Play Families / Apple Kids / COPPA child-directed restrictions do **not** apply. In the AdMob console, set the app's content rating and audience to general-audience and configure ad content settings accordingly. Store listings should reflect a general-audience rating. Build the normal ad path (no child-directed ad settings).

---

## Account & access state (real-project + store, as of 2026-07-09)

Consolidated here so a cold session knows what exists without re-explaining. This is current-state, NOT a go-live clearance — Apple/Play verification is still pending. (The Firestore region choice is now RESOLVED — see below.)

- **App display name is "Splendid Sudoku" — the technical identifiers are UNCHANGED and must stay that way.** The user-facing/store name is **Splendid Sudoku**; the Firebase project is `sudoku-b934f`, the iOS bundle ID `com.sarus.sudokuApp`, the Android application ID `com.sarus.sudoku_app`, and the Firebase project's console display name is still "Sudoku". **This name/ID mismatch is expected, not a misconfiguration** — do NOT "fix" it by renaming the project, the bundle IDs, or the app registrations. Those IDs are baked into `GoogleService-Info.plist`, `google-services.json`, `firebase_options.dart`, the AdMob/store registrations, and every `firebase deploy` target; renaming any of them is a breaking change with no upside. Display name lives in the store listings and the iOS/Android app manifests only.
- **Firebase project "Sudoku" (`sudoku-b934f`)** — EXISTS and **the app is now connected to it** (real-project swap, commit `f216c89` — see Auth module build status). Rohan has **Editor + Firebase Admin** access as 1.rohanrsinha@gmail.com (Editor was added 2026-07-09 to supply the `serviceusage.services.use` permission the CLI rules deploy needed). **Firestore DB created: location `nam5` (US multi-region), Standard edition, Native mode — the `nam5` region is PERMANENT/irreversible (now set, no longer a pending choice).** **Blaze** (pay-as-you-go) plan enabled; Auth **Email/Password provider ENABLED** (Email-link/passwordless OFF). **Three** apps registered — iOS `com.sarus.sudokuApp`, Android `com.sarus.sudoku_app`, and a **Web app** (`1:13878342611:web:0c5eabfe9fb374608af526`, added 2026-07-10) that exists solely to give the web account-deletion page a browser `apiKey`/`appId`. Note `flutterfire configure` registered only iOS+Android, so `app/lib/firebase_options.dart` still throws `UnsupportedError` on `kIsWeb` — the web config is hardcoded in `web-deletion/public/index.html` and is deliberately NOT wired into the Flutter app. Debug builds still run against the local emulator (`.firebaserc` unchanged, defaults to `demo-sudoku-app`); profile/release hit the real project.
  - **⚠️ Firebase Admin is NOT GA4 access — they are separate permission systems, and this caught us (2026-07-14).** **Amit (amit.saxena@sarusinc.com) is the project OWNER**; Rohan cannot modify users and permissions. The GA property (`sudoku-b934f`, **property ID 544349648**, GA account **400149128**) has **no Rohan user on it at all**, so **Google Analytics DebugView / the internal-traffic filter are unreachable today.** Pending ask to Amit: add **1.rohanrsinha@gmail.com** to GA account **400149128**, property **544349648**, **EDITOR** on the property. This is what blocks device-verification of Phase H Workstream 1 (see Phase H).
- **AdMob** — account created by Amit; Rohan has Admin access. Apps/ad-units not set up yet (Phase H).
- **D-U-N-S** — ready for the company. Feeds **verified organization** account creation on Play/Apple. **This is what exempts the app from Play's 14-day closed-testing gate** — that gate applies only to *personal* accounts created after Nov 13 2023; DUNS-verified *org* accounts are exempt regardless of account age (see corrected Decision #3). What still needs confirming with Amit: (a) the Play account is actually set up as a verified ORG account (not personal), and (b) Rohan's access/role for compliance forms + submission.
- **Apple Developer org enrollment** — submitted, verifying (~6 working days).
- **Google Play org account** — not yet started.
- **Publishing entity** — "The Golden Girls LLC". Use this exact legal name for App Store / Play seller name and all account consistency.
- **What this unlocks:** the whole login feature (incl. real email verification — now live and verified end-to-end on the real project, 2026-07-09) + the analytics/Crashlytics/real-ad-unit majority of Phase H. Only IAP + store submission wait on Apple/Play verification.

---

## Store submission checklist (build in from first submission, not patched later)

> Verified against Apple/Google docs as of June 2026; both update periodically — re-confirm at submission time.

### ⏰ Timeline risk — working assumption
- **Google Play closed-testing rule (reasoning CORRECTED 2026-07-09):** the 14-day-with-12-testers closed test applies **only to PERSONAL developer accounts created after Nov 13 2023**. **DUNS-verified ORGANIZATION accounts are EXEMPT regardless of account age** — so the exemption here is because the app publishes under a verified *org* account (The Golden Girls LLC), NOT because the account is "established" or "has published before" (that earlier framing was factually wrong and is removed). What still needs confirming with Amit before submission: (a) the Play account is actually set up as a **verified ORG account** (not personal) — that's the whole basis of the exemption — and (b) Rohan's access/role (item below). If it turns out to be a personal account, the 14-day gate would apply and could land in the final week, so confirm the org-account setup early.
- **Access/roles (three asks, all Amit-blocked, one now CONFIRMED-MISSING rather than merely unconfirmed):** confirm whether Rohan is added to the company's **Play Console** and **App Store Connect** with a role that can complete the Data Safety form, App Privacy details, signing, and submission — or whether builds are handed to the company to submit. This affects how the compliance prerequisites below get done. **Third ask, and this one is not a "confirm" — it is a known gap:** Rohan has **no Google Analytics access** (Firebase Admin ≠ GA4; verified in the console 2026-07-14). Add **1.rohanrsinha@gmail.com** to **GA account 400149128, property 544349648, EDITOR**. **Without it, Phase H's analytics cannot be device-verified at all** — DebugView is unopenable. Ask for all three together.

### Apple App Store prerequisites
- App Privacy details declared in App Store Connect (covering app + all third-party SDKs).
- **Privacy Manifest (`PrivacyInfo.xcprivacy`)** required — declares tracking, data types, required-reason APIs. Every third-party SDK must ship its own manifest + signature, so use up-to-date SDK versions.
- ATT prompt before any cross-app tracking (IDFA).
- Public, login-free **privacy policy URL** — linked in App Store Connect and accessible in-app. Missing/gated = instant rejection.
- HTTPS for all network calls; declare `ITSAppUsesNonExemptEncryption`.
- Remove Ads via Apple IAP/StoreKit only.
- Built with iOS & iPadOS 26 SDK or later.
- Working support URL, all UI functional (no placeholder/broken buttons), demo notes if anything is gated.

### Google Play prerequisites
- **Data Safety form** — mandatory, must match the binary and the privacy policy.
- **Privacy policy** required to complete the form.
- HTTPS for all ad/analytics traffic (answer "encrypted in transit" = yes).
- **Target API level:** new apps must target **API level 36 (Android 16) as of Aug 31 2026** — confirm the Android build targets API 36 (`targetSdkVersion`/`compileSdkVersion` 36). (Was "confirm at build time"; pinned specific from 2026-07-08 research.) **Note what targeting 36 implies at RUNTIME, not just at submission: API 35+ force-enables edge-to-edge, so the app draws behind the status and navigation bars.** The system-bar styling for this is done (`6375d58`, `appOverlayStyle` in `app_background.dart`) but is verified only on API 34 hardware, which is below the enforcement line — see Device verification → Android.
- **Android Developer Verification** — a separate identity-verification requirement for developers distributing to certified Android devices, rolling out globally through 2027 (distinct from the Play org-account/DUNS check above). Track it — it may add an identity-verification step before/at distribution; confirm status with Amit closer to launch.
- Account deletion path — accounts now DO exist (auth pulled into Part 1, see "Auth module build status"). This is triggered pre-launch; needs a real deletion path (Auth user + Firestore `users/{uid}` doc) before submission, not deferred. **Status (2026-07-10): the IN-APP flow is BUILT and REAL-BACKEND VERIFIED** — Settings → Delete Account, typed-`DELETE` confirmation + password re-auth, deleting the `users/{uid}` doc then the Auth user (commits `d3f3a23`/`b072300`/`6b334c1`/`d689a8d`; see "In-app account deletion" under Auth module build status). Simulator-verified, then confirmed on a physical device (profile build) against the real `sudoku-b934f` backend on 2026-07-10: a real account deleted through the app left **neither** an Auth user **nor** a `users/{uid}` doc in the console. **The public, login-free web deletion page** (Firebase Hosting) — separately mandatory for this form and for Apple — is now **BUILT, real-backend verified, and DEPLOYED LIVE at <https://sudoku-b934f.web.app>** (commit `de7e2c5`, `web-deletion/`; deployed 2026-07-10). **Both deletion paths are complete.** **Remaining action at submission time (not a blocker):** paste that URL into the Data Safety form (and App Store Connect). **Deployed ≠ submitted** — nothing has been submitted to either store.
- Families policy if children are a target audience (ties to the audience decision above).

---

## Conventions

- Architect game state to **serialize cleanly** — enables auto-save (Part 1) and cloud sync (Part 2) without rework.
- Keep ad and IAP code isolated behind interfaces so the "Remove Ads" state and future mediation are easy to wire.
- Engine (generation/solving/validation) is pure Dart, grid-size aware, and unit-tested independently of UI — especially the unique-solution guarantee.
- Integrate UMP + ATT correctly from the first build; retrofitting is painful and risks rejection.
- Instrument analytics so ad frequency can be tuned against retention rather than guessed.

---

## OUT OF SCOPE (Part 2 — do not build unless explicitly asked)

For reference only, so these are recognized and deferred, not started:
- **A. Engagement/Retention:** Daily Challenge, extended stats dashboard, achievements/badges, difficulty progression/unlocks.
- **B. Personalization:** additional themes/UI customization, expanded sound/haptics, auto-pencil/smart notes, customizable input layout.
- **C. Cloud sync:** cross-device continuity of game state (stats, settings, saved game). **Note:** account/auth itself was pulled INTO Part 1 on 2026-07-06 (Amit-authorized) — see "Auth module build status" below. This line now covers only the cloud-*sync* half of the original item; login/profile is no longer out of scope.
- **D. Learning:** interactive tutorial, technique hints (naked single etc.), camera import/scan-and-solve.
- **E. Competition/Social:** leaderboards, head-to-head/multiplayer, share results.
- **F. Variety:** Killer/16×16/Diagonal/Color Sudoku, puzzle packs.
- **G. Ad optimization:** mediation/multiple networks, A/B testing, more rewarded opportunities, ad-revenue analytics, additional purchases.
- **H. Accessibility/Reach:** VoiceOver/TalkBack, scalable fonts, high-contrast, color-blind-safe highlighting, localization, deeper analytics.

If any of these come up, confirm with Rohan before building — they are deliberately deferred to protect the MVP timeline.

---

## Decisions
1. **Audience:** ✅ RESOLVED — general-audience. Standard AdMob config, no child-directed restrictions.
2. **Hinted games in stats:** ✅ RESOLVED — **REVERSED 2026-07-13 (Amit request).** Hinted games count as a completion **AND are now eligible for best-time records** — every completed solve competes for the best time, hints or not. There is deliberately **ONE** best time: no separate hint-free record, no asterisk, no hint flag stored beside the time. The `!hintUsed` gate is gone from `StatsRepository.recordGameCompleted`, which no longer takes a `hintUsed` argument at all. **Stats schema unchanged** (`{s,c,b}`) — nothing to migrate; best times recorded under the OLD rule survive, and historical hinted solves were never written and cannot be recovered, so the new rule applies **going forward only** (accepted). The prior rule ("a hinted game cannot set a best time", to keep records honest) is superseded — see the Part 1 checklist's Player-statistics section, which is now stale on this point.
3. **Company store accounts:** 🟡 **Reasoning CORRECTED 2026-07-09** — the Play 14-day/12-tester closed-testing gate does NOT apply because the app publishes under a **DUNS-verified ORGANIZATION account** (org accounts are exempt regardless of age; the gate targets only *personal* accounts created after Nov 13 2023). The earlier "established / has-published-before account" reasoning was factually wrong and is removed. Still to confirm with Amit before submission: (a) the Play account is set up as a **verified ORG account** (not personal) — the basis of the exemption — and (b) Rohan's access/role for compliance forms and submission.
4. **Accounts pulled into Part 1:** ✅ RESOLVED (2026-07-06) — Amit authorized moving account/auth from Part 2 into Part 1. Scope is **auth + profile only**: email/password sign-in (Firebase Auth, no phone/SMS — Amit-approved 2026-07-08 over the originally-specced OTP) and a profile (first name, last name, email, region) written to Firestore `users/{uid}`. **Sharp boundary: this does NOT extend to cloud sync of game state** — stats, settings, and saved-game/resume data stay on-device via the existing `shared_preferences` repositories, untouched by this workstream; cross-device continuity of that data remains Part 2 (OUT OF SCOPE item C, cloud-sync half). `requireAuth` is a single named const, default `true` (mandatory) — **Amit approved this current mandatory approach on 2026-07-08; the flip to `false` stays a live option** he may still invoke pre-launch (see "Auth module build status" below). Region selection and real-Firebase-project wiring are still pending.
