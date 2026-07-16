import 'dart:convert';
import 'package:engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sudoku_app/persisted_game_state.dart';

// ── Helpers ───────────────────────────────────────────────────────────────────

bool _boardsEqual(Board a, Board b, int size) {
  for (var r = 0; r < size; r++) {
    for (var c = 0; c < size; c++) {
      if (a.valueAt(r, c) != b.valueAt(r, c)) return false;
    }
  }
  return true;
}

bool _notesEqual(List<List<Set<int>>> a, List<List<Set<int>>> b, int size) {
  for (var r = 0; r < size; r++) {
    for (var c = 0; c < size; c++) {
      if (!a[r][c].containsAll(b[r][c]) || !b[r][c].containsAll(a[r][c])) {
        return false;
      }
    }
  }
  return true;
}

// ── 9×9 test data ─────────────────────────────────────────────────────────────

// Valid 9×9 Sudoku solution (band-shifted Latin square; all rows/cols/boxes
// unique 1–9). 9 rows × 9 ints = 81 elements.
const _sol9 = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, // row 0
  4, 5, 6, 7, 8, 9, 1, 2, 3, // row 1
  7, 8, 9, 1, 2, 3, 4, 5, 6, // row 2
  2, 3, 4, 5, 6, 7, 8, 9, 1, // row 3
  5, 6, 7, 8, 9, 1, 2, 3, 4, // row 4
  8, 9, 1, 2, 3, 4, 5, 6, 7, // row 5
  3, 4, 5, 6, 7, 8, 9, 1, 2, // row 6
  6, 7, 8, 9, 1, 2, 3, 4, 5, // row 7
  9, 1, 2, 3, 4, 5, 6, 7, 8, // row 8
];

// Given mask: 1=given (fixed at puzzle start), 0=user-fillable. 22 givens.
// 9 rows × 9 ints = 81 elements.
const _given9 = [
  1, 1, 1, 0, 0, 0, 0, 0, 1, // row 0: cols 0,1,2,8
  0, 0, 0, 1, 0, 1, 0, 0, 0, // row 1: cols 3,5
  1, 0, 0, 0, 0, 0, 0, 0, 1, // row 2: cols 0,8
  0, 1, 0, 0, 0, 0, 0, 1, 0, // row 3: cols 1,7
  0, 0, 0, 1, 0, 1, 0, 0, 0, // row 4: cols 3,5
  0, 1, 0, 0, 0, 0, 0, 1, 0, // row 5: cols 1,7
  1, 0, 0, 0, 0, 0, 0, 0, 1, // row 6: cols 0,8
  0, 0, 0, 1, 0, 1, 0, 0, 0, // row 7: cols 3,5
  1, 1, 1, 0, 0, 0, 0, 0, 1, // row 8: cols 0,1,2,8
];

// Builds a 9×9 board: given cells take solution values; userEntries maps
// flat row-major index → digit for user-entered cells.
Board _makeBoard9(GridConfig config, Map<int, int> userEntries) {
  final cells = List<int>.filled(81, 0);
  for (var i = 0; i < 81; i++) {
    if (_given9[i] == 1) cells[i] = _sol9[i];
  }
  for (final e in userEntries.entries) {
    cells[e.key] = e.value;
  }
  return Board.fromList(config, cells);
}

List<int> _flatBoard(Board b, int size) =>
    List.generate(size * size, (i) => b.valueAt(i ~/ size, i % size));

List<List<Set<int>>> _emptyNotes(int size) =>
    List.generate(size, (_) => List.generate(size, (_) => <int>{}));

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  test('9×9 full PersistedGameState round-trip', () {
    // Guard: truncated fixture data becomes a loud failure, not a false green.
    expect(_sol9.length, 81, reason: '_sol9 must be exactly 81 elements');
    expect(_given9.length, 81, reason: '_given9 must be exactly 81 elements');

    final config = GridConfig.classic9();

    // Board states at each undo/redo step ─────────────────────────────────

    // undo[0]: givens only, no user entries. Notes: 2 cells occupied.
    final boardUndo0 = _makeBoard9(config, {});
    final notesUndo0 = _emptyNotes(9);
    notesUndo0[0][3] = {4, 6, 8};
    notesUndo0[2][1] = {2, 8};

    // undo[1]: user entered solution digit at (0,3)=4. Notes updated.
    final boardUndo1 = _makeBoard9(config, {3: 4}); // flat index 3 = row 0, col 3
    final notesUndo1 = _emptyNotes(9);
    notesUndo1[2][1] = {2, 8};
    notesUndo1[4][2] = {7, 3, 1};

    // redo[0]: state after the move that was undone — (0,4)=5 also entered.
    final boardRedo0 = _makeBoard9(config, {3: 4, 4: 5});
    final notesRedo0 = _emptyNotes(9);
    notesRedo0[6][3] = {6, 9};

    // Current board: givens + (0,3)=4 + (0,4)=5 + (1,0)=4.
    final currentBoard = _makeBoard9(config, {3: 4, 4: 5, 9: 4});
    final currentNotes = _emptyNotes(9);
    currentNotes[1][1] = {2, 5, 8};
    currentNotes[3][2] = {4, 6};
    currentNotes[6][4] = {1, 7, 8};
    currentNotes[8][3] = {3, 9};

    // Build PersistedGameState ──────────────────────────────────────────────

    final state = PersistedGameState(
      gridSize: 9,
      board: _flatBoard(currentBoard, 9),
      solution: List.of(_sol9),
      given: List.of(_given9),
      notes: List.generate(
          9,
          (r) =>
              List.generate(9, (c) => currentNotes[r][c].toList()..sort())),
      undo: [
        PersistedSnapshot.fromParts(boardUndo0, notesUndo0, 9),
        PersistedSnapshot.fromParts(boardUndo1, notesUndo1, 9),
      ],
      redo: [
        PersistedSnapshot.fromParts(boardRedo0, notesRedo0, 9),
      ],
      elapsedMs: 73561,
      mistakeCount: 2,
      mistakeLimit: 5,
      // hintCount 6 against hintBudget 4 is DELIBERATELY over-budget: rewarded
      // ads (+1 hint each) make that a legitimate state as of v5, and the round
      // trip must preserve it rather than clamp it back to the budget. Distinct
      // from hintsGranted (2) so a field mix-up can't pass.
      hintCount: 6,
      hintBudget: 4,
      hintsGranted: 2,
      gameStarted: true,
      targetDifficulty: 'medium',
      gradedDifficulty: 'easy',   // differs from target to confirm both fields round-trip independently
      paused: true,
      isReplay: true,
    );

    // Full disk round-trip ──────────────────────────────────────────────────

    final jsonStr = jsonEncode(state.toJson());
    final d = PersistedGameState.fromJson(
        jsonDecode(jsonStr) as Map<String, dynamic>);
    expect(d, isNotNull, reason: 'fromJson returned null on valid data');
    final decoded = d!;

    // Scalar fields.
    expect(decoded.gridSize, 9);
    expect(decoded.elapsedMs, 73561);
    expect(decoded.mistakeCount, 2);
    expect(decoded.mistakeLimit, 5);
    // Survives UNCLAMPED at 6 against a budget of 4 — clamping here would eat
    // hints a player earned from rewarded ads before backgrounding.
    expect(decoded.hintCount, 6,
        reason: 'over-budget hintCount must round-trip unclamped (v5)');
    expect(decoded.hintBudget, 4);
    expect(decoded.hintsGranted, 2);
    expect(decoded.gameStarted, isTrue);
    expect(decoded.targetDifficulty, 'medium');
    expect(decoded.gradedDifficulty, 'easy');
    expect(decoded.paused, isTrue);
    expect(decoded.isReplay, isTrue);

    // board, solution, given — deep list equality.
    expect(decoded.board, state.board, reason: 'board mismatch');
    expect(decoded.solution, _sol9, reason: 'solution mismatch');
    expect(decoded.given, _given9, reason: 'given mismatch');

    // notes — nested deep equality.
    expect(decoded.notes, state.notes, reason: 'notes mismatch');

    // undo stack — 2 entries, board + notes + toBoard reconstruction.
    expect(decoded.undo.length, 2, reason: 'undo stack length');

    expect(decoded.undo[0].board, _flatBoard(boardUndo0, 9),
        reason: 'undo[0] board');
    final rn0 = decoded.undo[0].toNotes(9);
    expect(_notesEqual(rn0, notesUndo0, 9), isTrue,
        reason: 'undo[0] notes mismatch');
    // Critical: exercises Board.fromList assert-guard path.
    final rb0 = decoded.undo[0].toBoard(config);
    expect(_boardsEqual(rb0, boardUndo0, 9), isTrue,
        reason: 'undo[0] toBoard mismatch');

    expect(decoded.undo[1].board, _flatBoard(boardUndo1, 9),
        reason: 'undo[1] board');
    final rn1 = decoded.undo[1].toNotes(9);
    expect(_notesEqual(rn1, notesUndo1, 9), isTrue,
        reason: 'undo[1] notes mismatch');
    final rb1 = decoded.undo[1].toBoard(config);
    expect(_boardsEqual(rb1, boardUndo1, 9), isTrue,
        reason: 'undo[1] toBoard mismatch');

    // redo stack — 1 entry.
    expect(decoded.redo.length, 1, reason: 'redo stack length');
    final rr0 = decoded.redo[0].toBoard(config);
    expect(_boardsEqual(rr0, boardRedo0, 9), isTrue,
        reason: 'redo[0] toBoard mismatch');
    final rrn0 = decoded.redo[0].toNotes(9);
    expect(_notesEqual(rrn0, notesRedo0, 9), isTrue,
        reason: 'redo[0] notes mismatch');

    // Spot-check specific cell values in reconstructed boards.
    expect(rb0.valueAt(0, 0), 1, reason: 'undo[0] given cell (0,0)');
    expect(rb0.valueAt(0, 3), 0, reason: 'undo[0] empty non-given (0,3)');
    expect(rb1.valueAt(0, 3), 4, reason: 'undo[1] user-entered (0,3)');
    expect(rr0.valueAt(0, 4), 5, reason: 'redo[0] user-entered (0,4)');

    // Spot-check notes content.
    expect(rn0[0][3], containsAll([4, 6, 8]),
        reason: 'undo[0] notes[0][3]');
    expect(rn0[2][1], containsAll([2, 8]),
        reason: 'undo[0] notes[2][1]');
    expect(rn1[4][2], containsAll([1, 3, 7]),
        reason: 'undo[1] notes[4][2]');

    // isReplay defaults to false when the key is absent from a v5 payload.
    final noReplay = Map<String, dynamic>.from(jsonDecode(jsonStr) as Map);
    noReplay.remove('isReplay');
    final dNoReplay = PersistedGameState.fromJson(noReplay);
    expect(dNoReplay, isNotNull);
    expect(dNoReplay!.isReplay, isFalse,
        reason: 'absent isReplay defaults to false');
  });

  test('6×6 PersistedSnapshot toBoard round-trip', () {
    // Arbitrary range-valid 6×6 cell data; serialization test only,
    // not a solvable puzzle.
    final cells6 = [
      1, 2, 3, 0, 5, 6, // row 0
      4, 5, 6, 1, 2, 3, // row 1
      0, 1, 2, 3, 0, 5, // row 2
      6, 0, 1, 2, 3, 4, // row 3
      2, 3, 0, 5, 6, 1, // row 4
      5, 6, 4, 0, 1, 2, // row 5
    ];
    // Guard: truncated fixture data becomes a loud failure, not a false green.
    expect(cells6.length, 36, reason: 'cells6 must be exactly 36 elements');

    final config = GridConfig.six();
    final board6 = Board.fromList(config, cells6);

    // Notes: several cells with multiple 6×6-range candidates (1–6).
    final notes6 = _emptyNotes(6);
    notes6[0][3] = {4};
    notes6[2][0] = {3, 5};
    notes6[2][4] = {4, 6};
    notes6[3][1] = {4, 5};
    notes6[4][2] = {4, 5};
    notes6[5][3] = {3, 4};

    final snap = PersistedSnapshot.fromParts(board6, notes6, 6);

    // Full JSON round-trip.
    final jsonStr = jsonEncode(snap.toJson());
    final decoded = PersistedSnapshot.fromJson(jsonDecode(jsonStr));
    expect(decoded, isNotNull, reason: '6×6 fromJson returned null');

    // Reconstruct Board via toBoard — exercises Board.fromList for 6×6 config.
    final rb = decoded!.toBoard(config);
    expect(_boardsEqual(rb, board6, 6), isTrue,
        reason: '6×6 toBoard board mismatch');

    // Notes deep equality.
    final rn = decoded.toNotes(6);
    expect(_notesEqual(rn, notes6, 6), isTrue, reason: '6×6 notes mismatch');

    // Spot-check specific cells.
    expect(rb.valueAt(0, 0), 1, reason: '6×6 (0,0)');
    expect(rb.valueAt(0, 3), 0, reason: '6×6 (0,3) empty');
    expect(rb.valueAt(1, 0), 4, reason: '6×6 (1,0)');
    expect(rn[0][3], containsAll([4]), reason: '6×6 notes[0][3]');
    expect(rn[2][0], containsAll([3, 5]), reason: '6×6 notes[2][0]');
    expect(rn[5][3], containsAll([3, 4]), reason: '6×6 notes[5][3]');
  });

  test('corrupt-input cases', () {
    // Wrong schema version.
    expect(
      PersistedGameState.fromJson({'v': 99, 'gridSize': 9}),
      isNull,
      reason: 'wrong schema version should return null',
    );

    // Old schema version (v:1) — treated as stale, discarded.
    expect(
      PersistedGameState.fromJson({'v': 1, 'gridSize': 9}),
      isNull,
      reason: 'v:1 (old schema) should return null',
    );

    // v:4 — the IMMEDIATELY-previous schema, hard-discarded rather than
    // migrated (pre-launch, no saves to lose — same stance as every prior bump).
    // Worth its own case: v:1/v:99 prove the gate rejects the far past and the
    // impossible future, but v:4 is the version a real device could actually be
    // holding across this upgrade, and nothing else here covers it.
    expect(
      PersistedGameState.fromJson({'v': 4, 'gridSize': 9}),
      isNull,
      reason: 'v:4 (previous schema) should be discarded, not migrated',
    );

    // Schema version absent.
    expect(
      PersistedGameState.fromJson({'gridSize': 9}),
      isNull,
      reason: 'absent v key should return null',
    );

    // Completely empty map.
    expect(
      PersistedGameState.fromJson({}),
      isNull,
      reason: 'empty map should return null',
    );

    // Missing required key: board absent.
    //
    // 'v' bumped 4 -> 5 with the schema: these two cases test the MISSING-KEY
    // throw, so they must carry the CURRENT version or the version gate rejects
    // them first and they stop testing what they were written for. (Same reason
    // the v2 -> v3 bump moved them; the v:1/v:99/v:4/absent-v cases above are
    // the version-rejection tests and correctly stay pinned.)
    expect(
      PersistedGameState.fromJson({
        'v': 5,
        'gridSize': 9,
        // board intentionally omitted
        'solution': List<int>.filled(81, 1),
        'given': List<int>.filled(81, 0),
        'notes': List.generate(9, (_) => List.generate(9, (_) => <int>[])),
        'undo': <dynamic>[],
        'redo': <dynamic>[],
        'elapsedMs': 1000,
        'mistakes': 0,
        'hintsRemaining': 0,
        'gameStarted': true,
        'targetDifficulty': 'easy',
        'gradedDifficulty': 'easy',
        'paused': false,
      }),
      isNull,
      reason: 'missing board key should return null',
    );

    // Missing required bool: gameStarted absent (cast to bool throws). Retargeted
    // from the old hintUsed case (that field was dropped at v4) — this preserves
    // the "missing required bool -> null" corruption guard on a bool that remains.
    expect(
      PersistedGameState.fromJson({
        'v': 5,
        'gridSize': 9,
        'board': List<int>.filled(81, 0),
        'solution': List<int>.filled(81, 1),
        'given': List<int>.filled(81, 0),
        'notes': List.generate(9, (_) => List.generate(9, (_) => <int>[])),
        'undo': <dynamic>[],
        'redo': <dynamic>[],
        'elapsedMs': 500,
        'mistakes': 0,
        'hintsRemaining': 0,
        'hintsGranted': 0,
        // gameStarted intentionally omitted
        'targetDifficulty': 'hard',
        'gradedDifficulty': 'hard',
        'paused': false,
      }),
      isNull,
      reason: 'missing gameStarted key should return null',
    );

    // Missing required key: hintsGranted absent from an otherwise-valid v5
    // payload. It is read as a REQUIRED num (not `?? 0`) precisely so a
    // malformed blob is rejected rather than silently under-reporting hintsUsed
    // — this case is what holds that decision in place.
    expect(
      PersistedGameState.fromJson({
        'v': 5,
        'gridSize': 9,
        'board': List<int>.filled(81, 0),
        'solution': List<int>.filled(81, 1),
        'given': List<int>.filled(81, 0),
        'notes': List.generate(9, (_) => List.generate(9, (_) => <int>[])),
        'undo': <dynamic>[],
        'redo': <dynamic>[],
        'elapsedMs': 500,
        'mistakes': 0,
        'hintsRemaining': 0,
        // hintsGranted intentionally omitted
        'gameStarted': true,
        'targetDifficulty': 'hard',
        'gradedDifficulty': 'hard',
        'paused': false,
      }),
      isNull,
      reason: 'missing hintsGranted key should return null (v5 required field)',
    );

    // PersistedSnapshot: non-map input.
    expect(
      PersistedSnapshot.fromJson('not a map'),
      isNull,
      reason: 'non-map input should return null',
    );

    // PersistedSnapshot: notes key absent.
    expect(
      PersistedSnapshot.fromJson({'board': List<int>.filled(81, 0)}),
      isNull,
      reason: 'PersistedSnapshot missing notes should return null',
    );
  });
}
