import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

enum AuthStatus { unknown, signedIn, signedOut }

final authStatusNotifier = ValueNotifier<AuthStatus>(AuthStatus.unknown);

bool _initialized = false;
StreamSubscription<User?>? _authStateSubscription;

// Must be called after Firebase.initializeApp() (and useAuthEmulator, in
// dev) has completed — authStateChanges() throws if Firebase isn't
// initialized yet. Idempotent: safe to call more than once.
void initAuthState() {
  if (_initialized) return;
  _initialized = true;
  _authStateSubscription = FirebaseAuth.instance.authStateChanges().listen((
    user,
  ) {
    authStatusNotifier.value = user == null
        ? AuthStatus.signedOut
        : AuthStatus.signedIn;
  });
}

void disposeAuthState() {
  _authStateSubscription?.cancel();
  _authStateSubscription = null;
  _initialized = false;
}
