# CLAUDE.md — Sudoku App

Project context for Claude Code. This file is auto-loaded each session. It defines what we are building, the scope boundary, conventions, and the path to store submission. Read it fully before scaffolding or writing code.

---

## What this is

A cross-platform Sudoku game for **iOS and Android**, free-to-play and **ad-supported**, with an optional one-time **"Remove Ads"** in-app purchase. Built from `Developer_Specs_v1`. The deliverable is two shipped apps (App Store + Google Play).

**Build stack:** Flutter (single codebase, both stores). State serializes cleanly for auto-save now and cloud sync later.

**The scope of this project is Part 1 (MVP / Phase 1) only.** Everything in Part 2 is explicitly out of scope — see the bottom of this file. Do not build Part 2 features unless told to. If a request seems to pull in Part 2 work, flag it and confirm before proceeding.

---

## The single most important correctness rule

**Every generated puzzle, in either grid size, must have exactly ONE unique solution.** Non-negotiable. The generator must verify uniqueness with a backtracking solver before serving any puzzle; reject and regenerate any puzzle that fails. This is the thing the app is judged correct or broken on — treat it as such.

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

## Auth module build status (`app/lib/auth/`) — STEP 6b LANDED (AuthGate wired live, device-verified end-to-end)

Pulled into Part 1 on 2026-07-06 (Amit-authorized — see Decisions #4 above). Scope is **auth + profile only** — email-OTP sign-in via Firebase Auth (no phone/SMS) and a profile (first name, last name, email, region) written to Firestore `users/{uid}`. Does **not** extend to cloud sync of stats/settings/saved-game state — those stay on `shared_preferences`, untouched.

- ✅ **Step 0 — emulator + CLI config (commit `905f56a`):** `app/firebase.json` (Auth emulator port 9099, Firestore emulator port 8080, emulator UI enabled) + `app/.firebaserc` (`{"projects": {"default": "demo-sudoku-app"}}`) — the `demo-`-prefixed project ID is auto-authorized by the Firebase emulators, so this needs zero real Firebase project or credentials. `firebase-tools` (v15.15.0) was already present on the dev machine — no install step needed. Boot-verified: `firebase emulators:start --only auth,firestore` from `app/` started clean and shut down clean against `demo-sudoku-app`, no rules-file errors. `app/.gitignore` gained a `Firebase emulator related` section (`firebase-debug.log`, `firestore-debug.log`, `ui-debug.log`, `firebase-export/`) — the debug-log entries are technically redundant with the pre-existing generic `*.log` rule but kept explicit for clarity; `firebase-export/` is the real addition, confirmed to actually catch the emulator's `firestore-debug.log` in a live boot test (didn't appear in `git status`). No Dart/pubspec touched this step — `flutter analyze` confirmed 0 issues both before and after, app build unaffected.
- ✅ **Step 3 — Firebase deps + dev options + init wire-in, built and verified:** `firebase_core: ^4.11.0`, `firebase_auth: ^6.5.4`, `cloud_firestore: ^6.6.0` added to `app/pubspec.yaml` (versions confirmed mutually compatible against this app's Dart `3.11.0`/Flutter `3.41.2` via pub.dev's published SDK constraints before writing, not guessed). `app/lib/auth/firebase_options_dev.dart` holds the hardcoded `FirebaseOptions` (`demo-sudoku-app` project ID, well-formed dummy `apiKey`/`appId`/`messagingSenderId`) plus an `emulatorHost` getter — `'localhost'` on the iOS Simulator (detected via the `SIMULATOR_DEVICE_NAME` env var, no plugin needed), a `TODO(dev)`-tagged hardcoded LAN IP (`ipconfig getifaddr en0`) for a physical device, since the Simulator shares the Mac's network stack but a physical device does not. `main()` wraps `Firebase.initializeApp` + both `useAuthEmulator`/`useFirestoreEmulator` calls in one `kDebugMode`-gated `try`/`catch` (catches error + stack, `debugPrint`s, never rethrows) — this does NOT fix the JIT crash below, it's separately-justified defensive handling for a genuinely catchable failure (unreachable host / stale LAN IP / no network at an actual Auth/Firestore call). Required an iOS deployment-target bump to unblock `cloud_firestore` (see below). `flutter analyze`: 0 issues throughout.
- ✅ **Step 4a — AuthService + auth-state notifier (commit `141fc0a`), inert:** `app/lib/auth/auth_service.dart` — thin `FirebaseAuth.instance` wrapper: `signUp`/`signIn` (create/signInWithEmailAndPassword), `signOut`, `sendPasswordReset`, `currentUser`, `authStateChanges()` passthrough. Throws a typed `AuthFailure(message)` (not raw `FirebaseAuthException`) so UI consumes a clean string; `_friendlyMessage` maps all listed codes and collapses `user-not-found`/`wrong-password`/`invalid-credential` into one "Incorrect email or password" string (account-enumeration hygiene — prod collapses these to `invalid-credential`, emulator emits them granularly), with a mandatory `default` catch-all so no raw code ever surfaces. No-arg class using `FirebaseAuth.instance` directly (matches the existing SettingsRepository/StatsRepository no-injection convention). `app/lib/auth/auth_state.dart` — `enum AuthStatus { unknown, signedIn, signedOut }`, top-level `authStatusNotifier` (plain `ValueNotifier`, `unknown` = pre-init so commit 6's AuthGate holds a loader instead of flashing login). **`initAuthState()` ordering contract:** the `authStateChanges()` subscription is created ONLY by an explicit, idempotent `initAuthState()` (guarded by `_initialized`), NOT lazily on first read — it MUST be called after `Firebase.initializeApp()` (and `useAuthEmulator` in dev) completes, or `authStateChanges()` throws. 4b's harness and commit 6 both depend on this ordering. `disposeAuthState()` cancels the sub and resets the flag. Inert this commit: no UI, not wired into `main.dart`. `flutter analyze`: 0.
- **Fix — `emulatorHost` resolution (commit `c778760`):** the Step 3 `emulatorHost` getter's `SIMULATOR_DEVICE_NAME` env-var check never actually worked — Dart's runtime does not see that Xcode-launch env var on iOS (confirmed empty on simulator and device alike), so `_isSimulator` always returned `false` and `emulatorHost` always fell through to the placeholder LAN IP, even on the simulator. Root cause of a "Network error" surfaced during 4b's first device-verification attempt (signup never reached the emulator). Fixed by keying on `kDebugMode` instead (`127.0.0.1` when true, LAN IP otherwise) — valid given the documented workflow below, where debug builds run ONLY on the simulator (device-debug crashes) and profile mode is the phone's sole viable path. Also switched the simulator host string from `'localhost'` to the literal `'127.0.0.1'` (the emulator's confirmed bind address), avoiding a possible IPv6-first resolution stall. `flutter analyze`: 0.
- ✅ **Step 4b — LoginScreen + dev harness (commit `7c56d51`), device-verified:** `app/lib/auth/login_screen.dart` — single screen, Sign In / Create Account toggle (text button, not tabs), same email+password fields in both modes; submit disabled while empty or in-flight, loading spinner swaps in for the button label. Errors surface via `on AuthFailure catch (e) => _error = e.message` (never a raw code), styled inline in `0xFFD32F2F` matching the app's existing destructive/error red. "Forgot password?" (Sign In mode only) calls `sendPasswordReset` and shows an enumeration-safe generic snackbar regardless of outcome — never reveals whether an account exists. Matches the real Settings/Stats visual idiom (`Scaffold` + `AppBackground` + rounded-12 bordered container + inline `TextStyle`s), NOT `FrostedPanel` (that's board/control-row/number-pad only) — no AppBar, since this is meant to be a functional first screen with no back target once wired in. `app/lib/main_auth_dev.dart` — throwaway harness, not referenced by `main.dart` or any other file; mirrors `main.dart`'s init ordering (`Firebase.initializeApp` → `useAuthEmulator` → `useFirestoreEmulator` → `initAuthState()`) but does NOT swallow init failures the way `main.dart` does, since exercising auth is this file's only purpose. Shows `LoginScreen` as `home` with a small `authStatusNotifier` badge overlay for eyeballing signedOut/signedIn transitions. Kept, not thrown away, through commit 5 — deleted cleanly at commit 6 when `AuthGate` lands. **Device-verified on the simulator against the Auth emulator** (required the `emulatorHost` fix above to reach it): create-account flips the badge signedOut→signedIn and the user appears in the Emulator UI Auth tab; sign-in with correct password succeeds; wrong-password and a nonexistent email both surface the identical "Incorrect email or password." (enumeration collapse confirmed working end-to-end, not just in source); `email-already-in-use` maps correctly; forgot-password shows the generic snackbar. Scope: auth only — no profile fields (name/region), no Firestore write, no email verification UI; those are commit 5. `flutter analyze`: 0.
- ✅ **Step 5 — profile fields on create-account + Firestore write (commits `35c8122`, `cd0fdfa`), device-verified:** `app/lib/auth/profile_service.dart` — `Region` enum (7 continents, `displayName` getter) + `ProfileService.writeProfile({uid, email, firstName, lastName, region})`, a plain no-arg class writing `{firstName, lastName, email, region: region.name}` to Firestore `users/{uid}` (no custom exception type, unlike `AuthFailure` — no enumeration-hygiene concern for a Firestore write). **No separate profile screen** — profile is collected directly on the create-account form (`app/lib/auth/login_screen.dart`), Sign In mode unchanged (still just email+password). Create-account mode adds First name / Last name (both `TextCapitalization.words`, `.trim()`'d before both the submit-gate check and the write) and a `Region` `DropdownButtonFormField` (`initialValue`, not the deprecated `value` param — this app is past Flutter 3.33's deprecation cutoff); `_canSubmit` requires all five fields non-empty + region selected in create mode. Submit sequence: `signUp` → best-effort `sendEmailVerification` (silently swallowed; untestable against the emulator, wired now so the real-project swap gets it for free) → `ProfileService().writeProfile(...)` in its own nested `try`/`catch` — a Firestore write failure is caught locally, surfaces a non-blocking snackbar ("Account created, but we couldn't save your profile..."), and never rolls back or blocks the already-successful auth; recovery is commit 6's `AuthGate` re-checking profile completeness on next launch. Keyboard/scroll hardening for the now-5-field form: `resizeToAvoidBottomInset: true`, scroll padding includes `MediaQuery.viewInsets.bottom`, and focus-chaining (`TextInputAction.next` + `FocusScope.nextFocus()`) across email→password→first→last, with last name unfocusing instead of submitting (hands off to the region dropdown + button rather than auto-submitting into a gate that's still blocked). Mode toggle now also clears the three new fields (not just password/error) on every switch. `main_auth_dev.dart` gained a harness-only `FirebaseAuth.instance.signOut()` call (before `initAuthState()`) — discovered during this commit's testing that Firebase Auth persists sessions in the iOS Keychain, which survives app uninstall/reinstall and even `simctl uninstall`, so the harness was launching stale-`signedIn` across resets; the signOut call forces a clean `signedOut` launch every time. **Device-verified:** happy path confirmed — created an account with all five fields, checked the Emulator UI's Firestore tab directly (not just "submit didn't throw") and confirmed the `users/{uid}` doc exists with all four fields correct, UID matching the Auth user, capitalization and region enum value both correct. **Forced-failure path (Firestore-down partial write) is logic-reviewed via the nested try/catch but NOT device-triggered this commit** — flagged honestly, not claimed as verified. `flutter analyze`: 0.
- ✅ **Step 6a — AuthGate + holding screens + isProfileComplete (commit `e135cb9`), inert:** `app/lib/auth/auth_gate.dart` — `requireAuth` const (default `true`, single-const escape hatch → `false` routes straight to `SelectionScreen`). `AuthGate` (StatelessWidget) listens to `authStatusNotifier` via `ValueListenableBuilder`: `unknown` → `_AuthLoader` (spinner, no login flash), `signedOut` → `LoginScreen`, `signedIn` → `_SignedInGate`. `_SignedInGate` checks `emailVerified` BEFORE profile completeness (verify step is never skippable via an already-complete profile), then a `FutureBuilder` on `isProfileComplete` routes to `SelectionScreen` (complete) or `_ProfileCompletionScreen` (incomplete — this is commit 5's partial-failure recovery path: any signed-in user with no/incomplete `users/{uid}` doc lands here). Holding screens `_EmailVerificationScreen` (resend + `reload()`-based "I've confirmed" re-check + Sign out) and `_ProfileCompletionScreen` (first/last/region, reuses LoginScreen's keyboard/scroll hardening + Sign out) both have a **Sign out escape hatch** — required so a user who signed up with a typo'd email isn't permanently trapped behind the mandatory wall. All screens clustered in one file (matches the Settings/Stats multi-private-widget precedent). `ProfileService.isProfileComplete(uid)` — reads `users/{uid}` once; missing doc → `data == null` → `false` cleanly (Firestore doesn't throw on a nonexistent-doc read, no try/catch needed); "complete" = firstName/lastName/region all present and non-empty. **Inert this commit** — nothing routes to `AuthGate` until 6b wires it into `main.dart`. Note: `auth_gate.dart` imports `SelectionScreen` from `main.dart`; this becomes a mutual (circular) import once 6b has `main.dart` import `AuthGate` — Dart handles library-level cycles fine (not a `part`/`part of` cycle), analyze-clean. `TODO(cleanup)`: `SelectionScreen` could eventually move to its own file to remove the cycle — deferred, not worth refactoring the 2000-line `main.dart` mid-auth-work. `flutter analyze`: 0.
- ✅ **Step 6b — AuthGate wired live into `main.dart` (commit `b2698d5`), device-verified end-to-end:** `main.dart`'s entry point (`SudokuApp.build`'s `MaterialApp.home`) changed from `SelectionScreen` to `AuthGate` — auth is now the real front door, not inert. `main()`'s Firebase-init block restructured: `Firebase.initializeApp` moved OUT of the `if (kDebugMode)` gate, runs unconditionally in all modes behind a `firebaseReady` bool (try/catch, non-fatal — worst case Firebase silently fails to init and `authStatusNotifier` stays at `unknown` forever, since `initAuthState()` is itself gated on `firebaseReady`). Emulator ATTACHMENT (`useAuthEmulator`/`useFirestoreEmulator`) stays behind `firebaseReady && kDebugMode`, unchanged from before — profile/release builds get a real (if project-less) Firebase init but no emulator connection, matching the still-open LAN-IP `TODO(verify)` below. `initAuthState()` called last, honoring the ordering contract (after init + emulator-attach). `app/lib/main_auth_dev.dart` deleted — its job (testing `LoginScreen` in isolation before a real entry point existed) is done; all testing from here on goes through the real app. **Device-verified end-to-end on the simulator against the Auth+Firestore emulator:** fresh launch → loader → `LoginScreen`; new-user journey (create account with all 5 fields → `_EmailVerificationScreen`, not profile-completion, since profile was already written at signup → manually toggled `emailVerified` in the Emulator UI Auth tab, since no real email is sent → "I've confirmed" `reload()`-based re-check → straight to `SelectionScreen`); relaunch as the now-verified user → loader → straight to `SelectionScreen`, no verify/profile screens shown; the commit-5 partial-failure recovery path exercised live (deleted a verified user's `users/{uid}` doc → relaunch → routed to `_ProfileCompletionScreen` → filled in → `SelectionScreen`); both holding screens' Sign-out escape hatches confirmed clean (no stale nav/route state, lands back on `LoginScreen`); `requireAuth = false` temporarily flipped locally → straight to `SelectionScreen` regardless of auth state → reverted before commit. Emulator-limited steps (manual `emailVerified` toggling standing in for real email delivery) are exactly the two flagged in the 6a doc entry — not a gap introduced here. `flutter analyze`: 0, including across the now-genuinely-mutual `main.dart` ↔ `auth_gate.dart` import (flagged as a risk to watch — came back clean, no cycle-related analyzer complaint).
- **Auth flow = email/password (working decision, Amit sign-off pending):** `create`/`signInWithEmailAndPassword` — the only flow that works fully against the Auth emulator today with zero deep-link infra. True 6-digit email OTP isn't native to firebase_auth (phone/SMS only); email-link's production path needs Hosting + `linkDomain` + Universal/App Links (Dynamic Links dead Aug 2025). This is a deviation from CLAUDE.md's earlier "email-OTP" wording — flagged for Amit to confirm; treat as working decision unless he objects. Email VERIFICATION (`sendEmailVerification`) layers on top at real-project swap (needs only project access, not deep-linking).
- ⚠️ **Known limitation — debug mode crashes on physical iOS device (not our code):** on iOS 26, physical-device **debug** builds (JIT) crash with `EXC_BAD_ACCESS` on Firebase's native init — a Flutter/Dart-VM tooling bug ([flutter#184254](https://github.com/flutter/flutter/issues/184254) / [flutter#184533](https://github.com/flutter/flutter/issues/184533)), triggered by Firebase's native startup work, not caused by anything in this module. Device-verified: simulator debug works, phone **profile** mode works (both launch and run correctly against the real LAN IP + emulator); only phone **debug** crashes. Release builds are AOT, same code path as profile — **unaffected**, confirmed via the phone-profile test standing in for it. Dev workflow until Flutter fixes this upstream: **debug on the simulator** (full hot reload), **profile mode on the physical phone** for on-device-specific testing.
- **iOS deployment target bumped 13.0 → 16.0** (`ios/Podfile` platform line + all three project-level `IPHONEOS_DEPLOYMENT_TARGET` entries in `project.pbxproj`) — required to satisfy `cloud_firestore`'s 15.0 floor; 16.0 chosen over 15.0 to match this file's own already-documented `iOS target: iOS 16+` baseline rather than introduce a second number. The `project.pbxproj` edit rides along in that file's standing never-staged/never-committed status (alongside the local signing-team change) — real, necessary, but permanently local-only.
- **`TODO(verify)` — partially resolved by commit 6b:** `main.dart`'s Firebase init used to be wrapped in `if (kDebugMode) { ... }` (see Step 3 above), which meant **profile-mode builds skipped Firebase init entirely**. As of 6b, `Firebase.initializeApp` runs unconditionally (all modes, `firebaseReady`-guarded) — so `AuthGate` no longer breaks in profile/release builds. Emulator ATTACHMENT (`useAuthEmulator`/`useFirestoreEmulator`) stays debug-only, unchanged — there's still no real backend for profile/release to reach, so the original "phone profile mode works... against the real LAN IP + emulator" claim from the Known-limitation bullet above remains UNVERIFIED and was out of scope for 6b (which only device-tested the simulator). Narrower TODO than before, but not fully closed — still needs its own re-verification pass before any physical-device profile testing or the real-project swap.
- **`TODO(verify)` — now live, not dormant, as of 6b:** `AuthGate` is wired into `main.dart` and actively trusts `authStatusNotifier`'s cached-local-trust initial emission for real routing on every launch (previously this risk had no actual consumer). Confirmed acceptable: `AuthGate` is a UX router, not a hard security boundary — no operation in this app treats client auth state as authoritative for a security decision; Firestore/Storage rules remain the real enforcement point (still deferred to real-project setup per the "Firestore security rules" bullet above). Flagged, not resolved — revisit only if/when server-side revocation ever becomes a real product requirement.
- ✅ **Log out in Settings (commit `841bb12`), device-verified — closes `TODO(logout)`:** `app/lib/settings_screen.dart` only. A **Log out** `_ActionTile` at the bottom of the ACCOUNT section (after Remove Ads / Restore Purchases), gated `if (FirebaseAuth.instance.currentUser != null)` so it only appears when signed in — if `requireAuth` ever flips to `false`, a not-signed-in user never sees it. Destructive-red label (`0xFFD32F2F`), so it renders chevron-less, matching the "Reset current game" row. Confirmation dialog (`_confirmLogout`) mirrors `_confirmReset` exactly (rounded-16 `AlertDialog`, Cancel + red "Log out"). On confirm, `_logout()` calls **only** `AuthService().signOut()` — **no `shared_preferences`, no local game data touched** (Decision #4's sharp boundary held: stats/settings/saved-game stay on-device). **Nav framing:** `signOut()` flips `authStatusNotifier` → `AuthGate` (`main.dart`'s `home`) rebuilds and swaps its child to `LoginScreen` *underneath* the pushed routes; `popUntil((r) => r.isFirst)` then clears the pushed `Settings`/`GameScreen` routes so that swap becomes visible — this is **NOT** manual routing to `LoginScreen` (AuthGate does the swap; `popUntil` only tears down what was pushed above it). `signOut` runs BEFORE `popUntil`, so the swap has already happened underneath by the time the pushed routes clear — avoids a transient wrong-screen frame. **`use_build_context_synchronously` resolved, not suppressed:** two `if (!mounted) return;` guards (one after the dialog `await`, one after the `signOut` `await`) plus capturing `Navigator.of(context)` into a local BEFORE the `signOut` gap — so every `context` access is immediately preceded by a `mounted` check with no `await` between. **Device-verified from both entry points** (Selection→Settings and in-game GameScreen→Settings, two levels deep — `popUntil(isFirst)` covers both) and across the **logout→re-login local-data round-trip** (saved game still offers Resume, recorded stats intact). `flutter analyze`: 0.
- **`requireAuth` const:** single named const (lives in `auth/auth_gate.dart`), default `true` (mandatory sign-in before `SelectionScreen`). `TODO(decision)`: Amit may flip to `false` (optional) pre-launch. The `false` branch is an **acknowledged stub for now** — it may route straight to a bare `SelectionScreen()` with no sign-in affordance designed yet; that affordance only gets designed if/when the flag actually flips. Not building it speculatively.
- **`TODO(privacy-labels)`:** adding Firebase Auth + Firestore SDKs, and collecting name/email/region, changes what Phase H's Apple App Privacy label and Google Play Data Safety form must declare (new SDKs, new data types collected). Flagging now so the two workstreams stay in sync at Phase H time — nothing to build for this yet, just don't let Phase H's privacy-label pass forget this module exists.
- **Firestore security rules:** deferred to real-project setup (emulator runs permissive/default rules for now) — noted so it isn't silently forgotten before any real submission.
- Not yet implemented: no `AuthGate`, not wired into `main.dart`. This section will be updated as each further commit lands (mirrors the Engine/Phase A–H build-status pattern above).

---

## Flutter app build status (`app/`)

The Flutter app is scaffolded in `app/` with the engine wired as a path dependency
(`engine: path: ../engine` in `app/pubspec.yaml`). Confirmed running on iOS 26.2
simulator (iPhone 17 Pro Max, iOS 26.2).

**Repo:** single mono-repo at `sudoku-app/` (engine's separate `.git` was removed;
history folded in). Latest: `2370fdb` (background-isolate generation + loading screen).

### Phase B progress (interactive gameplay) — COMPLETE
- ✅ **Step 1** — Cell selection + row/column/box zone highlighting
- ✅ **Step 2** — Number input (on-screen pad, digit entry, erase)
- ✅ **Step 3** — Conflict detection: red digits + shake animation on bad entry
- ✅ **Step 4** — Notes / pencil-marks mode with toggle
- ✅ **Step 5** — Unlimited undo / redo

### Phase C progress (gameplay aids) — COMPLETE
- ✅ **Step 1** — Same-number highlighting: selecting a filled cell tints all other cells with that digit in amber (`0xFFFFF3E0`), layered above zone highlight. Gated behind `_sameNumberHighlight` bool (always-on; settings toggle deferred to Phase F).
- ✅ **Step 2** — Hints: Hint button in control row reveals the correct value for the selected empty non-given cell, or auto-picks the first empty non-given cell in row-major order. Reads from `_solution` — no re-solve. Pushes undo before mutating so hints are fully reversible. Button disabled when no empty cells remain.
- ✅ **Step 3** — Hint tracking: `_hintUsed` bool set on any hint use; gates best-time exclusion in Phase E stats.

### Phase D progress (game flow & state) — COMPLETE
- ✅ **Step 1** — Timer: `Stopwatch` started at puzzle load, displayed as `MM:SS` above the board via a 1-second periodic `Timer`. Gated behind `_timerVisible` bool (always-on; settings toggle deferred to Phase F). Ticker cancelled in `dispose`.
- ✅ **Step 2** — Win detection: after each digit entry and hint, checks `_puzzle.isSolved` (validating, not just complete). On solve: stops timer, sets `_completed` guard (fires once), shows non-dismissible completion dialog with actual graded difficulty, frozen elapsed time, and grid size. `barrierDismissible: false`.
- ✅ **Step 3** — Pause/resume: pause stops the stopwatch and cancels the ticker, covers the board with an opaque overlay (anti-cheat), blocks digit input. Resume calls `_stopwatch.start()` (accumulates — pause gap not counted) and recreates the ticker. Pause/play toggle in the timer header row; hidden when `_completed`.
- ✅ **Step 4** — New-game flow: `SelectionScreen` (grid-size + difficulty pickers) is now the app entry point. `PuzzleScreen` renamed to `GameScreen`, pushed with `config` + `targetDifficulty` constructor params. Difficulty targeting via generate-and-grade retry loop (50-attempt cap, per-tier `targetClues` hints). Completion dialog shows actual graded difficulty (fallback-safe). Expert hidden for 6×6 with Expert→Hard snap. "New Game" returns to selection via `popUntil(root)`; fresh `GameScreen` instance resets all per-game state via `initState`.

### Phase E progress (player statistics) — COMPLETE
- ✅ `StatsRecord` + `StatsRepository` (`app/lib/stats_repository.dart`): `recordGameStarted` fires on first digit entry (value-entry path only); `recordGameCompleted` increments completions and updates best time only on hint-free wins. Keyed on actual graded difficulty, not requested tier. Persisted via `shared_preferences`.
- ✅ `StatisticsScreen` (`app/lib/stats_screen.dart`): two sections (9×9 Beginner–Expert, 6×6 Beginner–Hard), columns Played / Success % / Best Time; rows dim when no activity; best time shown in blue.
- ✅ Stats icon button (`Icons.bar_chart_rounded`) added to `SelectionScreen` header, navigates to `StatisticsScreen`.
- ✅ `_gameStarted` bool added to `_GameScreenState`; `_checkWin` stubs wired to live stats calls.

### Phase F progress (settings & in-game exit) — COMPLETE
- ✅ `SettingsData` + `SettingsRepository` (`app/lib/settings_repository.dart`): five toggles persisted via `shared_preferences` — error highlighting, timer visibility, same-number highlighting, sound & vibration (haptic), dark mode. Stable keys `sudoku_setting_*`; error/timer/same-number/sound default `true`, `darkMode` defaults `false`.
- ✅ `SettingsScreen` (`app/lib/settings_screen.dart`): APPEARANCE section (Dark Mode toggle, at top), GAMEPLAY section (four Switch tiles, writes on every toggle), CURRENT GAME section (reset current game, shown only from `GameScreen` via `onResetGame` callback), ACCOUNT section (Remove Ads + Restore Purchases stub access points).
- ✅ In-game exit button (`Icons.close_rounded`) in `GameScreen` header: no dialog if `!_gameStarted`; "Abandon this game?" confirm dialog if game started. No stats side-effects — started-but-not-completed asymmetry handles success % correctly.
- ✅ Reset current game: cancels ticker → null-guards → resets stopwatch → starts fresh ticker → clears board/notes/stacks/flags including `_gameStarted`. Safe through both running and paused states.
- ✅ `_showErrors` wired rendering-only: `SudokuGrid` → `_GridPainter._drawValue` (`conflict = showErrors && !given && !puzzle.isValidPlacement(...)`); `isSolved`, `isValidPlacement` for logic, and win detection untouched.
- ✅ `_soundEnabled` wires `HapticFeedback.lightImpact()` on digit entry and `mediumImpact()` on win.
- ✅ Header refactor: always-visible row; timer text conditional on `_timerVisible` (fixes latent bug where pause was also hidden); dropped fixed-width `SizedBox` wrappers in favour of natural `IconButton` sizing with `BoxConstraints(minWidth: 40, minHeight: 40)` — resolves 16px right overflow.
- ✅ Settings gear (`Icons.settings_outlined`) added to both `SelectionScreen` and `GameScreen` headers.

### Status row — COMPLETE (commit 474b139)
- ✅ Status strip above the board shows three items in a single inline row: Difficulty label (left, no prefix), `Mistakes: N` (center, cumulative), `Hints: N` (right). `_mistakeCount` increments on any digit entry where `_solution.valueAt(r,c) != digit`; `_hintCount` increments on every `_onHint` call. Both reset in `_onResetGame`.
- ✅ **Phase G serialization note resolved:** `_mistakeCount` and `_hintCount` are included in `PersistedGameState` and correctly restored.

### Difficulty targeting fix — COMPLETE (commit d359bc8)
- ✅ **9×9:** per-attempt clue sweep replaces old fixed hints. Easy sweeps 40→32, Medium 34→26 (–2 per 10 attempts). `bestSoFar` fallback on cap exhaustion: closest tier by index distance, tie-broken toward easier side. Verified: Easy 11/11, Medium 7/8. **Superseded:** the Medium sweep and these hit-rate numbers were replaced by A1/A2 — see the Generation performance section below for current behavior and probe-verified numbers.
- ✅ **6×6:** clue-density proxy — single-pass generation to fixed band tops (Beginner=20, Easy=17, Medium=14, Hard=12); `_difficulty` assigned from `widget.targetDifficulty` directly. Verified all four tiers on device. See Known deviations for rationale.

### Phase G progress (auto-save & resume) — COMPLETE
- ✅ `PersistedGameState` + `PersistedSnapshot` (`app/lib/persisted_game_state.dart`): pure-Dart schema v2. Flat board/solution/given arrays, nested notes, undo/redo snapshot lists, `elapsedMs`, `mistakeCount`, `hintCount`, `hintUsed`, `gameStarted`, `targetDifficulty`, `gradedDifficulty`, `paused`. Schema version guard: v:1 saves discarded as stale.
- ✅ `GameStateRepository` (`app/lib/game_state_repository.dart`): `load` / `save` / `clear` via `shared_preferences` key `sudoku_active_game`. Corrupt or version-mismatched saves cleared on load.
- ✅ Round-trip tests (`app/test/persisted_game_state_test.dart`): 9×9 full round-trip, 6×6 `toBoard` round-trip, 8-case corrupt-input battery.
- ✅ Save triggers (`62a0123`): `_saveGame()` after every mutation (`_onDigit`, `_onErase`, `_undo`, `_redo`, `_onHint`) and on pause/resume. Clear fires on win, abandon-confirm, reset, and `_onPlay`.
- ✅ Backgrounding save (`b204aba`): `WidgetsBindingObserver.didChangeAppLifecycleState` fires `_saveGame()` on `paused`/`inactive` when `_gameStarted` — untouched games are never persisted.
- ✅ Restore path (`82630c9`): `GameScreen.resumeFrom` optional param; `initState` branches to `_restoreFromSnapshot` or `_initFresh`; parse-gate-first; `_difficulty` restored from `gradedDifficulty` for both grid sizes; `_elapsedAtRestore` offset accumulates timer correctly across multiple background/restore cycles.
- ✅ Resume affordance (`189784a`): `SelectionScreen` loads saved game on `initState` and after every pop; "Resume · N×N Difficulty" `OutlinedButton` above Play when save exists; null-guard discards corrupt saves gracefully.

**Commits:** `8bf9dc4` (foundation) → `c3069b0` (schema v2) → `62a0123` (diff 1 save+clear) → `b204aba` (diff 2 observer) → `82630c9` (diff 3a restore) → `189784a` (diff 3b affordance) → `bacac7c` (cleanup)

**Next task: Phase H — AdMob banner/interstitial/rewarded, Remove-Ads IAP (StoreKit + Play Billing + Restore Purchases), UMP + ATT consent, Firebase Analytics + Crashlytics.**

**Open threads:**
- ~~**In-game exit / new-game affordance:**~~ ✅ RESOLVED in Phase F — explicit `×` exit button with abandon confirm.
- ~~**Auto-save & resume (Phase G):**~~ ✅ RESOLVED — see Phase G COMPLETE above.

### Post-Phase-G polish — mistake limit (lives) + hint budget — COMPLETE (commits `67e1fc6`, `96a0c1d`)
- ✅ **3-mistake game-over** (`67e1fc6`): reaching 3 mistakes ends the game. `_failed` one-shot guard mirrors `_completed`; `_checkLoss()` parallels `_checkWin()`, called **first** in `_onDigit` (before `_checkWin()`) as defense-in-depth so a loss can never be overridden by a win on the same keystroke — both methods guard symmetrically against each other (`_checkLoss` bails if `_completed`; `_checkWin` bails if `_failed`). Non-dismissible "Game Over" dialog ("You have made 3 mistakes.") with a single "New Game" action (`Navigator.popUntil` root — same path as the completion dialog). `_failed` added alongside the existing `_completed` guards on `_onDigit`, `_onPause`, `_onResume`, `_saveGame`; save is cleared on loss (`GameStateRepository().clear()`); `_failed` resets alongside `_completed` in `_onResetGame`; Hint button disabled on loss.
- ✅ **Mistake counter intentionally uses a different definition than red conflict highlighting.** Red highlighting = rule violation (`isValidPlacement`, conflicts with a peer in row/col/box) — unchanged, still gated by the `_showErrors` setting. The strike counter = solution-mismatch (`_solution.valueAt(r,c) != digit`). The two are not always in sync: a wrong-but-non-conflicting digit costs a strike without turning red; a digit that matches the solution never costs a strike even if it conflicts with an already-wrong entry elsewhere on the board. This is deliberate — a lives system must charge a strike for every answer that's wrong relative to the *actual solution*, not merely every rule violation, so the counter keys off solution-mismatch rather than `isValidPlacement`.
- ✅ **No stats change needed for losses.** `gamesStarted` is already banked at first-digit-entry; a loss simply never calls `recordGameCompleted`, so `successPercent` (`gamesCompleted / gamesStarted`, computed at read time via `StatsRecord.successPercent` — not a stored field) drops correctly with zero extra wiring. Mirrors how abandon already worked.
- ✅ **Hint budget** (`96a0c1d`): hint counter converted from a used-count model (`_hintCount`, up from 0) to a remaining-budget model (`_hintsRemaining`, down from 3), so a future rewarded-ad feature can grant a hint via a single `_hintsRemaining++`. Cap guard at the top of `_onHint` (`if (_hintsRemaining <= 0) return;`); Hint button's `onTap` ternary gains `_hintsRemaining <= 0` alongside `_paused`/`_failed`/`!_hasEmptyCell`; `_onResetGame` resets to 3. `_hintUsed` (the best-time-gating bool marking whether *any* hint was used this game) is untouched and remains a distinct concept from the count.
- ✅ **Persistence bridge (temporary, until Phase H):** the Dart field renamed to `_hintsRemaining`, but it still serializes through the *existing* JSON key `'hintCount'` in `PersistedGameState` — only the value expression flipped (`hintCount: _hintsRemaining` on save; `_hintsRemaining = snap.hintCount` on restore). Schema version was NOT bumped. A `TODO(Phase H)` comment at the restore site marks the deferred key rename to `hintsRemaining` under schema v3.
- ✅ Status strip: both counters now read `N/3` — `Mistakes: N/3` counts up toward the 3-strike loss threshold; `Hints: N/3` counts down from the 3-hint budget.

**Deferred to Phase H:**
- **Hint button badge** (remaining-count shown on the button itself): intentionally NOT built this session. The `N/3` strip counter plus the button disabling at 0 already cover it; a badge would be redundant right now. Revisit alongside rewarded-ad hints, when the button's role expands (watch-ad-for-hint) and a badge earns its place.
- **Rewarded-ad hints** (watch ad → +1 hint): confirmed Phase H feature. The budget model (`_hintsRemaining`) was chosen specifically to make this a ~one-line add (`_hintsRemaining++`).
- An ad-granted hint will also set `_hintUsed = true`, disqualifying that game from best-time records — intentional (any help disqualifies), flagged here so it's a decision, not a surprise, when Phase H lands.
- **Loading-screen ↔ interstitial-ad coordination point:** the post-race navigation branch in `SelectionScreen._onPlay` (`app/lib/main.dart`) — where fast-path-vs-`GameLoadingScreen` is decided — is the natural hook for the new-game interstitial (CLAUDE.md's ad rules already call out "when starting a new game" as a valid breakpoint). Nothing ad-related built yet; just flagging the exact hook point so Phase H coordinates the ad and the generation spinner rather than colliding them.

### Wallpaper backgrounds & game-screen layout polish — COMPLETE (commits `4ef93be`, `30b78b3`, `394191c`)

A multi-round polish pass, pulled into Part 1 alongside dark mode. Implemented and `flutter analyze`-clean; on-device verification of the layout/overflow fixes is with Rohan, not yet confirmed back in a session.

- ✅ **Wallpaper system** (`4ef93be`): `AppWallpaper` enum in `app/lib/app_background.dart` — 6 values (`none`, `beachSunset`, `mountainLake`, `twilightHills`, `starryLake`, `auroraGradient`), each with `storageKey`/`fromStorageKey` (round-trips through `SettingsData.wallpaper: String`, default `'none'`, key `sudoku_setting_wallpaper`), `assetPath` (`assets/wallpapers/*.jpg`, declared as a whole-directory entry in `pubspec.yaml` — no per-file listing needed), and `displayName`. `AppBackground` widget paints the active wallpaper edge-to-edge behind its child (`Stack` of `Image.asset` + a fixed 40%-black scrim + child) and is a zero-cost passthrough when `wallpaper == none`. `AppTheme.wallpaper` (`app_theme.dart`) is a **third, fixed** `ThemeData` — dark-brightness, translucent `surface`/`surfaceContainerHigh` (~15% opaque, "transparent glass" look) but a **deliberately opaque, decoupled** `scaffoldBackgroundColor` (`0xFF1A1A2E`) — that decoupling is what keeps the pause overlay and both settings/stats `AppBar`s opaque even though most other chrome is translucent. `SudokuApp` swaps `theme`/`darkTheme` to `AppTheme.wallpaper` and forces `themeMode: ThemeMode.dark` whenever a wallpaper is active, via a root `appWallpaperNotifier` (`ValueNotifier<AppWallpaper>`) — light/dark toggling is disabled (moot) while a wallpaper is selected. `FrostedPanel` (same file) is `ClipRRect` + a translucent tint `Container` — **no blur**, by deliberate choice (an earlier blurred version was reverted in favor of a sharp-wallpaper-behind-tinted-glass look); it's reused for the board panel, control row, number pad, and the Settings/Stats full-bleed body wrap.
- ✅ **Settings picker + full-bleed screens** (`30b78b3`): Settings gets a WALLPAPER section, two rows of 3 tiles (`_WallpaperRow`/`_WallpaperThumbnail`), tap applies live via the root notifier and persists. Both `SettingsScreen` and `StatisticsScreen` use `extendBodyBehindAppBar: true` + transparent `AppBar` (`elevation: 0`, `scrolledUnderElevation: 0`) so `AppBackground` paints behind the status bar/app bar too; body content is padded by `kToolbarHeight` inside `SafeArea` to land in the same visual position as before, in every mode (a no-op in light/dark/none, since `AppBackground` passes `child` straight through there).
- ✅ **Cross-screen font-size pass** (`30b78b3`, `394191c`): Selection, Statistics, and Settings screens all use **inline `TextStyle`s per widget** — no shared text theme or style constants exist anywhere in the app — so this was a manual per-widget catalogue-and-bump, not a central change. Sizes were bumped generously on Selection/Settings (more screen room) and gently on the Statistics table and the Settings wallpaper-tile labels (tight fixed-width columns) to avoid wrapping/clipping.
- ✅ **Game-screen layout restructure** (`394191c`): the status band (Difficulty/Mistakes/Hints, now a 2-row×3-col `_StatusTable`/`_StatusColumn`, replacing the old single-line `_StatItem`) was detached from the board into its own band directly under the header, with independently-tunable gaps on each side. The whole board section lives in one shared `Expanded(child: Column(mainAxisAlignment: start))` — deliberately **one** flex region, not several — so that all leftover vertical space pools in a single, predictable place rather than being split or stranded.
- ✅ **Board overflow fix — the durable one** (`394191c`): `AspectRatio(aspectRatio: 1)` around the board is now wrapped in `Flexible(fit: FlexFit.loose)` (not `Expanded`/tight — tight fit forces `minHeight == maxHeight` on the child, which was traced through `RenderAspectRatio`'s actual algorithm and shown to **stretch the board into a non-square rectangle** on any device with vertical headroom, which is the opposite of what's wanted). The underlying bug: non-flex children of a `Column` get an **unbounded max-height** in Flutter, so `AspectRatio` was always purely width-driven and never actually protected from overflow by the surrounding `Expanded`, despite earlier sessions assuming it was. `Flexible(loose)` gives it a real, finite height ceiling equal to whatever's left after every other fixed sibling (status table, gaps, action row, number pad) — the board renders at `min(width, ceiling)` and stays square by construction in both branches of the aspect-ratio algorithm. Confirmed a no-op on roomy devices (ceiling exceeds the width-driven size, so nothing changes); on short devices (iPhone 16e was the device that surfaced the original "BOTTOM OVERFLOWED BY 41 PIXELS" bug) the board shrinks instead of overflowing. **No minimum-size floor exists** — digit size (`cellSize * 0.62`) shrinks proportionally with the board with no coded lower bound; flagged as a known gap, not fixed, since adding a hard floor would reintroduce the overflow it removed.
- ✅ **Pause overlay — frosted glass, anti-cheat preserved** (`394191c`): in wallpaper mode the "Tap to resume" overlay now reads as frosted glass instead of a solid block. Layer order matters and was worked through over several iterations after two real bugs: (1) painting a blurred `Image.asset` directly over the board leaked digits through the blur's edge transparency, and (2) the fix required a **fully opaque backdrop painted first**, underneath the blur, so transparency in the blur layer can only ever reveal that opaque color, never the board. Final structure: opaque `Container(color: scaffoldBackgroundColor)` → `ImageFiltered(imageFilter: ImageFilter.blur(sigmaX/Y: 24), child: Image.asset(activeWallpaper))` → a dedicated overlay-only tint (`_pauseOverlayTint`, ~30% black, intentionally darker than the shared `wallpaperBoardTint` used by the live board panel, for contrast against the icon/text) → the "Tap to resume" content. `ImageFiltered` (filters only its own child) was used instead of `BackdropFilter` (which samples whatever's actually behind it in the tree) specifically because the overlay is a `Stack` sibling of the live `SudokuGrid`, not separated from it by anything opaque otherwise. None-mode branch is untouched (`Container(color: scaffoldBackgroundColor)`, same as it always was).
- ✅ **Number pad / action row overflow fixes** (`394191c`): the 9×9 number pad splits into two rows of 5 (1-5, then 6-9+backspace); the action row (Undo/Redo/Hint/Notes) splits into a 3-button row plus a second row with just Notes centered in the middle column (`Expanded`+`Center` per slot, mirrored across both rows so columns align without hardcoding any width) — both splits were fixes for real `RenderFlex` overflow once icon/label fonts were enlarged. Number-pad digit/backspace buttons (`_PadButton`) lost their background pill entirely (transparent in every mode) per explicit request; the action-row buttons (`_ControlButton`/`_NotesToggle`) kept theirs.
- ✅ **Grid painter tuning** (`394191c`): thick lines (box separators + outer border, which already shared one `Paint`) are thinner (`3.0`→`2.0`) and ~70% opacity (alpha-only, hue unchanged in every mode) instead of full-strength; digit size raised from `cellSize * 0.55` to `cellSize * 0.62` (still purely proportional, can't overflow by construction). A new `_GridColors.wallpaper()` factory (copy of `.dark()` except white-ish grid lines) is used **only** when a wallpaper is active, via an explicit `wallpaperActive` bool threaded into `SudokuGrid` — `_GridColors.light()`/`.dark()` are untouched, so real dark mode (which shares `Brightness.dark` with wallpaper mode) isn't affected.
- ✅ **Beach Sunset is now the default wallpaper (commit `c9db8f6`), device-verified:** `SettingsData.wallpaper`'s default flipped `'none'` → `'beach_sunset'` in `settings_repository.dart`, in **both** places that must agree — the `SettingsData` constructor default (`:10`) AND the `load()` fallback (`:53`, the boot path). Supersedes the `default 'none'` noted in the Wallpaper-system bullet above. **Effect:** fresh installs boot straight into wallpaper mode (`AppTheme.wallpaper`, Beach Sunset) instead of the light/white background. **Mechanism unchanged — only the default value moved:** `active == (wallpaper != AppWallpaper.none)` already drives the render path (`SudokuApp.build`), so a non-`none` default lands in the wallpaper branch on the first frame with zero new wiring. **Existing users preserved:** anyone who has ever saved a setting has `sudoku_setting_wallpaper` persisted (including `'none'`), so the `?? 'beach_sunset'` fallback never fires for them — their choice stands; still fully changeable in Settings → WALLPAPER, and picking **None** returns to light/dark governed by `darkMode`. **Accepted edge (flagged, not fixed):** an old-build user who never opened Settings has no persisted wallpaper key and would flip to Beach Sunset on update — accepted because the app hasn't shipped (auth still on the emulator, no real user population yet), so no one can be surprised. If a "has booted before" flag is ever wanted to distinguish genuine fresh installs from key-less upgraders post-launch, this is the spot to revisit — noted so it isn't silently forgotten.

### Generation performance & background isolate — COMPLETE (commits `dfeaee5`, `13c3c5e`, `6fd2441`, `2370fdb`)

Prompted by real-device reports: 9×9 Medium/Hard/Expert generation sometimes took 4–5s, and Medium sometimes served a puzzle that graded Easy. Root-caused with a throwaway diagnostic probe (`engine/tool/probe_9x9.dart`, see below) before touching any tuning, across several measured rounds rather than guesses.

- ✅ **Extraction** (`dfeaee5`): `_generateForDifficulty`/`_targetCluesFor` moved out of `_GameScreenState` into the engine as `PuzzleService` (`engine/lib/src/puzzle_service.dart`) — pure, testable, exported via `package:engine/engine.dart`. Behavior-identical relocate (verified via `flutter analyze` + on-device smoke test before commit); `main.dart`'s call site shrinks to a thin wrapper. `DifficultyResult` now also carries `attempts` (loop iterations, 1-indexed) and `fellBack` (bool, true iff the bestSoFar fallback path was taken) — the numbers the probe reads.
- ✅ **A1 — Hard tier fix** (`13c3c5e`): Hard passed `targetClues: null`, so the generator dug to near-minimal clues on **every** attempt (expensive `countSolutions` on sparse boards), despite Hard actually grading out at ~24–30 clues anyway. Changed to a swept target: `30 - step * 2` (30→28→26→24). Probe (N=12): Hard wall-time median **9022ms → 1154ms** (~8×), p90 20492ms → 2452ms, still serves hard=12/12 (no Medium leakage), 0% fallback. Easy/Medium/Expert untouched.
- ✅ **A2 — Medium sweep + cap** (`6fd2441`): a clue-count → grade yield probe (`probeMediumYield` mode) showed Medium is **structurally rare** on 9×9 at every clue count tested (24–34) — peak ~30% yield at 24 clues, ~0% above 28. The old sweep (34→26) spent its first ~20 attempts fishing in a near-dead zone. Retuned to `(24 + step).clamp(24, 26)` — front-loads the best-yield clue count first (the loop returns on first exact match, so trying the highest-yield value earliest minimizes expected attempts) — and added a per-tier attempt cap: `mediumMaxAttempts = 25` (was 50 for all tiers via the class-level `maxAttempts` const; `generateForDifficulty`'s `maxAttempts` param is now nullable, resolving to `_defaultMaxAttemptsFor(target)` when omitted, so Easy/Hard/Expert/6×6 are unaffected by default). Both sweep directions were probed empirically (24-front-load vs 26-front-load, hoping the denser/cheaper-per-attempt 26 would also cut the wall-time tail) — 26-front-load lost on fallback (12% vs 6%) with no tail improvement, so 24-front-load was kept. Probe (N=50): attempts-to-hit median **31 → 3**, fallback rate **8–10% → 6%**, wall-time median roughly flat.
- ✅ **Background isolate + loading screen** (`2370fdb`): two probe rounds proved the residual wall-time tail (Medium p90 ~10s/max ~14s, Expert similar) is **structural** (sparse-board `countSolutions` cost), not sweep-fixable. Rather than keep chasing it, generation was moved off the UI thread entirely. New `app/lib/puzzle_loading.dart`: `generatePuzzleInBackground` runs `PuzzleService.generateForDifficulty` via Flutter's `compute()` (a fresh `PuzzleService`/`Random` constructed inside the spawned isolate — confirmed sendable: `GridConfig`/`Board`/`DifficultyResult` are all plain `int`/`List<int>`/enum data, no closures or native handles anywhere in the graph); `GameLoadingScreen` shows a spinner (retry-on-error) themed via the existing `AppBackground`/wallpaper system, no new theming built. `SelectionScreen._onPlay` races the generation `Future` against `_kLoadingThreshold` (350ms, named const, tunable — see Known deviations): under the threshold, navigates straight into `GameScreen` with the already-computed result (**no spinner ever shown** — avoids flicker on the common fast case); over it, pushes `GameLoadingScreen`, which takes over awaiting the same in-flight `Future` (a `Future`'s cached result/error delivers to any number of listeners — verified empirically, not just assumed) and `pushReplacement`s into `GameScreen` on success. `GameScreen` gained an optional `pregenerated: DifficultyResult?` param — used directly when present, falling back to the old synchronous call otherwise (defensive; not expected to trigger from `_onPlay` anymore). A synchronous `if (_starting) return;` guard (checked before the first `await`, exploiting Dart's single-threaded cooperative scheduling) plus disabling both Play/Resume buttons prevents a double-tap from firing two concurrent generations. Verified on device across all tiers.
- **Diagnostic tool:** `engine/tool/probe_9x9.dart` — kept as a committed tool. Measures per-tier attempts-to-hit/wall-time/fallback-rate/served-grade-distribution against the real `PuzzleService` (N configurable), plus a `runMediumYieldOnly` mode mapping raw clue-count → grade yield directly via `Generator`+`DifficultyGrader`, bypassing the loop. Reusable pattern for tuning generation on other apps in the same family (wordplay/wellness).

### Puzzle pre-generation pool — COMPLETE (all 3 steps landed, commits `ef089df`, `f669603`, `a87ca84`)

Real fix (a) for the structural generation wall-time tail noted above: rather than continuing to hide Medium/Expert's slow generation behind a spinner, bank pre-generated puzzles ahead of need so the common case is an instant read. **Slow buckets only** — 9×9 **Medium, Hard, Expert**. Beginner/Easy (9×9) and all of 6×6 stay on the current on-demand generate-and-grade path; they're already fast, so pooling them buys nothing.

- ✅ **Step 1 — infrastructure + tests, no integration (commit `ef089df`):** two new files, neither imported by `main.dart` yet — the pool is inert and unreachable from the running app after this commit.
  - `app/lib/puzzle_pool.dart`:
    - `PoolEntry` — a single banked puzzle: flat row-major `puzzle`/`solution` arrays + `gradedDifficulty` (a `Difficulty.name` string), `toJson`/`fromJson`. Matches `PersistedGameState`'s flat-array serialization idiom exactly — no new convention introduced.
    - `PuzzlePool` — bucketed on `(gridSize, difficulty)` via `bucketKey`, key-general (not hardcoded to the three slow tiers, even though only those are ever refilled in practice). `depth = 2` is the target bucket size. `take(config, difficulty)` pops index 0 of the matching bucket, persists the shrink, returns `null` on a missing/empty bucket — total, never throws. `refill(config, difficulty)` generates ONE puzzle via a self-contained `compute()` isolate entry point (deliberately not reusing `puzzle_loading.dart`'s — this file must stay decoupled from the UI/loading-screen layer). `clear()` wipes the whole pool.
    - Persistence: `shared_preferences` key `sudoku_puzzle_pool`, `{'v': 1, 'buckets': {...}}` shape, version-guarded (mismatch → whole pool cleared) and corrupt-blob-safe (malformed JSON/shape → cleared, never throws) — mirrors `GameStateRepository`'s load-time handling.
  - **Store-don't-drop decision:** `depth` is a **soft target, not an invariant**. `refill` gates whether a *new generation is triggered* on depth (no-op, no `compute()` call, if the requested tier's bucket is already `>= 2`) — but once a generation has actually run, its result is **always stored**, even if that means the target bucket transiently sits at 3. Dropping a completed generation to hold an exact cap would waste exactly the expensive work the pool exists to bank; the next `take()` on that tier draws the bucket back down to 2 (or below) naturally.
  - **Filed by actual graded tier, not the requested target:** `refill` reads `result.actualGrade` off the `DifficultyResult` returned by `PuzzleService.generateForDifficulty` (already graded internally — no re-grade needed) and files the entry under `bucketKey(config.size, result.actualGrade)`. A Medium refill that grades Hard lands in the Hard bucket, not Medium — same principle as the existing `bestSoFar` fallback in `PuzzleService`: a generated puzzle is always served/stored as what it actually graded, never mislabeled as what was requested.
  - **Duplicated `_parseDifficulty` (temporary, flagged for step 2):** `main.dart:37`'s `_parseDifficulty` is file-private, so `puzzle_pool.dart` cannot import it. Rather than touch `main.dart` this step (which would make the pool no longer provably inert-in-isolation), `puzzle_pool.dart` carries its own private copy, used by `PoolEntry.difficulty` (a typed accessor over the stored `gradedDifficulty` string). Marked `// TODO(step 2): consolidate — extract to shared public parseDifficulty imported by both main.dart and puzzle_pool.dart when the pool is wired in.` — step 2 is exactly when `puzzle_pool.dart` first gets imported into `main.dart`, so the extract + both call-site updates happen in that one edit rather than touching `main.dart` twice.
  - **Tests:** `app/test/puzzle_pool_test.dart`, 7 tests (`flutter test`, confirmed green): `PoolEntry` round-trip, `take` on missing/empty bucket, `take` after manual insert (checks the *persisted* shrink, not just the in-memory return), version-mismatch clear, an 8-case corrupt-blob battery, `clear()`. Generation itself (the `compute()`/isolate path) is intentionally NOT tested here — already covered by the engine's generator tests; this file tests serialization + bucket plumbing only.
- ✅ **Step 2 — wired into `_onPlay`'s read path (commit `f669603`):** `SelectionScreen._onPlay` now tries `PuzzlePool.take()` first, gated by the new `PuzzlePool.isSlowTier(config, difficulty)` (single source of truth for "slow tier" — 9×9 Medium/Hard/Expert — shared by this read and step 3's refill). A hit skips the threshold race entirely (no `generatePuzzleInBackground` call, no `_kLoadingThreshold` wait) and navigates straight in; a miss (or any non-pooled tier) falls through to the existing `generatePuzzleInBackground` + threshold-race + `GameLoadingScreen` path, unchanged.
  - **One shared navigation tail:** all three paths — pool hit, fast generation (under threshold), slow generation (via `GameLoadingScreen`) — now funnel through a single new `_navigateToGame` method in `_SelectionScreenState`, rather than the previous two separate navigation call sites (one in `main.dart`, one inside `GameLoadingScreen` itself). This is the actual, single Phase H new-game-interstitial seam — marked with a comment at the call site — rather than something that would've needed wrapping in three places later. Required changing `GameLoadingScreen.builder: Widget Function(DifficultyResult)` (which performed its own `Navigator.pushReplacement` internally) to `onResult: void Function(BuildContext, DifficultyResult)` (`puzzle_loading.dart`) — navigation now lives entirely in the caller, not the loading screen. Traced (not assumed) that this preserves `_reloadSavedGame()`'s exact existing timing on every path, including the slow path's preexisting quirk where the outer `await` resolves at generation-completion time (when the internal `pushReplacement` fires), not on actual `GameScreen` exit — `Navigator.pushReplacement` completes the *old* route's Future synchronously as part of the call, independent of whether its own returned Future is awaited, so relocating the call from `puzzle_loading.dart` to `main.dart`'s `_navigateToGame` doesn't shift when that resolves.
  - **`_parseDifficulty` consolidated:** new `app/lib/difficulty_parsing.dart` with a single public `parseDifficulty`; the private copies in `main.dart` and `puzzle_pool.dart` (the latter carrying the step-1 TODO) are both deleted, all call sites updated. Resolves the step-1 TODO as planned.
  - **`PoolEntry.toDifficultyResult(GridConfig config)`:** rebuilds `Board`s from the entry's flat arrays via `Board.fromList` and wraps them into a `DifficultyResult` (the shape generation already produces, so `GameScreen`'s existing `pregenerated` param needed no new entry surface) with sentinel `attempts: 0, fellBack: false` (a pooled puzzle ran no grade-match loop, so neither field is real diagnostic signal here). Nullable: an unparseable `gradedDifficulty` degrades to "treat as a pool miss, fall through to generation" — never crashes Play, never serves a mislabeled puzzle.
  - **Verified:** `flutter analyze` 0, all 7 pool tests green, on-device check of all three Play paths (pool hit / fast generation / slow generation via loading screen) — each lands on a playable board, resume unaffected.
  - **Behavioral note — no user-visible change yet:** the pool is wired for reads but nothing populates it until step 3. Every slow-tier Play currently misses (empty bucket) and falls straight through to normal generation, so real-world behavior is unchanged in practice until step 3 lands and starts banking puzzles. The instant-play payoff only appears once the pool is actually warm.
- ✅ **Step 3 — refill wired, feature complete (commit `a87ca84`):** a new `_maybeRefillPool(config, target)` in `_SelectionScreenState` — `isSlowTier`-gated, fires `unawaited(PuzzlePool().refill(config, target))` — is called from **both** `_onPlay` tails: the pool-hit branch (right before its early `return`) and the shared miss tail (after fast-generation and slow-generation both fall through to it). Exactly one refill fires per game start, enforced by control flow — the hit branch's early `return` makes the two call sites mutually exclusive — not by an in-flight guard.
  - **Timing:** the call sits after navigation has already resolved in both branches, so refill's `compute()` isolate runs while the player is already on the freshly-loaded board — it never adds latency to the read it replenishes. Fast tiers (Beginner/Easy 9×9, all 6×6) are gated out by `isSlowTier`, so no isolate ever spins up for them.
  - **Reentrancy:** deliberately no in-flight guard. A rare cross-game concurrent double-refill (e.g. a fast finish immediately followed by another same-tier Play, both firing before the first refill's isolate returns) can transiently overshoot a bucket to 3 — exactly the transient state `refill`'s store-don't-drop design (step 1) already tolerates; the next `take()` on that tier draws it back down. Traced and accepted by design, not a bug.
  - **No context/mounted guard needed:** neither `_maybeRefillPool` nor `PuzzlePool.refill` touches `BuildContext` or calls `setState` — the unawaited Future runs independent of the widget's lifecycle, same pattern as the existing unguarded `unawaited(GameStateRepository().clear())` at the top of `_onPlay`.
  - **Verified:** `flutter analyze` 0, all 7 pool tests green, on-device: playing a slow-tier game and then starting another game at the *same* tier serves an instant pool hit with no loading screen (board renders with holes correctly); fast tiers unaffected.
  - **Operational reality now that it's live:** slow 9×9 tiers (Medium/Hard/Expert) serve instantly from a warm bucket in steady-state play. The pool is bucketed per `(gridSize, difficulty)` at `depth = 2`, so each tier warms independently — a warm Hard bucket says nothing about Medium or Expert. Two cases still fall back to normal (non-instant) generation, both by design, not bugs: the **cold-pool first game** at each tier (nothing to warm it yet) and **back-to-back fast finishes** at the same tier (draws can outrun refill's one-puzzle-per-game trickle). Important to remember: **the pool hides the generation cost, it does not reduce it** — the underlying `countSolutions`-on-sparse-boards cost (see "Structural generation wall-time tail" below) is unchanged; the pool just pays it ahead of time in the background instead of in front of the player. The actual root-cost fix — improving `DifficultyGrader`'s Medium detection — remains item (b) below, still deferred to post-launch.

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
- **New-game flow (D-4, superseded by the Generation performance work — see that section for full detail):** `SelectionScreen` is the root route (`SudokuApp.home`). Generation itself now lives in engine `PuzzleService.generateForDifficulty` (not app-layer `_GameScreenState._generateForDifficulty`, which no longer exists), and `SelectionScreen._onPlay` is async: it races `generatePuzzleInBackground` (runs on a background isolate via `compute()`) against `_kLoadingThreshold` (350ms) — under threshold, pushes `GameScreen` directly with the already-computed `pregenerated` result (no spinner); over threshold, pushes `GameLoadingScreen`, which awaits the same in-flight generation and `pushReplacement`s into `GameScreen` on success. `_difficulty` is set from `result.actualGrade` (computed once, inside the loop) rather than a separate re-grade call. 9×9's sweep now front-loads Medium at `(24 + step).clamp(24, 26)` and gives Hard a swept target (`30 - step * 2`, not `null`); 6×6 is unchanged — still an early-return single pass with `_difficulty` set from `widget.targetDifficulty` directly (see Known deviations). "New Game" in the completion dialog calls `Navigator.popUntil(route.isFirst)`, returning to `SelectionScreen`; the new `GameScreen` push creates a fresh `_GameScreenState`, so all per-game fields reinitialize in `initState` with no manual reset.
- **Stats persistence (E):** `StatsRepository` uses `shared_preferences` with stable string keys `sudoku_stats_{gridSize}_{difficulty.name}` (e.g. `sudoku_stats_9_medium`). Each value is a compact JSON blob `{"s":started,"c":completed,"b":bestTimeSecs}` — `b` omitted when null. Stats are keyed on `_difficulty`: actual graded difficulty for 9×9, requested tier for 6×6 (technique grader only yields Beginner on 6×6 — see Known deviations). `_gameStarted` bool in `_GameScreenState` gates the first-digit-entry `recordGameStarted` call (fires once per game session, never reversed).
- **Settings persistence (F):** `SettingsRepository` uses `shared_preferences` with stable keys `sudoku_setting_{name}` (e.g. `sudoku_setting_show_errors`). Four bool values, all default `true`. Loaded in `GameScreen.initState()` via `.then()`; reloaded after `await Navigator.push(settings)` on return. No auto-pause on settings open — timer runs during the brief settings visit (not cheating-relevant). `_showErrors` is rendering-only: gates the `conflict` local variable in `_GridPainter._drawValue` only.
- **Dark mode (pulled from Part 2 into Part 1 — COMPLETE):** `AppTheme.light` / `AppTheme.dark` in `app/lib/app_theme.dart` — M3 `ColorScheme.fromSeed().copyWith()` for both modes; `surfaceTint: Colors.transparent` disables elevation tinting. Module-level `_themeModeNotifier` (`ValueNotifier<ThemeMode>`, private to `main.dart`) drives `MaterialApp.themeMode`; pre-loaded from `SettingsRepository` before `runApp()` so dark-mode users see no light flash. Grid painter uses `_GridColors` struct (factory constructors `.light()` / `.dark()`, plus `.wallpaper()` — see below) chosen by `Theme.of(context).brightness` plus an explicit `wallpaperActive` flag. Toggle lives in Settings > APPEARANCE; wired into `SettingsScreen` via `onThemeModeChanged: ValueChanged<bool>?` callback (notifier stays private, avoids circular import). Two-way only (Light / Dark), default Light, moot while a wallpaper is active. Persisted as `darkMode: bool` in `SettingsData` under key `sudoku_setting_dark_mode`.
- **Wallpaper backgrounds (COMPLETE, see fuller section above):** `Column` non-flex children get **unbounded max-height** from Flutter — this is why the board's `AspectRatio` was never actually height-protected by the surrounding `Expanded` and could overflow on short devices; fixed by wrapping it in `Flexible(fit: FlexFit.loose)` specifically (not `Expanded`, which would stretch it into a non-square rectangle whenever there's vertical headroom). Worth remembering for any future layout work in this same `Column` — don't assume `Expanded` alone bounds a non-flex descendant's size.

---

## Testing rule (IMPORTANT — read before running any test)

- Run tests with **`dart run --enable-asserts test/<file>.dart`** in the **FOREGROUND only**. The `--enable-asserts` flag is required — plain `dart run` strips assert statements, causing assert-based tests (e.g. Board.setValue bounds checks) to silently pass when they should fire.
- **NEVER use `dart test`** — its harness stalls between tests on this machine (stalls are not code bugs; they're the harness). `dart run` on the test file executes the suite directly and works reliably.
- **Never background test processes and never poll output files in loops** — doing so spawned multiple stray dart VMs that pinned CPU and produced phantom "hangs." One blocking run at a time.
- If a run appears to hang: it is almost always either (a) stray leftover dart processes — check `ps aux | grep -i dart | grep -v grep` and `pkill -9 dart` — or (b) a genuine bad-input edge case in one specific test (time the suspect call directly in isolation before assuming the infrastructure is at fault).
- **Flutter app smoke test** (`app/test/widget_test.dart`): pumps `SudokuApp`, asserts `SelectionScreen` renders `'Play'`. Run via `flutter test test/widget_test.dart` from `app/`. Use as a quick regression gate after app-layer changes. This is separate from the engine tests above — `flutter test` works fine for Flutter widget tests; the `dart run` / no-`dart test` rule applies only to the engine package.

---

## Known deviations / post-launch

- **Hard-vs-Expert proxy (9×9):** the difficulty grader splits the stalled-puzzle bracket by clue count (clues ≤ 25 → Expert; > 25 → Hard) rather than real advanced-technique detection (X-Wing, Swordfish, XY-Wing, etc.). Marked `TODO(post-launch)` in `lib/src/difficulty.dart`. To be confirmed with Amit; first post-launch enhancement candidate.
- **6×6 difficulty is a clue-density proxy:** the technique-based grader reliably yields only Beginner for 6×6 regardless of clue count (confirmed by a 220-puzzle probe: easy=2, medium=0, hard=1 out of 220). Generation targets fixed clue-count band tops and `_difficulty` is set directly from the requested tier — no grade-match loop. Bands: Beginner=20, Easy=17, Medium=14, Hard=12 (practical floor=11, 100% unique-solution rate confirmed by probe). Distinct from 9×9 where real technique grading applies. Marked `TODO(post-launch)`.
- **9×9 Medium is structurally rare in the technique grader (mitigated, not eliminated):** a clue-count → grade yield probe (`probeMediumYield`, see Generation performance section above) showed Medium tops out at ~30% yield (at 24 clues) and is ~0% above 28 clues, across the full 24–34 range tested. This isn't a tuning miss — it's how the technique-based grader's difficulty boundaries fall on 9×9. A2 (`6fd2441`) mitigates it: front-loading the best-yield clue count and capping Medium's attempts at 25 dropped the fallback rate from 8–10% to 6% (both sweep directions were probed; 24-front-load won). The residual 6% fallback (serves Easy, per the existing `bestSoFar` tie-break-to-easier policy) and the generation wall-time tail are **not sweep-fixable** — real fixes are a pre-generation pool or improving the grader's Medium detection (see Post-launch code-health TODO below). Not a correctness bug; `bestSoFar` always serves a labeled puzzle.
- **iOS force-kill lifecycle save gap:** Swiping an app away directly from the app switcher without first backgrounding (swipe-to-home) may not fire `didChangeAppLifecycleState(paused/inactive)`, so a force-killed session can lose elapsed time accrued since the last mutation or pause. Normal backgrounding (swipe-to-home) and system-triggered suspensions are covered. Platform limitation, accepted for MVP. **Narrowed by `4be75ee`:** normal backgrounding now auto-pauses and freezes the timer (see Post-launch code-health TODO below), so this gap is now force-kill-only.

---

## Post-launch code-health TODO

These came out of a full deep-dive code review (engine + app layer) done this session. The codebase was found to be in good shape overall. A handful of items had real-world failure modes and were fixed immediately, across two review passes (`bd60304`, then `34d981b`/`2cf10c2`/`4be75ee`); everything else below is deliberately deferred to post-launch. (Distinct from "Known deviations" above: those are intentional product/difficulty decisions; this section is code-quality findings.)

**Fixed this session (commit `bd60304`):**
- **Generation RNG:** replaced per-call `Random()` with a single reused `_rng` field. The 6×6 path was creating a fresh time-seeded `Random()` per generate, so two 6×6 games started in the same millisecond could produce identical puzzles. Both grid-size paths now share the field.
- **Dialog button contrast:** completion + game-over "New Game" buttons now use `cs.onPrimary` instead of hardcoded `Colors.white`, for correct contrast in dark mode.

**Second review pass — fixed:**
- **Save/clear race (`34d981b`):** on a winning/losing move, `_saveGame()` ran before the win/loss check set its terminal flag, so a fire-and-forget save could land after the terminal `clear()` and leave a finished game showing as resumable. Fixed by moving `_saveGame()` to after `_checkLoss()`/`_checkWin()` in `_onDigit`, and after `_checkWin()` in `_onHint`, so the existing `if (_completed || _failed) return;` guard suppresses the terminal-move save entirely.
- **Reset double-count (`2cf10c2`):** `_onResetGame` set `_gameStarted = false`, so the next digit re-fired `recordGameStarted`, inflating `gamesStarted` once per reset and over-dragging success %. Fixed by keeping `_gameStarted = true` through a reset — a reset is a fresh attempt at the same puzzle, counted once.
- **Auto-pause on background (`4be75ee`):** the timer previously kept running while the app was backgrounded. `didChangeAppLifecycleState` now fully pauses via `_onPause` on `AppLifecycleState.paused` (stops the stopwatch, cancels the ticker, shows the overlay on return), while transient `inactive` events keep only the lightweight save. This partially narrows the "iOS force-kill lifecycle save gap" under Known deviations — normal backgrounding now freezes the timer; only a force-kill from the app switcher (which may not deliver `paused`) still bypasses it.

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
- **RESOLVED — hinted games:** a game completed using hints **counts as a completion** (so it contributes to success %), but is **excluded from best-time records** (a hinted game cannot set a best time). This keeps best-time records honest. Implement accordingly: track whether any hint was used in a game, and gate best-time updates on hint-free completion.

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

## Account & access state (real-project + store, as of 2026-07-06)

Consolidated here so a cold session knows what exists without re-explaining. This is current-state, NOT a go-live clearance — Apple/Play verification and the Firestore region choice are still pending.

- **Firebase project "Sudoku"** — EXISTS. Rohan has Editor access as 1.rohanrsinha@gmail.com. Firestore DB region NOT yet chosen (permanent/irreversible once set — confirm before creating).
- **AdMob** — account created by Amit; Rohan has Admin access. Apps/ad-units not set up yet (Phase H).
- **D-U-N-S** — ready for the company. Feeds org-account creation; does NOT by itself confirm the accounts are established / have-published-before, so Decision #3 (closed-test gate) stays OPEN.
- **Apple Developer org enrollment** — submitted, verifying (~6 working days).
- **Google Play org account** — not yet started.
- **Publishing entity** — "The Golden Girls LLC". Use this exact legal name for App Store / Play seller name and all account consistency.
- **What this unlocks:** the whole login feature (incl. real email verification once swapped off the emulator to the real project) + the analytics/Crashlytics/real-ad-unit majority of Phase H. Only IAP + store submission wait on Apple/Play verification.

---

## Store submission checklist (build in from first submission, not patched later)

> Verified against Apple/Google docs as of June 2026; both update periodically — re-confirm at submission time.

### ⏰ Timeline risk — working assumption
- **Google Play closed-testing rule:** the 14-day-with-12-testers closed test applies to **new personal** accounts created after Nov 13 2023. **Working assumption: the app publishes under an established (not newly created) company account (The Golden Girls LLC), so this gate does NOT apply.** This is unverified — Rohan to confirm with Amit before submission that the company Play and Apple accounts are established and have published before. Low risk, but if the account turns out to be new, a 14-day delay would land in the final week. Verify early.
- **Access/roles:** confirm whether Rohan is added to the company's Play Console and App Store Connect with a role that can complete the Data Safety form, App Privacy details, signing, and submission — or whether builds are handed to the company to submit. This affects how the compliance prerequisites below get done.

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
- Target a recent Android API level (confirm current requirement at build time).
- Account deletion path — accounts now DO exist (auth pulled into Part 1, see "Auth module build status"). This is triggered pre-launch; needs a real deletion path (Auth user + Firestore `users/{uid}` doc) before submission, not deferred. Not yet built — flagged here so it isn't missed.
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
2. **Hinted games in stats:** ✅ RESOLVED — count as completion (contributes to success %), excluded from best-time records.
3. **Company store accounts:** 🟡 WORKING ASSUMPTION — publishes under an established (not newly created) company account, so the 14-day closed test does not apply. Unverified; Rohan to confirm with Amit before submission, plus confirm his access/role for compliance forms and submission.
4. **Accounts pulled into Part 1:** ✅ RESOLVED (2026-07-06) — Amit authorized moving account/auth from Part 2 into Part 1. Scope is **auth + profile only**: email-OTP sign-in (Firebase Auth, no phone/SMS) and a profile (first name, last name, email, region) written to Firestore `users/{uid}`. **Sharp boundary: this does NOT extend to cloud sync of game state** — stats, settings, and saved-game/resume data stay on-device via the existing `shared_preferences` repositories, untouched by this workstream; cross-device continuity of that data remains Part 2 (OUT OF SCOPE item C, cloud-sync half). `requireAuth` is a single named const, default `true` (mandatory); Amit may flip it pre-launch (see "Auth module build status" below). Region selection and real-Firebase-project wiring are still pending.
