import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../app_background.dart';
import '../main.dart' show SelectionScreen;
import 'auth_service.dart';
import 'auth_state.dart';
import 'login_screen.dart';
import 'profile_service.dart';

const requireAuth = true;

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    if (!requireAuth) return const SelectionScreen();
    return ValueListenableBuilder<AuthStatus>(
      valueListenable: authStatusNotifier,
      builder: (context, status, _) {
        switch (status) {
          case AuthStatus.unknown:
            return const _AuthLoader();
          case AuthStatus.signedOut:
            return const LoginScreen();
          case AuthStatus.signedIn:
            return const _SignedInGate();
        }
      },
    );
  }
}

class _SignedInGate extends StatefulWidget {
  const _SignedInGate();

  @override
  State<_SignedInGate> createState() => _SignedInGateState();
}

class _SignedInGateState extends State<_SignedInGate> {
  // Null until the profile read is issued. NOT assigned at mount: see build().
  Future<bool>? _profileCheck;

  void _recheckVerification() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser!;
    // Verification is checked BEFORE profile completeness — a new,
    // unverified user must never skip the verify step just because a
    // profile happens to already exist.
    if (!user.emailVerified) {
      return _EmailVerificationScreen(onVerified: _recheckVerification);
    }
    // Issued lazily, on the first build where verification passes — NOT at
    // mount. At signup, signUp() signs the user in before writeProfile()
    // settles, so this State mounts while unverified AND doc-less; a read
    // issued in initState would complete false and stay pinned for the
    // session, routing a complete profile to _ProfileCompletionScreen after
    // "I've confirmed". The guard above must gate the READ, not just the
    // FutureBuilder it feeds.
    //
    // ??= is load-bearing beyond the fix: the read fires at most once per
    // session and is never re-issued on later rebuilds. Account deletion's
    // mid-failure edge depends on that — a doc deleted mid-session must not
    // hand control to _ProfileCompletionScreen. Do not reassign this field.
    final check =
        _profileCheck ??= ProfileService().isProfileComplete(user.uid);
    return FutureBuilder<bool>(
      future: check,
      builder: (context, snapshot) {
        // TODO: no hasError branch — a thrown read (offline /
        // permission-denied) spins forever until restart. Pre-existing; this
        // change relocates the trigger from app-mount to the "I've confirmed"
        // tap. Needs a design decision (retry? sign-out?), not a one-liner.
        if (!snapshot.hasData) return const _AuthLoader();
        return snapshot.data!
            ? const SelectionScreen()
            : const _ProfileCompletionScreen();
      },
    );
  }
}

class _AuthLoader extends StatelessWidget {
  const _AuthLoader();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

class _EmailVerificationScreen extends StatefulWidget {
  const _EmailVerificationScreen({required this.onVerified});

  final VoidCallback onVerified;

  @override
  State<_EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<_EmailVerificationScreen> {
  bool _busy = false;
  String? _message;

  Future<void> _resend() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await FirebaseAuth.instance.currentUser!.sendEmailVerification();
      if (mounted) setState(() => _message = 'Verification email sent.');
    } catch (_) {
      if (mounted) {
        setState(() => _message = "Couldn't send the email. Try again.");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recheck() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await FirebaseAuth.instance.currentUser!.reload();
    } catch (_) {
      // Ignored — falls through to the not-yet-verified branch below.
    }
    if (!mounted) return;
    if (FirebaseAuth.instance.currentUser?.emailVerified == true) {
      widget.onVerified();
      return;
    }
    setState(() {
      _busy = false;
      _message = 'Still not verified — check your inbox (and spam folder).';
    });
  }

  Future<void> _signOut() => AuthService().signOut();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final email = FirebaseAuth.instance.currentUser?.email ?? '';
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 32,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Verify your email',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'We sent a verification link to $email.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_message != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          _message!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    FilledButton(
                      onPressed: _busy ? null : _recheck,
                      child: _busy
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Text("I've confirmed"),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _busy ? null : _resend,
                      child: const Text('Resend email'),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _busy ? null : _signOut,
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCompletionScreen extends StatefulWidget {
  const _ProfileCompletionScreen();

  @override
  State<_ProfileCompletionScreen> createState() =>
      _ProfileCompletionScreenState();
}

class _ProfileCompletionScreenState extends State<_ProfileCompletionScreen> {
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  Region? _selectedRegion;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_loading &&
      _firstNameController.text.trim().isNotEmpty &&
      _lastNameController.text.trim().isNotEmpty &&
      _selectedRegion != null;

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final user = FirebaseAuth.instance.currentUser!;
    try {
      await ProfileService().writeProfile(
        uid: user.uid,
        email: user.email ?? '',
        firstName: _firstNameController.text.trim(),
        lastName: _lastNameController.text.trim(),
        region: _selectedRegion!,
      );
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const SelectionScreen()),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = "Couldn't save your profile. Please try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signOut() => AuthService().signOut();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // In wallpaper mode the dropdown popup surface is translucent, so the form
    // shows through the open region list. Give it an opaque dark menu there;
    // light/dark keep their default (null).
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                24,
                32,
                24,
                32 + MediaQuery.of(context).viewInsets.bottom,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Complete your profile',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        border: Border.all(color: cs.outline, width: 1),
                        borderRadius: BorderRadius.circular(12),
                        color: cs.surface,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _firstNameController,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            enabled: !_loading,
                            decoration: const InputDecoration(
                              labelText: 'First name',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) =>
                                FocusScope.of(context).nextFocus(),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _lastNameController,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.done,
                            enabled: !_loading,
                            decoration: const InputDecoration(
                              labelText: 'Last name',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) =>
                                FocusScope.of(context).unfocus(),
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<Region>(
                            initialValue: _selectedRegion,
                            dropdownColor: wallpaperActive
                                ? const Color(0xFF2A2A2A)
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Region',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final r in Region.values)
                                DropdownMenuItem(
                                  value: r,
                                  child: Text(r.displayName),
                                ),
                            ],
                            onChanged: _loading
                                ? null
                                : (r) => setState(() => _selectedRegion = r),
                          ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(
                                _error!,
                                style: const TextStyle(
                                  color: Color(0xFFD32F2F),
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _canSubmit ? _submit : null,
                            child: _loading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('Save and continue'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _loading ? null : _signOut,
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
