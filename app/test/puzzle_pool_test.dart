import 'dart:convert';
import 'package:engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku_app/puzzle_pool.dart';

// ── Fixture data ─────────────────────────────────────────────────────────────
// Arbitrary range-valid 9×9 flat arrays — serialization/plumbing tests only,
// not solvable puzzles (same approach as persisted_game_state_test.dart's
// 6×6 fixture).

List<int> _flat81(int fill) => List<int>.filled(81, fill);

Map<String, dynamic> _entryJson({
  List<int>? puzzle,
  List<int>? solution,
  String gradedDifficulty = 'medium',
}) =>
    {
      'puzzle': puzzle ?? _flat81(0),
      'solution': solution ?? _flat81(1),
      'gradedDifficulty': gradedDifficulty,
    };

// Builds a raw pool blob in the same shape PuzzlePool._save writes, for
// seeding SharedPreferences directly (bypassing refill()/take() so tests
// don't depend on generation).
String _poolBlob(Map<String, List<Map<String, dynamic>>> buckets, {int v = 1}) =>
    jsonEncode({'v': v, 'buckets': buckets});

const _key = 'sudoku_puzzle_pool';

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('PoolEntry round-trip (9×9)', () {
    final puzzle = List.generate(81, (i) => i % 10);
    final solution = List.generate(81, (i) => (i % 9) + 1);
    final entry = PoolEntry(
      puzzle: puzzle,
      solution: solution,
      gradedDifficulty: 'hard',
    );

    final jsonStr = jsonEncode(entry.toJson());
    final decoded = PoolEntry.fromJson(jsonDecode(jsonStr));

    expect(decoded, isNotNull, reason: 'fromJson returned null on valid data');
    expect(decoded!.puzzle, puzzle, reason: 'puzzle mismatch');
    expect(decoded.solution, solution, reason: 'solution mismatch');
    expect(decoded.gradedDifficulty, 'hard', reason: 'gradedDifficulty mismatch');
    expect(decoded.difficulty, Difficulty.hard,
        reason: 'typed difficulty accessor mismatch');
  });

  test('take on missing bucket returns null, does not throw', () async {
    final pool = PuzzlePool();
    final result = await pool.take(GridConfig.classic9(), Difficulty.medium);
    expect(result, isNull);
  });

  test('take on empty bucket returns null, does not throw', () async {
    SharedPreferences.setMockInitialValues({
      _key: _poolBlob({'9_medium': []}),
    });
    final pool = PuzzlePool();
    final result = await pool.take(GridConfig.classic9(), Difficulty.medium);
    expect(result, isNull);
  });

  test('take after manual insert returns entry and shrinks bucket', () async {
    final first = _entryJson(gradedDifficulty: 'hard', puzzle: _flat81(2));
    final second = _entryJson(gradedDifficulty: 'hard', puzzle: _flat81(3));
    SharedPreferences.setMockInitialValues({
      _key: _poolBlob({
        '9_hard': [first, second],
      }),
    });

    final pool = PuzzlePool();
    final config = GridConfig.classic9();

    final taken1 = await pool.take(config, Difficulty.hard);
    expect(taken1, isNotNull);
    expect(taken1!.puzzle, _flat81(2), reason: 'should pop first entry (index 0)');

    final taken2 = await pool.take(config, Difficulty.hard);
    expect(taken2, isNotNull);
    expect(taken2!.puzzle, _flat81(3), reason: 'should pop second entry next');

    final taken3 = await pool.take(config, Difficulty.hard);
    expect(taken3, isNull, reason: 'bucket should be empty after two takes');

    // Confirm the shrink was actually persisted, not just returned in-memory.
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    expect(raw, isNotNull);
    final decoded = jsonDecode(raw!) as Map<String, dynamic>;
    final buckets = decoded['buckets'] as Map<String, dynamic>;
    expect((buckets['9_hard'] as List), isEmpty,
        reason: 'persisted bucket should be empty, not just the in-memory copy');
  });

  test('version mismatch clears pool on load', () async {
    SharedPreferences.setMockInitialValues({
      _key: _poolBlob({
        '9_medium': [_entryJson()],
      }, v: 99),
    });

    final pool = PuzzlePool();
    final result = await pool.take(GridConfig.classic9(), Difficulty.medium);
    expect(result, isNull, reason: 'version-mismatched pool should read as empty');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_key), isNull,
        reason: 'version-mismatched pool should be cleared from storage');
  });

  test('corrupt-input battery', () async {
    final pool = PuzzlePool();
    final config = GridConfig.classic9();

    Future<void> expectClearsAndReturnsNull(String rawValue, String reason) async {
      SharedPreferences.setMockInitialValues({_key: rawValue});
      final result = await pool.take(config, Difficulty.medium);
      expect(result, isNull, reason: reason);
    }

    // Not valid JSON at all.
    await expectClearsAndReturnsNull('not json{{{', 'malformed JSON string');

    // Valid JSON, but not a map at the top level.
    await expectClearsAndReturnsNull('[]', 'top-level array instead of map');

    // Missing 'v' key entirely.
    await expectClearsAndReturnsNull(
      jsonEncode({'buckets': <String, dynamic>{}}),
      'absent v key',
    );

    // Missing 'buckets' key entirely.
    await expectClearsAndReturnsNull(
      jsonEncode({'v': 1}),
      'absent buckets key',
    );

    // 'buckets' present but not a map.
    await expectClearsAndReturnsNull(
      jsonEncode({'v': 1, 'buckets': <dynamic>[]}),
      'buckets value not a map',
    );

    // Completely empty map.
    await expectClearsAndReturnsNull(jsonEncode(<String, dynamic>{}), 'empty map');

    // Bucket value is not a list — that single bucket should be skipped,
    // not throw; pool loads as if that bucket were absent.
    SharedPreferences.setMockInitialValues({
      _key: jsonEncode({
        'v': 1,
        'buckets': {'9_medium': 'not-a-list'},
      }),
    });
    final skippedBucketResult = await pool.take(config, Difficulty.medium);
    expect(skippedBucketResult, isNull,
        reason: 'non-list bucket value should be skipped, not throw');

    // Entry in the list is not a map — filtered out by PoolEntry.fromJson,
    // bucket loads as empty rather than throwing.
    SharedPreferences.setMockInitialValues({
      _key: jsonEncode({
        'v': 1,
        'buckets': {
          '9_medium': ['not-a-map-entry'],
        },
      }),
    });
    final badEntryResult = await pool.take(config, Difficulty.medium);
    expect(badEntryResult, isNull,
        reason: 'non-map entry should be filtered, not throw');

    // Entry missing required keys (puzzle/solution/gradedDifficulty).
    SharedPreferences.setMockInitialValues({
      _key: jsonEncode({
        'v': 1,
        'buckets': {
          '9_medium': [
            {'puzzle': _flat81(0)}, // solution + gradedDifficulty missing
          ],
        },
      }),
    });
    final missingFieldsResult = await pool.take(config, Difficulty.medium);
    expect(missingFieldsResult, isNull,
        reason: 'entry missing required keys should be filtered, not throw');
  });

  test('clear wipes the pool', () async {
    SharedPreferences.setMockInitialValues({
      _key: _poolBlob({
        '9_hard': [_entryJson(gradedDifficulty: 'hard')],
      }),
    });
    final pool = PuzzlePool();
    await pool.clear();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_key), isNull);

    final result = await pool.take(GridConfig.classic9(), Difficulty.hard);
    expect(result, isNull);
  });
}
