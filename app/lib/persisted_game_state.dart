import 'package:engine/engine.dart';

// Serialized form of a single _GameSnapshot (board + notes at one undo/redo step).
class PersistedSnapshot {
  final List<int> board;              // flat row-major, length = size²
  final List<List<List<int>>> notes;  // [row][col] = sorted candidate digit list

  const PersistedSnapshot({required this.board, required this.notes});

  // Build from the in-game types used by _GameScreenState.
  static PersistedSnapshot fromParts(
      Board board, List<List<Set<int>>> notes, int size) {
    return PersistedSnapshot(
      board: List.generate(
          size * size, (i) => board.valueAt(i ~/ size, i % size)),
      notes: List.generate(
          size,
          (r) => List.generate(
              size, (c) => notes[r][c].toList()..sort())),
    );
  }

  // Reconstruct a Board using the given config.
  Board toBoard(GridConfig config) => Board.fromList(config, board);

  // Reconstruct notes sets from this snapshot.
  List<List<Set<int>>> toNotes(int size) => List.generate(
      size, (r) => List.generate(size, (c) => Set<int>.of(notes[r][c])));

  Map<String, dynamic> toJson() => {'board': board, 'notes': notes};

  static PersistedSnapshot? fromJson(dynamic raw) {
    try {
      if (raw is! Map) return null;
      final json = Map<String, dynamic>.from(raw);
      final board = (json['board'] as List)
          .map((e) => (e as num).toInt())
          .toList();
      final notesRaw = json['notes'] as List;
      final notes = notesRaw
          .map((row) => (row as List)
              .map((col) =>
                  (col as List).map((d) => (d as num).toInt()).toList())
              .toList())
          .toList();
      return PersistedSnapshot(board: board, notes: notes);
    } catch (_) {
      return null;
    }
  }
}

// Any absent or out-of-range persisted budget snaps to 3 — corruption guard for
// a valid v3 payload, NOT a migration path (pre-v3 saves are hard-discarded by
// the version gate in fromJson). Mirrors SettingsRepository._clampBudget.
int _clampBudgetField(dynamic raw) {
  final v = (raw as num?)?.toInt();
  return (v != null && v >= 3 && v <= 6) ? v : 3;
}

class PersistedGameState {
  // v5 (from v4): added hintsGranted — the count of hints earned from rewarded
  // ads this game. It must persist for the same reason hintCount does: a hint
  // granted before backgrounding still has to count at completion, and
  // _checkWin derives hintsUsed as (hintBudget + hintsGranted) - hintsRemaining.
  // Without it, a resumed game would report a WRONG hintsUsed to analytics — a
  // negative number once hintsRemaining exceeds hintBudget.
  // v4 (from v3): dropped the dead hintUsed flag, renamed the persisted key
  // 'hints' -> 'hintsRemaining' (Dart field hintCount unchanged), and added
  // isReplay (so a resumed replay stays ineligible for a best time).
  // v3 (from v2): added hintBudget + mistakeLimit (the game's configured
  // budgets, so a resumed game keeps the budget it STARTED with). Pre-v5 saves
  // are discarded, not migrated — see fromJson's version gate.
  static const _schemaVersion = 5;

  final int gridSize;
  final List<int> board;              // flat row-major, 0 = empty
  final List<int> solution;           // flat row-major, complete solution
  final List<int> given;              // flat 0/1 by row-major index
  final List<List<List<int>>> notes;  // [row][col] = sorted digit list
  final List<PersistedSnapshot> undo;
  final List<PersistedSnapshot> redo;
  final int elapsedMs;
  final int mistakeCount;
  final int mistakeLimit;             // the game's configured mistake limit (v3)
  // hints REMAINING (JSON key 'hintsRemaining' as of v4; Dart field name kept).
  //
  // ⚠️ DELIBERATELY UNCLAMPED on read, unlike mistakeLimit/hintBudget. A
  // rewarded ad grants +1 (ads batch 3), so this can legitimately EXCEED
  // hintBudget — 4 against a budget of 3 is a correct state, not corruption.
  // Clamping it would silently eat a granted hint on resume.
  final int hintCount;
  final int hintBudget;               // the game's configured starting hint budget (v3)
  // Hints earned from rewarded ads this game (v5). Counts UP from 0, and is
  // never spent — hintCount is what a hint spends. This exists so hintsUsed can
  // be derived accurately: (hintBudget + hintsGranted) - hintCount. Also
  // unclamped: there is no ceiling on how many ads a player may choose to watch.
  final int hintsGranted;
  final bool gameStarted;
  final String targetDifficulty;      // Difficulty.name; required for 6×6 label
  final String gradedDifficulty;      // _difficulty.name at save time; drives label + stats key on restore
  final bool paused;
  final bool isReplay;                // true = re-run of a seen board; never eligible for a best time (v4)

  const PersistedGameState({
    required this.gridSize,
    required this.board,
    required this.solution,
    required this.given,
    required this.notes,
    required this.undo,
    required this.redo,
    required this.elapsedMs,
    required this.mistakeCount,
    required this.mistakeLimit,
    required this.hintCount,
    required this.hintBudget,
    required this.hintsGranted,
    required this.gameStarted,
    required this.targetDifficulty,
    required this.gradedDifficulty,
    required this.paused,
    required this.isReplay,
  });

  Map<String, dynamic> toJson() => {
        'v': _schemaVersion,
        'gridSize': gridSize,
        'board': board,
        'solution': solution,
        'given': given,
        'notes': notes,
        'undo': undo.map((s) => s.toJson()).toList(),
        'redo': redo.map((s) => s.toJson()).toList(),
        'elapsedMs': elapsedMs,
        'mistakes': mistakeCount,
        'mistakeLimit': mistakeLimit,
        'hintsRemaining': hintCount,
        'hintBudget': hintBudget,
        'hintsGranted': hintsGranted,
        'gameStarted': gameStarted,
        'targetDifficulty': targetDifficulty,
        'gradedDifficulty': gradedDifficulty,
        'paused': paused,
        'isReplay': isReplay,
      };

  static PersistedGameState? fromJson(Map<String, dynamic> json) {
    try {
      if ((json['v'] as num?)?.toInt() != _schemaVersion) return null;

      final gridSize = (json['gridSize'] as num).toInt();
      final board = (json['board'] as List)
          .map((e) => (e as num).toInt())
          .toList();
      final solution = (json['solution'] as List)
          .map((e) => (e as num).toInt())
          .toList();
      final given = (json['given'] as List)
          .map((e) => (e as num).toInt())
          .toList();

      final notesRaw = json['notes'] as List;
      final notes = notesRaw
          .map((row) => (row as List)
              .map((col) =>
                  (col as List).map((d) => (d as num).toInt()).toList())
              .toList())
          .toList();

      final undoRaw = json['undo'] as List;
      final undo = undoRaw
          .map(PersistedSnapshot.fromJson)
          .whereType<PersistedSnapshot>()
          .toList();

      final redoRaw = json['redo'] as List;
      final redo = redoRaw
          .map(PersistedSnapshot.fromJson)
          .whereType<PersistedSnapshot>()
          .toList();

      return PersistedGameState(
        gridSize: gridSize,
        board: board,
        solution: solution,
        given: given,
        notes: notes,
        undo: undo,
        redo: redo,
        elapsedMs: (json['elapsedMs'] as num).toInt(),
        mistakeCount: (json['mistakes'] as num).toInt(),
        mistakeLimit: _clampBudgetField(json['mistakeLimit']),
        hintCount: (json['hintsRemaining'] as num).toInt(),
        hintBudget: _clampBudgetField(json['hintBudget']),
        // Required in a valid v5 payload — a missing key throws and the whole
        // save is discarded, same as every other required field here. NOT
        // defaulted with ?? 0: that would silently under-report hintsUsed on a
        // malformed blob rather than rejecting it.
        hintsGranted: (json['hintsGranted'] as num).toInt(),
        gameStarted: json['gameStarted'] as bool,
        targetDifficulty: json['targetDifficulty'] as String,
        gradedDifficulty: json['gradedDifficulty'] as String,
        paused: json['paused'] as bool,
        isReplay: (json['isReplay'] as bool?) ?? false,
      );
    } catch (_) {
      return null;
    }
  }
}
