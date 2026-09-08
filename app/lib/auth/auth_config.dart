// Auth configuration — deliberately a LEAF FILE with NO imports.
//
// It exists so that `requireAuth` can be read from anywhere (auth_gate.dart,
// settings_screen.dart, and whatever needs it next) without dragging in the
// widget that consumes it. auth_gate.dart imports main.dart (for
// SelectionScreen), and main.dart imports settings_screen.dart — so a settings
// screen that reached for the const via auth_gate.dart would close an import
// cycle. Dart tolerates that cycle and it worked, but it is the kind of graph
// that only stays harmless while nobody widens the import.
//
// ⚠️ KEEP THIS FILE IMPORT-FREE. Its whole value is being safe to import from
// anywhere. Adding an import here — especially anything reaching toward
// main.dart or a widget — reintroduces exactly the coupling it was created to
// remove, and does so invisibly.

// ⚠️ FLIPPED TO false — the app is playable with NO login. Auth is BYPASSED,
// not removed: every file under lib/auth/ is still here and still compiles, the
// firebase_auth / cloud_firestore dependencies are untouched, and
// firestore.rules still carries its owner-lock. Flipping this back to true
// restores the entire sign-in flow with no other change.
//
// The false branch in AuthGate.build is the whole of the bypass — it returns
// SelectionScreen before ever reading authStatusNotifier, so LoginScreen, the
// email-verification screen and the profile-completion screen become
// unreachable on every launch, and the cold-launch Firestore users/{uid} read
// in _SignedInGate never fires.
//
// Everything downstream already tolerated this: currentUserScope() resolves to
// kGuestScope with no signed-in user (user_scope.dart). See
// migrateUidDataToGuest (uid_migration.dart) for how pre-flip per-uid saves and
// stats reach the guest namespace.
//
// ⚠️ THIS CONST IS READ BY THE UI, NOT ONLY BY THE GATE — and that second
// reader is not decorative. Settings gates its whole ACCOUNT section on
// `requireAuth && user != null`. `user != null` ALONE IS NOT ENOUGH: flipping
// this flag changes routing only, it signs nobody out, and Firebase Auth
// restores a persisted session at launch — so a player who signed in BEFORE the
// bypass shipped keeps a non-null currentUser forever, and on the session check
// alone would still be shown Log out / Delete Account / Email in a build where
// LoginScreen is unreachable. Any NEW auth-dependent UI needs the same
// treatment: gate on this const, not merely on whether a session exists.
const requireAuth = false;
