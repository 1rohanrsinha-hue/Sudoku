// Throwaway dev harness for exercising auth/ in isolation, before AuthGate
// wires it into the real app (commit 6). Run with:
//   flutter run -t lib/main_auth_dev.dart -d <simulator-id>
// against an emulator you started yourself (`firebase emulators:start
// --only auth,firestore` from app/). Not referenced by main.dart or any
// other file — deleted cleanly when commit 6 lands.
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'auth/auth_state.dart';
import 'auth/firebase_options_dev.dart';
import 'auth/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Unlike main.dart's debug-only init, this harness does not swallow
  // failures: its only purpose is exercising auth, so a broken emulator
  // connection should crash loudly and immediately, not fail silently.
  await Firebase.initializeApp(options: devFirebaseOptions);
  await FirebaseAuth.instance.useAuthEmulator(emulatorHost, 9099);
  FirebaseFirestore.instance.useFirestoreEmulator(emulatorHost, 8080);
  // Harness-only: clears any keychain-held session from a prior run so the
  // harness always launches signedOut, regardless of stale local auth
  // persistence (Firebase Auth persists sessions in the iOS Keychain, which
  // survives app uninstall — see the cached-token diagnostic).
  await FirebaseAuth.instance.signOut();
  initAuthState();
  runApp(const _AuthDevApp());
}

class _AuthDevApp extends StatelessWidget {
  const _AuthDevApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            const LoginScreen(),
            Positioned(
              top: 48,
              right: 16,
              child: ValueListenableBuilder<AuthStatus>(
                valueListenable: authStatusNotifier,
                builder: (context, status, _) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status.name,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
