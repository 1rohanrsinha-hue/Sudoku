import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku_app/uid_migration.dart';

// Covers migrateUidDataToGuest (lib/uid_migration.dart) — the one-time copy of
// a pre-flip account's saved game and statistics into the guest namespace.
//
// The interesting assertions here are the NEGATIVE ones. Copying data across is
// the easy half; what the migration must be trusted not to do is clobber a
// newer guest value, guess between two accounts, delete an original, or run
// twice. Each of those has its own test below.

// A stand-in for a real serialized PersistedGameState / StatsRecord blob. The
// migration is opaque to the contents — it moves strings — so a sentinel that
// is obviously identifiable in a failure message beats a realistic payload.
const _uidSave = '{"v":5,"origin":"uid"}';
const _guestSave = '{"v":5,"origin":"guest"}';
const _uidStats = '{"s":10,"c":7,"b":300}';
const _guestStats = '{"s":1,"c":1,"b":42}';

Future<SharedPreferences> _prefsWith(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  group('saved game', () {
    test('single non-guest save migrates to guest', () async {
      final prefs = await _prefsWith({'sudoku_active_game_abc123': _uidSave});

      await migrateUidDataToGuest(prefs);

      expect(prefs.getString('sudoku_active_game_guest'), _uidSave);
      // Never deletes: the original is the safety net that makes the
      // requireAuth flip reversible.
      expect(prefs.getString('sudoku_active_game_abc123'), _uidSave);
    });

    test('existing guest save is NOT clobbered', () async {
      final prefs = await _prefsWith({
        'sudoku_active_game_abc123': _uidSave,
        'sudoku_active_game_guest': _guestSave,
      });

      await migrateUidDataToGuest(prefs);

      expect(prefs.getString('sudoku_active_game_guest'), _guestSave);
    });

    test('two non-guest saves leave guest empty', () async {
      final prefs = await _prefsWith({
        'sudoku_active_game_abc123': _uidSave,
        'sudoku_active_game_def456': _guestSave,
      });

      await migrateUidDataToGuest(prefs);

      expect(prefs.containsKey('sudoku_active_game_guest'), isFalse);
      // Both originals survive — an ambiguous device loses nothing.
      expect(prefs.getString('sudoku_active_game_abc123'), _uidSave);
      expect(prefs.getString('sudoku_active_game_def456'), _guestSave);
    });

    test('no saved game at all is a clean no-op', () async {
      final prefs = await _prefsWith({});

      await migrateUidDataToGuest(prefs);

      expect(prefs.containsKey('sudoku_active_game_guest'), isFalse);
      expect(prefs.getBool(kMigrationDoneKey), isTrue);
    });
  });

  group('stats', () {
    test('single uid migrates every one of its stats keys', () async {
      final prefs = await _prefsWith({
        'sudoku_stats_abc123_9_medium': _uidStats,
        'sudoku_stats_abc123_9_expert': _uidStats,
        'sudoku_stats_abc123_6_hard': _uidStats,
      });

      await migrateUidDataToGuest(prefs);

      expect(prefs.getString('sudoku_stats_guest_9_medium'), _uidStats);
      expect(prefs.getString('sudoku_stats_guest_9_expert'), _uidStats);
      expect(prefs.getString('sudoku_stats_guest_6_hard'), _uidStats);
      expect(prefs.getString('sudoku_stats_abc123_9_medium'), _uidStats);
    });

    test('existing guest stats key is NOT clobbered', () async {
      final prefs = await _prefsWith({
        'sudoku_stats_abc123_9_medium': _uidStats,
        'sudoku_stats_guest_9_medium': _guestStats,
      });

      await migrateUidDataToGuest(prefs);

      expect(prefs.getString('sudoku_stats_guest_9_medium'), _guestStats);
    });

    test('guest-wins is decided PER KEY, not for the whole set', () async {
      // A player who replayed one difficulty post-flip keeps that newer record
      // and still inherits the untouched ones. A single set-wide guard would
      // wrongly skip 9_expert here.
      final prefs = await _prefsWith({
        'sudoku_stats_abc123_9_medium': _uidStats,
        'sudoku_stats_abc123_9_expert': _uidStats,
        'sudoku_stats_guest_9_medium': _guestStats,
      });

      await migrateUidDataToGuest(prefs);

      expect(prefs.getString('sudoku_stats_guest_9_medium'), _guestStats);
      expect(prefs.getString('sudoku_stats_guest_9_expert'), _uidStats);
    });

    test('multiple non-guest uids skip stats migration entirely', () async {
      final prefs = await _prefsWith({
        'sudoku_stats_abc123_9_medium': _uidStats,
        'sudoku_stats_def456_9_hard': _guestStats,
      });

      await migrateUidDataToGuest(prefs);

      expect(prefs.containsKey('sudoku_stats_guest_9_medium'), isFalse);
      expect(prefs.containsKey('sudoku_stats_guest_9_hard'), isFalse);
      expect(prefs.getString('sudoku_stats_abc123_9_medium'), _uidStats);
      expect(prefs.getString('sudoku_stats_def456_9_hard'), _guestStats);
    });

    test('a second uid blocks stats but NOT the saved game', () async {
      // The two migrations are independent: an ambiguous stats picture must not
      // veto an unambiguous save. Guards against someone "simplifying" the two
      // scans into one shared bail-out.
      final prefs = await _prefsWith({
        'sudoku_active_game_abc123': _uidSave,
        'sudoku_stats_abc123_9_medium': _uidStats,
        'sudoku_stats_def456_9_hard': _guestStats,
      });

      await migrateUidDataToGuest(prefs);

      expect(prefs.getString('sudoku_active_game_guest'), _uidSave);
      expect(prefs.containsKey('sudoku_stats_guest_9_medium'), isFalse);
    });

    test('pre-namespacing stats keys are left behind', () async {
      // 'sudoku_stats_{grid}_{difficulty}' predates the uid namespacing
      // (fddb94d) and has no uid segment. It must not parse as a uid of '9'.
      final prefs = await _prefsWith({'sudoku_stats_9_medium': _uidStats});

      await migrateUidDataToGuest(prefs);

      expect(prefs.containsKey('sudoku_stats_guest_9_medium'), isFalse);
    });
  });

  group('done-flag', () {
    test('is set after a run', () async {
      final prefs = await _prefsWith({'sudoku_active_game_abc123': _uidSave});

      await migrateUidDataToGuest(prefs);

      expect(prefs.getBool(kMigrationDoneKey), isTrue);
    });

    test('prevents a second run', () async {
      final prefs = await _prefsWith({'sudoku_active_game_abc123': _uidSave});

      await migrateUidDataToGuest(prefs);
      // The player then deletes their migrated game by finishing it. A second
      // migration would silently resurrect it from the never-deleted uid key.
      await prefs.remove('sudoku_active_game_guest');
      await migrateUidDataToGuest(prefs);

      expect(prefs.containsKey('sudoku_active_game_guest'), isFalse);
    });

    test('a pre-set flag skips the migration outright', () async {
      final prefs = await _prefsWith({
        'sudoku_active_game_abc123': _uidSave,
        kMigrationDoneKey: true,
      });

      await migrateUidDataToGuest(prefs);

      expect(prefs.containsKey('sudoku_active_game_guest'), isFalse);
    });
  });
}
