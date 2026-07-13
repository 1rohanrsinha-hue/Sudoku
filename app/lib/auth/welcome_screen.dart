import 'dart:async';

import 'package:flutter/material.dart';
import '../app_background.dart';

// Wording is provisional (Amit may change it) — every user-visible welcome
// string lives here so a reword is a one-place edit.
const kWelcomeGeneric = 'Welcome';
const kWelcomeReturning = 'Welcome back';

// Held at least this long, so the screen reads as a greeting rather than a
// flash. Starts at MOUNT and is the screen's only timer — the greeting itself
// is fixed at construction and never changes while the screen is up.
const _kMinimumHold = Duration(milliseconds: 1500);

// Replaces the post-login spinner outright — it is never shown after one.
//
// The greeting is STATIC: whichever of the two strings applies is chosen in
// initState and rendered unchanged until the screen goes away. It used to open
// generic and swap to "Welcome {name}" when a Firestore read landed, which put
// a text change in the middle of a screen the user was already reading. The
// name is gone, and with it the read, its timeout, and the crossfade that hid
// the swap. [returning] is the only input, and it comes off authFreshSignIn —
// no network, no failure mode, nothing to time out.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.returning,
    required this.onMinimumHoldElapsed,
  });

  final bool returning;
  final VoidCallback onMinimumHoldElapsed;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  late final String _greeting;
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    _greeting = widget.returning ? kWelcomeReturning : kWelcomeGeneric;
    _holdTimer = Timer(_kMinimumHold, () {
      if (mounted) widget.onMinimumHoldElapsed();
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                _greeting,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Fraunces',
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: cs.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
