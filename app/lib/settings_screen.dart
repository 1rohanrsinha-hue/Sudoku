import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'analytics/analytics_service.dart';
import 'app_background.dart';
// auth_config.dart is a LEAF file with no imports of its own, so this is safe
// to import from anywhere — no cycle. Reaching the same const through
// auth_gate.dart would NOT be: that file imports main.dart, which imports this
// one. Keep reading requireAuth from the config, never from the gate.
import 'auth/auth_config.dart' show requireAuth;
import 'auth/auth_service.dart';
import 'auth/profile_service.dart';
import 'game_state_repository.dart';
import 'iap/iap_service.dart';
import 'puzzle_pool.dart';
import 'settings_repository.dart';
import 'stats_repository.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.onResetGame,
    this.onThemeModeChanged,
    this.onWallpaperChanged,
    this.inGame = false,
  });

  // Non-null only when opened from GameScreen; drives "Reset current game" row.
  final VoidCallback? onResetGame;
  final ValueChanged<bool>? onThemeModeChanged;
  final ValueChanged<AppWallpaper>? onWallpaperChanged;

  // True only when opened from within a game (GameScreen pause → Settings).
  // Locks the hint/mistake dropdowns so the budget can't change mid-game.
  // Explicit flag — Settings never reads game state, and this is deliberately
  // NOT derived from onResetGame.
  final bool inGame;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  SettingsData? _settings;

  // Whether UMP wants a "Manage consent" entry point. Read from UMP's own cached
  // state (populated by the launch-time requestConsentInfoUpdate in main()) — no
  // parallel store. Null until the read returns; the row is hidden unless the
  // status is `required`.
  PrivacyOptionsRequirementStatus? _privacyOptionsStatus;

  @override
  void initState() {
    super.initState();
    SettingsRepository().load().then((s) {
      if (mounted) setState(() => _settings = s);
    });
    ConsentInformation.instance.getPrivacyOptionsRequirementStatus().then((s) {
      if (mounted) setState(() => _privacyOptionsStatus = s);
    });
  }

  Future<void> _update(SettingsData updated) async {
    await SettingsRepository().save(updated);
    if (mounted) setState(() => _settings = updated);
  }

  // Re-open the UMP privacy options form. On dismissal, re-derive the consent
  // booleans and re-apply the levers so a REVOKE takes effect live this session
  // (analytics + Crashlytics off immediately), not next launch. No local store —
  // UMP native holds the truth; ATT is re-read from its current status. Safe
  // without a `mounted` guard: it touches no `context` or `setState`, only the
  // `analytics` global and the SDKs.
  void _manageConsent() {
    ConsentForm.showPrivacyOptionsForm((FormError? e) async {
      if (e != null) {
        debugPrint('Privacy options form error: ${e.message}');
        return;
      }
      final status = await ConsentInformation.instance.getConsentStatus();
      final consentGranted = status == ConsentStatus.obtained;
      var attGranted = defaultTargetPlatform != TargetPlatform.iOS;
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        attGranted =
            await AppTrackingTransparency.trackingAuthorizationStatus ==
            TrackingStatus.authorized;
      }
      await applyConsent(consentGranted: consentGranted, attGranted: attGranted);
    });
  }

  void _confirmReset() {
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Reset this puzzle?',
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
            child: const Text('Reset'),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true && mounted) {
        Navigator.of(context).pop();
        widget.onResetGame!();
      }
    });
  }

  Future<bool?> _confirmLogout() {
    // In wallpaper mode the default dialog surface is translucent, so the photo
    // shows through and the text/buttons are hard to read. Give it an opaque
    // dark card there; light/dark keep their legible default (null).
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Log out?',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        content: const Text("You'll need to sign in again."),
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
            child: const Text('Log out'),
          ),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    final confirmed = await _confirmLogout();
    if (confirmed != true) return;
    if (!mounted) return;
    // Capture the Navigator before the signOut await so no context is reached
    // through after that async gap (clears use_build_context_synchronously
    // legitimately, not via suppression). The mounted guard above covers the
    // dialog await, so every context access is immediately preceded by a
    // mounted check with no await between.
    final navigator = Navigator.of(context);
    // Only sign out — never touch shared_preferences. Stats, settings, and the
    // saved game stay on-device (Decision #4's sharp boundary).
    await AuthService().signOut();
    if (!mounted) return;
    // signOut has already flipped authStatusNotifier, so AuthGate has swapped
    // its child to LoginScreen underneath. popUntil only clears the routes
    // pushed ABOVE AuthGate (Settings, and GameScreen when in-game) — it does
    // not route to LoginScreen; AuthGate does the swap.
    navigator.popUntil((r) => r.isFirst);
  }

  // Deliberately diverges from _logout's Decision #4 boundary: a deleted
  // account has no owner to return to, so local stats/saved game/puzzle pool
  // go with it. Cosmetic settings (theme, wallpaper) survive.
  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _TypedDeleteDialog(),
    );
    if (confirmed != true) return;
    if (!mounted) return;

    // Re-auth is unconditional, never a requires-recent-login recovery. Errors
    // and retries are handled inside the dialog; it pops true only on success.
    final reauthed = await showDialog<bool>(
      context: context,
      builder: (_) => const _ReauthDialog(),
    );
    if (reauthed != true) return;
    if (!mounted) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final uid = user.uid;
    // Both captured before any async gap below.
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    try {
      // Doc FIRST: the owner-lock rule (request.auth.uid == uid) only permits
      // this while still authenticated. Auth-first would strand a Firestore
      // doc that nobody — not even its former owner — could ever delete.
      await ProfileService().deleteProfile(uid);
      await AuthService().deleteAccount();
    } catch (e, st) {
      debugPrint('Account deletion failed: $e\n$st');
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text("Couldn't complete deletion. Please try again."),
        ),
      );
      return;
    }

    // Only after the Auth user is gone. Scoped with the uid CAPTURED ABOVE, not
    // currentUserScope() — deleteAccount() has already run, so currentUser is
    // null here and currentUserScope() would resolve to the guest namespace:
    // it would wipe the guest bucket and orphan this account's data on the
    // device forever. PuzzlePool is device-global (a perf cache, not account
    // data) and takes no scope.
    await GameStateRepository(uid).clear();
    await StatsRepository(uid).clearAll();
    await PuzzlePool().clear();

    if (!mounted) return;
    // deleteAccount already flipped authStatusNotifier, so AuthGate has swapped
    // its child to LoginScreen underneath. popUntil only clears the routes
    // pushed above it — it does not route to LoginScreen.
    navigator.popUntil((r) => r.isFirst);
  }

  /// Dispatches the Remove-Ads purchase and returns. The entitlement flips
  /// later via purchaseStream -> _onPurchaseUpdates -> _applyEntitlement, which
  /// updates removeAdsEntitledListenable and rebuilds the row. Touches no
  /// context and calls no setState, so it needs no mounted guard.
  ///
  /// ⚠️ NOTHING VISIBLE HAPPENS TODAY, AND THAT IS THE SHIPPED-INERT STATE.
  /// No console product exists, so queryProductDetails returns the id in
  /// notFoundIDs and buyRemoveAds returns after a debugPrint. Not a bug.
  ///
  /// ⚠️ NO CALLER TODAY — the "Remove Ads" row was removed from the ACCOUNT
  /// section after Apple's Guideline 2.1(a) rejection. Kept live and wired so
  /// restoring the row is a UI-only change once the store product exists.
  // ignore: unused_element
  void _removeAds() {
    iap.buyRemoveAds();
  }

  /// Dispatches a restore and acknowledges when the CALL returns — never gated
  /// on an entitlement that may or may not arrive later, per the IapService
  /// contract. A restore that finds nothing is still a completed restore.
  ///
  /// `.then` rather than `async`, so the `mounted` check immediately precedes
  /// the context use with no await between it and the read — the same shape
  /// _deleteAccount achieves by capturing the messenger before its gap.
  ///
  /// ⚠️ NO CALLER TODAY — see _removeAds above. Apple requires a Restore
  /// Purchases affordance only where a purchase is offered; with the buy row
  /// gone there is nothing to restore, and both rows return together.
  // ignore: unused_element
  void _restorePurchases() {
    iap.restorePurchases().then((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Restore complete')));
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    if (s == null) {
      // Wrapped like every other Scaffold in the app: this was the one screen
      // AppBackground did not cover, so it was the one screen with no system-bar
      // style of its own. Transient (settings load), but a special case that
      // costs one line to remove is not worth keeping.
      return const Scaffold(
        body: AppBackground(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final cs = Theme.of(context).colorScheme;
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email;
    final list = ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        _SectionHeader('APPEARANCE'),
        _SwitchTile(
          label: 'Dark Mode',
          subtitle: 'Use a dark color theme',
          value: s.darkMode,
          onChanged: (v) {
            _update(s.copyWith(darkMode: v));
            widget.onThemeModeChanged?.call(v);
          },
        ),
        const SizedBox(height: 24),
        _SectionHeader('WALLPAPER'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _WallpaperGrid(
            wallpapers: AppWallpaper.values,
            current: AppWallpaper.fromStorageKey(s.wallpaper),
            onSelect: (w) {
              _update(s.copyWith(wallpaper: w.storageKey));
              widget.onWallpaperChanged?.call(w);
            },
          ),
        ),
        const SizedBox(height: 24),
        _SectionHeader('GAMEPLAY'),
        _BudgetDropdown(
          label: 'Number of hints',
          value: s.hintCount,
          enabled: !widget.inGame,
          onChanged: (v) => _update(s.copyWith(hintCount: v)),
        ),
        _BudgetDropdown(
          label: 'Number of mistakes allowed',
          value: s.mistakeLimit,
          enabled: !widget.inGame,
          onChanged: (v) => _update(s.copyWith(mistakeLimit: v)),
        ),
        if (widget.inGame)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: Text(
              'Finish or abandon your game to change these.',
              style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
            ),
          ),
        _Divider(),
        _SwitchTile(
          label: 'Error highlighting',
          subtitle: 'Show conflicting digits in red',
          value: s.showErrors,
          onChanged: (v) => _update(s.copyWith(showErrors: v)),
        ),
        _Divider(),
        _SwitchTile(
          label: 'Timer',
          subtitle: 'Show elapsed time during play',
          value: s.timerVisible,
          onChanged: (v) => _update(s.copyWith(timerVisible: v)),
        ),
        _Divider(),
        _SwitchTile(
          label: 'Same-number highlighting',
          subtitle: 'Tint matching digits when a cell is selected',
          value: s.sameNumberHighlight,
          onChanged: (v) => _update(s.copyWith(sameNumberHighlight: v)),
        ),
        _Divider(),
        // One flag covers audio AND haptics (see soundEnabled in
        // SettingsRepository) — it predates the applause and already gated the
        // haptics, so adding sound needed no new setting and no schema bump.
        // Only the subtitle changed, to stop under-describing what it mutes.
        _SwitchTile(
          label: 'Sound & vibration',
          subtitle: 'Applause on a win, haptic feedback on digit entry',
          value: s.soundEnabled,
          onChanged: (v) => _update(s.copyWith(soundEnabled: v)),
        ),
        if (widget.onResetGame != null) ...[
          const SizedBox(height: 24),
          _SectionHeader('CURRENT GAME'),
          _ActionTile(
            label: 'Reset current game',
            labelColor: const Color(0xFFD32F2F),
            onTap: _confirmReset,
          ),
        ],
        // ⚠️ THE GATE COVERS THE WHOLE SECTION — spacer, header AND rows — not
        // just the rows. It used to guard only the rows while the header and its
        // spacer sat outside it, which was invisible while requireAuth was true
        // (there was always a signed-in user, so the rows always rendered under
        // the header). requireAuth is false as of the auth bypass, so that
        // arrangement rendered a bare "ACCOUNT" heading with nothing beneath it
        // on a screen every player can open. A section header is not a thing to
        // show on its own; it belongs to its rows and lives or dies with them.
        //
        // ⚠️ THE requireAuth TERM IS LOAD-BEARING AND IS NOT REDUNDANT WITH
        // `user != null` — do not "simplify" it away. The two test different
        // things: requireAuth is whether this build HAS a sign-in flow at all,
        // and user != null is whether a session happens to exist.
        //
        // They come apart on exactly one case, which is the reason this term
        // exists: an EXISTING player who signed in BEFORE the auth bypass
        // shipped. Flipping requireAuth changed ROUTING only — it signs nobody
        // out, no startup path calls signOut, and Firebase Auth restores the
        // persisted session at launch — so `currentUser` stays non-null for that
        // player forever. On `user != null` alone they would still see Email,
        // Log out and Delete Account in a build where LoginScreen is
        // unreachable, i.e. a Log out button with no way back in.
        //
        // Gating on requireAuth hides the section for EVERYONE while the bypass
        // is on, legacy session or not. Nothing is deleted: _logout,
        // _deleteAccount, AuthService, the confirm dialogs and every auth screen
        // are untouched. Flip requireAuth back to true and the section returns
        // exactly as it was, still correctly gated on user != null underneath.
        if (requireAuth && user != null) ...[
          const SizedBox(height: 24),
          _SectionHeader('ACCOUNT'),
          // Read-only: which account am I signed in as. Gate is deliberately
          // narrower than the enclosing one — a signed-in user with no email
          // (impossible today: email/password is the only provider) hides this
          // row rather than showing a placeholder, and still sees the action
          // rows below.
          if (email != null && email.isNotEmpty) ...[
            _InfoTile(label: 'Email', value: email),
            _Divider(),
          ],
          // ⚠️ THE "Remove Ads" AND "Restore Purchases" ROWS ARE DELIBERATELY
          // ABSENT. Apple rejected the first submission under Guideline 2.1(a)
          // (App Completeness) because the UI offered a Remove-Ads purchase with
          // no store product behind it. The IAP layer below the UI is untouched
          // and still live (_removeAds / _restorePurchases, iap/iap_service.dart,
          // the removeAdsEntitled seam in ads/ad_service.dart) — only the two
          // rows are gone. Restore them in the same commit that creates the
          // console products, NOT before: a visible row with no product is
          // exactly what was rejected.
          //
          // The leading _Divider() this block used to open with is gone with the
          // rows above it: the Email row already emits a trailing divider, and
          // keeping both would double the rule between Email and Log out.
          _ActionTile(
            label: 'Log out',
            labelColor: const Color(0xFFD32F2F),
            onTap: _logout,
          ),
          _Divider(),
          _ActionTile(
            label: 'Delete Account',
            labelColor: const Color(0xFFD32F2F),
            onTap: _deleteAccount,
          ),
        ],
        // Only shown when UMP requires a re-open path (EEA / regulated regions).
        // Elsewhere getPrivacyOptionsRequirementStatus is `notRequired` and the
        // row stays hidden.
        if (_privacyOptionsStatus ==
            PrivacyOptionsRequirementStatus.required) ...[
          const SizedBox(height: 24),
          _SectionHeader('PRIVACY'),
          _ActionTile(label: 'Manage consent', onTap: _manageConsent),
        ],
        const SizedBox(height: 32),
      ],
    );
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        // See rules_screen.dart. This is also the ONE screen where the
        // wallpaper can change while it is open — the picker is right there —
        // but _update() calls setState, so this whole build (AppBar included)
        // re-runs on selection and the style cannot go stale behind it.
        systemOverlayStyle: appOverlayStyle(
          darkBackground: darkBackgroundFor(context, appWallpaperNotifier.value),
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          color: cs.onSurface,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Settings',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        centerTitle: true,
      ),
      body: AppBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(top: kToolbarHeight),
            child: list,
          ),
        ),
      ),
    );
  }
}

// Label-left / compact-dropdown-right row for the {3,4,5,6} budget settings.
// Mirrors the create-account Region dropdown (initialValue, not the deprecated
// value param; dropdownColor for wallpaper legibility). When disabled the
// DropdownButtonFormField greys itself via onChanged: null — no manual dimming.
class _BudgetDropdown extends StatelessWidget {
  const _BudgetDropdown({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final int value;
  final bool enabled;
  final ValueChanged<int> onChanged;

  static const _options = [3, 4, 5, 6];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: cs.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 88,
            child: DropdownButtonFormField<int>(
              initialValue: value,
              dropdownColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                isDense: true,
              ),
              items: [
                for (final n in _options)
                  DropdownMenuItem(value: n, child: Text('$n')),
              ],
              onChanged: enabled
                  ? (n) {
                      if (n != null) onChanged(n);
                    }
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: cs.onSurfaceVariant,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurface,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 14,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: cs.primary,
          ),
        ],
      ),
    );
  }
}

// Non-interactive label + value row. _ActionTile's sibling: same padding and
// row shape, but no InkWell, no onTap, no chevron. Colors come from the scheme
// roles (never literals), so light/dark/wallpaper all read correctly.
class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 18, color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.label,
    this.labelColor,
    required this.onTap,
  });

  final String label;
  final Color? labelColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                  color: labelColor ?? cs.onSurface,
                ),
              ),
            ),
            if (labelColor == null)
              Icon(Icons.chevron_right_rounded, color: cs.outline, size: 20),
          ],
        ),
      ),
    );
  }
}

// Typed confirmation: the destructive action stays disabled until the user
// types DELETE exactly (case-sensitive). Pops true only from that button.
// Stateful because the button's enablement tracks the field, and a bare
// showDialog builder has no setState to rebuild on change.
class _TypedDeleteDialog extends StatefulWidget {
  const _TypedDeleteDialog();

  @override
  State<_TypedDeleteDialog> createState() => _TypedDeleteDialogState();
}

class _TypedDeleteDialogState extends State<_TypedDeleteDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _matches => _controller.text == 'DELETE';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return AlertDialog(
      backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text(
        'Delete account?',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'This permanently deletes your account and profile. Your statistics, '
            'saved game, and progress on this device will be erased. This cannot '
            'be undone.',
          ),
          const SizedBox(height: 16),
          Text(
            'Type DELETE to confirm.',
            style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _matches ? () => Navigator.of(context).pop(true) : null,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFD32F2F),
          ),
          child: const Text('Delete'),
        ),
      ],
    );
  }
}

// Password re-entry. The retry loop lives HERE, not in the caller: a wrong
// password or a network failure renders inline and the dialog stays open, so
// the user retries in place. Only success pops true; Cancel pops null.
class _ReauthDialog extends StatefulWidget {
  const _ReauthDialog();

  @override
  State<_ReauthDialog> createState() => _ReauthDialogState();
}

class _ReauthDialogState extends State<_ReauthDialog> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _canSubmit => !_busy && _controller.text.isNotEmpty;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    // Captured before the await so no context is reached through the gap.
    final navigator = Navigator.of(context);
    try {
      await AuthService().reauthenticate(_controller.text);
      if (!mounted) return;
      navigator.pop(true);
    } on AuthFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _busy = false;
      });
    } catch (e, st) {
      // Non-AuthFailure (platform/plugin) errors must not strand the spinner.
      debugPrint('Reauthentication failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _error = 'Something went wrong. Please try again.';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return AlertDialog(
      backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text(
        'Confirm your password',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'For your security, re-enter your password to delete your account.',
            style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            obscureText: true,
            enabled: !_busy,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'Password',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (_canSubmit) _submit();
            },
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
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _canSubmit ? _submit : null,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFD32F2F),
          ),
          child: _busy
              ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Delete account'),
        ),
      ],
    );
  }
}

// Chunks the wallpapers into fixed rows of _perRow. Superseded a hardcoded
// take(3) / skip(3) pair of rows, which silently assumed there would only ever
// be six wallpapers — with eleven, skip(3) crammed eight thumbnails into one
// Row. Any count works now.
//
// Short final rows are padded with empty Expanded slots so their thumbnails
// keep the same width as a full row's instead of stretching to fill.
class _WallpaperGrid extends StatelessWidget {
  const _WallpaperGrid({
    required this.wallpapers,
    required this.current,
    required this.onSelect,
  });

  static const _perRow = 3;

  final List<AppWallpaper> wallpapers;
  final AppWallpaper current;
  final ValueChanged<AppWallpaper> onSelect;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < wallpapers.length; i += _perRow) {
      final chunk = wallpapers.skip(i).take(_perRow).toList();
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 12));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var j = 0; j < _perRow; j++) ...[
              if (j > 0) const SizedBox(width: 12),
              Expanded(
                child: j < chunk.length
                    ? _WallpaperThumbnail(
                        wallpaper: chunk[j],
                        selected: current == chunk[j],
                        onTap: () => onSelect(chunk[j]),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}

class _WallpaperThumbnail extends StatelessWidget {
  const _WallpaperThumbnail({
    required this.wallpaper,
    required this.selected,
    required this.onTap,
  });

  final AppWallpaper wallpaper;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final asset = wallpaper.assetPath;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? cs.primary : cs.outline,
                  width: selected ? 3 : 1.5,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  asset != null
                      ? Image.asset(asset, fit: BoxFit.cover)
                      : Icon(
                          Icons.not_interested_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                  if (selected)
                    Container(
                      alignment: Alignment.topRight,
                      padding: const EdgeInsets.all(4),
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: cs.primary,
                        child: Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: cs.onPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            wallpaper.displayName,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      indent: 16,
      endIndent: 16,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
    );
  }
}
