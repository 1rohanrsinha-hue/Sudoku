import 'package:firebase_auth/firebase_auth.dart';

// Namespace for the no-signed-in-user case. requireAuth is true today so a uid
// always exists, but Amit may flip it to false pre-launch; this keeps the key
// construction total rather than nullable. Firebase uids are 28 alphanumeric
// characters, so a real uid can never collide with this literal.
const kGuestScope = 'guest';

// The single place that knows about BOTH Firebase Auth and the sentinel. The
// data repositories (StatsRepository, GameStateRepository) take their scope as
// a constructor argument and never import firebase_auth, so they stay
// auth-agnostic and testable — construct them with any uid string.
//
// Do NOT call this to scope a teardown that runs after the Auth user is gone
// (e.g. account deletion): currentUser is null by then and this would return
// kGuestScope. Capture the uid before the delete and pass it explicitly.
String currentUserScope() =>
    FirebaseAuth.instance.currentUser?.uid ?? kGuestScope;
