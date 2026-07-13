import 'dart:async';

import 'package:flutter/material.dart';
import '../app_background.dart';

// Wording is provisional (Amit may change it) — every user-visible welcome
// string lives here so a reword is a one-place edit.
const kWelcomeGeneric = 'Welcome';
const kWelcomeReturning = 'Welcome back';
String welcomeNamed(String firstName) => 'Welcome $firstName';

// Held at least this long even when the name is already in hand, so the screen
// reads as a greeting rather than a flash.
const _kMinimumHold = Duration(milliseconds: 1500);

// Cap on waiting FOR THE NAME, not on the screen. On expiry the greeting stays
// generic; it does NOT release routing — that waits on the caller's profile
// read, which is also the profile-completeness check. Timing out the routing
// decision too would mean guessing at completeness and risking a complete-
// profile user being sent back to the profile form.
const _kNameTimeout = Duration(milliseconds: 2500);

// Replaces the post-login spinner outright — it is never shown after one.
//
// [nameFuture] is the SAME future the caller routes on; this widget only reads
// the name off it. A fresh sign-in opens on the generic greeting and swaps to
// the named one when the read lands (or stays generic if it times out or
// fails). A restored session passes returning: true and does no network work at
// all — no read, no timeout, no failure mode.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.returning,
    required this.onMinimumHoldElapsed,
    this.nameFuture,
  });

  final bool returning;
  final VoidCallback onMinimumHoldElapsed;
  final Future<String?>? nameFuture;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  late String _greeting;
  Timer? _holdTimer;
  Timer? _nameTimer;
  // Latches on the first of: name arrives, read fails, timeout fires. Whichever
  // wins, the greeting stops changing — a slow read that lands at 3s must not
  // pop a name onto a screen that already settled on the generic wording.
  bool _greetingSettled = false;

  @override
  void initState() {
    super.initState();
    _greeting = widget.returning ? kWelcomeReturning : kWelcomeGeneric;
    _holdTimer = Timer(_kMinimumHold, () {
      if (mounted) widget.onMinimumHoldElapsed();
    });
    if (!widget.returning) {
      _nameTimer = Timer(_kNameTimeout, () => _greetingSettled = true);
      unawaited(_resolveName());
    }
  }

  Future<void> _resolveName() async {
    String? name;
    try {
      name = await widget.nameFuture;
    } catch (_) {
      // A failed profile read just leaves the greeting generic. The caller owns
      // what an errored read means for routing; it must not surface here.
      _greetingSettled = true;
      return;
    }
    if (!mounted || _greetingSettled) return;
    _greetingSettled = true;
    if (name != null && name.isNotEmpty) {
      setState(() => _greeting = welcomeNamed(name!));
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _nameTimer?.cancel();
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
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(
                  _greeting,
                  // Keyed on the text so the switcher actually crossfades the
                  // generic → named swap instead of hard-cutting it.
                  key: ValueKey(_greeting),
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
      ),
    );
  }
}
