import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'user_scope.dart';

// One-time migration for the requireAuth true -> false flip (auth_gate.dart).
//
// Before the flip every player had a real Firebase uid, so their saved game and
// stats live under per-uid keys (sudoku_active_game_{uid},
// sudoku_stats_{uid}_{grid}_{difficulty}). After it, currentUserScope() resolves
// to kGuestScope for everyone, so those keys are still on disk but nothing ever
// looks at them again. This copies them across so a live player does not open
// the app to an empty Resume and zeroed statistics.
//
// ⚠️ IT COPIES, IT NEVER DELETES. The per-uid keys stay exactly where they are,
// which is what makes the flip reversible: setting requireAuth back to true
// puts every account straight back onto its own untouched data. The cost is
// duplicated prefs entries for one save and at most ten stats blobs — a few KB,
// paid once, in exchange for a migration that cannot destroy anything.
//
// ⚠️ IT REFUSES TO GUESS. Two ambiguous shapes are left alone rather than
// resolved: an existing guest value is never clobbered (guest always wins), and
// multiple distinct non-guest uids on one device — two accounts having shared
// the phone — are skipped entirely. Merging two players' statistics has no
// defensible semantics (whose best time? whose success rate?), and picking one
// arbitrarily silently discards the other. The old keys survive either way, so a
// skip is recoverable and a bad merge would not be.

// Set once the migration has run, whatever it did or declined to do. Its
// presence is the ONLY thing that stops a second run, so it is written even
// when the migration fails — a migration that failed once fails the same way
// every launch, and retrying it forever would just re-throw on every cold start.
const kMigrationDoneKey = 'sudoku_migration_uid_to_guest_done';

const _kSavePrefix = 'sudoku_active_game_';
const _kStatsPrefix = 'sudoku_stats_';

String get _guestSaveKey => '$_kSavePrefix$kGuestScope';

/// Copies a single pre-flip account's saved game and statistics into the guest
/// namespace. Idempotent: guarded by [kMigrationDoneKey], so the second and
/// every later call returns immediately.
///
/// MUST run after SharedPreferences is available and BEFORE the first
/// uid-scoped repository read. Never throws — a migration failure degrades to a
/// clean guest state (empty Resume, zeroed stats), which is a bad morning for
/// one player and not a launch crash for everyone.
Future<void> migrateUidDataToGuest(SharedPreferences prefs) async {
  try {
    if (prefs.getBool(kMigrationDoneKey) == true) return;
    await _migrateSavedGame(prefs);
    await _migrateStats(prefs);
  } catch (e, st) {
    // Non-fatal by design. The done-flag below still gets written, so a broken
    // migration costs one player their history rather than the app its launch.
    debugPrint('uid -> guest migration failed (non-fatal): $e\n$st');
  }
  try {
    await prefs.setBool(kMigrationDoneKey, true);
  } catch (e, st) {
    // Separate try: if the flag write itself fails, the migration still ran and
    // must not throw. It re-runs next launch, which is safe — every copy below
    // is conditional on the guest key being absent, so a re-run is a no-op.
    debugPrint('uid -> guest migration flag write failed: $e\n$st');
  }
}

Future<void> _migrateSavedGame(SharedPreferences prefs) async {
  final candidates = prefs
      .getKeys()
      .where((k) => k.startsWith(_kSavePrefix) && k != _guestSaveKey)
      .toList();
  // 0 -> nothing to migrate. >1 -> two accounts shared this device and there is
  // no basis for choosing between their saved games; leave guest empty and let
  // the player start fresh rather than hand them someone else's board.
  if (candidates.length != 1) return;
  // Guest wins: a guest save already exists, so the player has already played
  // post-flip and that game is newer than anything from before it.
  if (prefs.containsKey(_guestSaveKey)) return;
  final value = prefs.getString(candidates.single);
  if (value == null) return;
  await prefs.setString(_guestSaveKey, value);
}

Future<void> _migrateStats(SharedPreferences prefs) async {
  // uid -> the stats keys belonging to it, each paired with its
  // '{grid}_{difficulty}' tail so the guest key can be built without re-parsing.
  final byUid = <String, List<(String key, String tail)>>{};
  for (final key in prefs.getKeys()) {
    if (!key.startsWith(_kStatsPrefix)) continue;
    final parsed = _parseStatsKey(key);
    if (parsed == null) continue;
    final (uid, tail) = parsed;
    if (uid == kGuestScope) continue;
    byUid.putIfAbsent(uid, () => []).add((key, tail));
  }
  // 0 -> nothing to migrate. >1 -> multiple accounts; stat-merge semantics are
  // undefined (best times and success rates cannot be combined meaningfully),
  // so skip the whole thing rather than merge or arbitrarily pick a winner.
  if (byUid.length != 1) return;
  for (final (key, tail) in byUid.values.single) {
    final guestKey = '$_kStatsPrefix${kGuestScope}_$tail';
    // Per-key guest-wins, checked individually rather than once for the whole
    // set: a partially-populated guest namespace (player already replayed one
    // difficulty post-flip) keeps its own newer record for THAT difficulty and
    // still inherits the untouched ones.
    if (prefs.containsKey(guestKey)) continue;
    final value = prefs.getString(key);
    if (value == null) continue;
    await prefs.setString(guestKey, value);
  }
}

// Splits 'sudoku_stats_{uid}_{grid}_{difficulty}' into (uid, '{grid}_{diff}').
//
// Split from the RIGHT, not the left: the tail is always exactly two segments,
// while the uid is whatever precedes it. Firebase uids are 28 alphanumeric
// characters so today they contain no underscore, but rsplitting costs nothing
// and does not silently mis-parse if that ever stops being true.
//
// Returns null for anything that does not match the shape — including the
// pre-namespacing 'sudoku_stats_{grid}_{difficulty}' keys that predate fddb94d,
// which have no uid segment at all and are correctly left behind.
(String uid, String tail)? _parseStatsKey(String key) {
  final rest = key.substring(_kStatsPrefix.length);
  final parts = rest.split('_');
  if (parts.length < 3) return null;
  final grid = parts[parts.length - 2];
  // The only two grid sizes this app has ever written. Cheap shape check that
  // rejects a malformed or unrelated sudoku_stats_* key before it is treated as
  // a uid's data.
  if (grid != '6' && grid != '9') return null;
  final uid = parts.sublist(0, parts.length - 2).join('_');
  if (uid.isEmpty) return null;
  return (uid, '${grid}_${parts.last}');
}
