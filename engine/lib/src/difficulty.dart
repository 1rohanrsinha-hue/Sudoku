import 'board.dart';
import 'grid_config.dart';

enum Difficulty { beginner, easy, medium, hard, expert }

class DifficultyGrader {
  /// Grades [puzzle] by simulating human solving techniques on a working copy.
  /// Tracks the hardest technique needed and maps it to a [Difficulty] tier.
  /// Never mutates [puzzle] or [solution].
  Difficulty grade(Board puzzle, Board solution) {
    final work  = puzzle.copy();
    final cands = _initCandidates(work);

    // Technique levels used in hardest-technique tracking below.
    // 0 = none / already complete
    // 1 = naked single    4 = hidden pair
    // 2 = hidden single   5 = pointing pair
    // 3 = naked pair
    var hardest = 0;

    // Each iteration tries techniques cheapest-first; on the first success,
    // update hardest and restart from the top (always prefer the simplest
    // applicable technique before escalating).
    var progress = true;
    while (progress && !work.isComplete) {
      progress = false;
      if (_nakedSingle(work, cands))  { if (hardest < 1) hardest = 1; progress = true; continue; }
      if (_hiddenSingle(work, cands)) { if (hardest < 2) hardest = 2; progress = true; continue; }
      if (_nakedPair(work, cands))    { if (hardest < 3) hardest = 3; progress = true; continue; }
      if (_hiddenPair(work, cands))   { if (hardest < 4) hardest = 4; progress = true; continue; }
      if (_pointingPair(work, cands)) { if (hardest < 5) hardest = 5; progress = true; continue; }
    }

    return _mapToTier(puzzle.config, hardest, !work.isComplete, _clueCount(puzzle));
  }

  // ---------------------------------------------------------------------------
  // Candidate model
  // ---------------------------------------------------------------------------

  /// Builds a candidate set for every cell.
  /// Given (pre-filled) cells get an empty set; empty cells get the set of
  /// digits not already present among their peers.
  List<Set<int>> _initCandidates(Board board) {
    final cfg = board.config;
    final size = cfg.size;
    final cands = List.generate(cfg.totalCells, (_) => <int>{});
    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        if (!board.isEmpty(r, c)) continue;
        final used = <int>{};
        for (final (pr, pc) in board.peersOf(r, c)) {
          final v = board.valueAt(pr, pc);
          if (v != 0) used.add(v);
        }
        cands[r * size + c] = Set.of(cfg.digits)..removeAll(used);
      }
    }
    return cands;
  }

  /// Places [v] at (row, col) on [board] and propagates the elimination to
  /// every peer's candidate set.
  void _place(Board board, List<Set<int>> cands, int row, int col, int v) {
    final size = board.config.size;
    board.setValue(row, col, v);
    cands[row * size + col] = {};
    for (final (pr, pc) in board.peersOf(row, col)) {
      cands[pr * size + pc].remove(v);
    }
  }

  // ---------------------------------------------------------------------------
  // Technique: naked single
  // ---------------------------------------------------------------------------

  /// Finds the first empty cell with exactly one candidate, places it, and
  /// returns true. Returns false if no naked single exists.
  /// Caller must loop until false to exhaust all naked singles.
  bool _nakedSingle(Board board, List<Set<int>> cands) {
    final size = board.config.size;
    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        final s = cands[r * size + c];
        if (s.length == 1) {
          _place(board, cands, r, c, s.first);
          return true;
        }
      }
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Technique: hidden single
  // ---------------------------------------------------------------------------

  /// Finds the first digit that appears in exactly one cell's candidate set
  /// within any row, column, or box; places it and returns true.
  /// Returns false if no hidden single exists anywhere.
  /// Caller must loop until false to exhaust all hidden singles.
  bool _hiddenSingle(Board board, List<Set<int>> cands) {
    final cfg = board.config;
    final size = cfg.size;

    // Rows
    for (var r = 0; r < size; r++) {
      for (final v in cfg.digits) {
        var count = 0;
        var lastC = -1;
        for (var c = 0; c < size; c++) {
          if (cands[r * size + c].contains(v)) {
            count++;
            lastC = c;
          }
        }
        if (count == 1) {
          _place(board, cands, r, lastC, v);
          return true;
        }
      }
    }

    // Columns
    for (var c = 0; c < size; c++) {
      for (final v in cfg.digits) {
        var count = 0;
        var lastR = -1;
        for (var r = 0; r < size; r++) {
          if (cands[r * size + c].contains(v)) {
            count++;
            lastR = r;
          }
        }
        if (count == 1) {
          _place(board, cands, lastR, c, v);
          return true;
        }
      }
    }

    // Boxes — iterate by box origin using GridConfig geometry
    final boxRows = cfg.boxRows;
    final boxCols = cfg.boxCols;
    final numBoxRows = size ~/ boxRows;
    final numBoxCols = size ~/ boxCols;
    for (var br = 0; br < numBoxRows; br++) {
      for (var bc = 0; bc < numBoxCols; bc++) {
        for (final v in cfg.digits) {
          var count = 0;
          var lastR = -1;
          var lastC = -1;
          for (var dr = 0; dr < boxRows; dr++) {
            for (var dc = 0; dc < boxCols; dc++) {
              final r = br * boxRows + dr;
              final c = bc * boxCols + dc;
              if (cands[r * size + c].contains(v)) {
                count++;
                lastR = r;
                lastC = c;
              }
            }
          }
          if (count == 1) {
            _place(board, cands, lastR, lastC, v);
            return true;
          }
        }
      }
    }

    return false;
  }

  // ---------------------------------------------------------------------------
  // Technique: naked pair
  // ---------------------------------------------------------------------------

  /// Within any unit (row, column, or box), if two cells share the same
  /// 2-element candidate set, eliminates those two digits from every other
  /// cell in that unit. Finds the first productive instance, applies it, and
  /// returns true. Returns false if no naked pair yields any elimination.
  bool _nakedPair(Board board, List<Set<int>> cands) {
    final cfg = board.config;
    final size = cfg.size;

    bool checkUnit(List<(int, int)> unit) {
      final twos = <(int, int)>[];
      for (final (r, c) in unit) {
        if (cands[r * size + c].length == 2) twos.add((r, c));
      }
      for (var i = 0; i < twos.length; i++) {
        for (var j = i + 1; j < twos.length; j++) {
          final (r1, c1) = twos[i];
          final (r2, c2) = twos[j];
          final s1 = cands[r1 * size + c1];
          final s2 = cands[r2 * size + c2];
          if (!s1.containsAll(s2)) continue;
          var eliminated = false;
          for (final (r, c) in unit) {
            if (r == r1 && c == c1) continue;
            if (r == r2 && c == c2) continue;
            for (final v in s1) {
              if (cands[r * size + c].remove(v)) eliminated = true;
            }
          }
          if (eliminated) return true;
        }
      }
      return false;
    }

    for (var r = 0; r < size; r++) {
      if (checkUnit([for (var c = 0; c < size; c++) (r, c)])) return true;
    }
    for (var c = 0; c < size; c++) {
      if (checkUnit([for (var r = 0; r < size; r++) (r, c)])) return true;
    }
    final boxRows = cfg.boxRows;
    final boxCols = cfg.boxCols;
    for (var br = 0; br < size ~/ boxRows; br++) {
      for (var bc = 0; bc < size ~/ boxCols; bc++) {
        if (checkUnit([
          for (var dr = 0; dr < boxRows; dr++)
            for (var dc = 0; dc < boxCols; dc++)
              (br * boxRows + dr, bc * boxCols + dc),
        ])) { return true; }
      }
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Technique: hidden pair
  // ---------------------------------------------------------------------------

  /// Within any unit, if two digits appear as candidates in exactly the same
  /// two cells (and nowhere else in that unit), removes all other candidates
  /// from those two cells. Finds the first productive instance and returns true.
  /// Returns false if no hidden pair yields any elimination.
  bool _hiddenPair(Board board, List<Set<int>> cands) {
    final cfg = board.config;
    final size = cfg.size;
    final digits = cfg.digits;

    bool checkUnit(List<(int, int)> unit) {
      for (var i = 0; i < digits.length; i++) {
        for (var j = i + 1; j < digits.length; j++) {
          final v1 = digits[i];
          final v2 = digits[j];
          // Collect which unit cells contain v1 and v2 respectively.
          // Both lists are built with the same iteration order, so same two
          // cells → same order → element-wise equality check is valid.
          final withV1 = <(int, int)>[];
          final withV2 = <(int, int)>[];
          for (final (r, c) in unit) {
            final s = cands[r * size + c];
            if (s.contains(v1)) withV1.add((r, c));
            if (s.contains(v2)) withV2.add((r, c));
          }
          if (withV1.length != 2 || withV2.length != 2) continue;
          if (withV1[0] != withV2[0] || withV1[1] != withV2[1]) continue;
          // Found a hidden pair: strip everything except v1/v2 from those cells.
          var eliminated = false;
          for (final (r, c) in withV1) {
            final s = cands[r * size + c];
            final before = s.length;
            s.retainAll({v1, v2});
            if (s.length < before) eliminated = true;
          }
          if (eliminated) return true;
        }
      }
      return false;
    }

    for (var r = 0; r < size; r++) {
      if (checkUnit([for (var c = 0; c < size; c++) (r, c)])) return true;
    }
    for (var c = 0; c < size; c++) {
      if (checkUnit([for (var r = 0; r < size; r++) (r, c)])) return true;
    }
    final boxRows = cfg.boxRows;
    final boxCols = cfg.boxCols;
    for (var br = 0; br < size ~/ boxRows; br++) {
      for (var bc = 0; bc < size ~/ boxCols; bc++) {
        if (checkUnit([
          for (var dr = 0; dr < boxRows; dr++)
            for (var dc = 0; dc < boxCols; dc++)
              (br * boxRows + dr, bc * boxCols + dc),
        ])) { return true; }
      }
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Technique: pointing pair / box-line reduction
  // ---------------------------------------------------------------------------

  /// Within each box, if all candidates for a digit lie in a single row (or
  /// column), eliminates that digit from the rest of that row (or column)
  /// outside the box. Finds the first productive instance and returns true.
  /// Returns false if no pointing pair yields any elimination.
  bool _pointingPair(Board board, List<Set<int>> cands) {
    final cfg = board.config;
    final size = cfg.size;
    final boxRows = cfg.boxRows;
    final boxCols = cfg.boxCols;

    for (var br = 0; br < size ~/ boxRows; br++) {
      for (var bc = 0; bc < size ~/ boxCols; bc++) {
        for (final v in cfg.digits) {
          // Collect box cells that still carry v as a candidate.
          final cells = <(int, int)>[];
          for (var dr = 0; dr < boxRows; dr++) {
            for (var dc = 0; dc < boxCols; dc++) {
              final r = br * boxRows + dr;
              final c = bc * boxCols + dc;
              if (cands[r * size + c].contains(v)) cells.add((r, c));
            }
          }
          if (cells.length < 2) continue;

          // All in same row?
          final row = cells.first.$1;
          if (cells.every((cell) => cell.$1 == row)) {
            var eliminated = false;
            for (var c = 0; c < size; c++) {
              if (c ~/ boxCols == bc) continue; // inside this box — skip
              if (cands[row * size + c].remove(v)) eliminated = true;
            }
            if (eliminated) return true;
          }

          // All in same column?
          final col = cells.first.$2;
          if (cells.every((cell) => cell.$2 == col)) {
            var eliminated = false;
            for (var r = 0; r < size; r++) {
              if (r ~/ boxRows == br) continue; // inside this box — skip
              if (cands[r * size + col].remove(v)) eliminated = true;
            }
            if (eliminated) return true;
          }
        }
      }
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Tier mapping
  // ---------------------------------------------------------------------------
  //
  // Hardest technique required          │ 9×9      │ 6×6
  // ────────────────────────────────────┼──────────┼──────────
  // None needed / naked single only     │ Beginner │ Beginner
  // Hidden single                       │ Easy     │ Easy
  // Naked pair or hidden pair           │ Medium   │ Medium
  // Pointing pair (box-line reduction)  │ Hard     │ Hard
  // Stalled (needs harder logic):       │          │
  //   clues > 25                        │ Hard     │ Hard
  //   clues ≤ 25                        │ Expert   │ Hard  ← 6×6 never Expert
  //
  // TODO(post-launch): replace the stalled-proxy clue-count split with real
  // advanced-technique detection (X-Wing, Swordfish, XY-Wing, etc.) so the
  // Hard/Expert boundary reflects genuine logical difficulty rather than a
  // clue-count heuristic.

  Difficulty _mapToTier(GridConfig cfg, int hardest, bool stalled, int clues) {
    if (stalled) {
      // TODO(post-launch): proxy — swap for real technique detection.
      if (cfg.size != 6 && clues <= 25) return Difficulty.expert;
      return Difficulty.hard;
    }
    return switch (hardest) {
      0 || 1 => Difficulty.beginner, // puzzle needed no technique, or only naked singles
      2      => Difficulty.easy,
      3 || 4 => Difficulty.medium,
      5      => Difficulty.hard,
      _      => Difficulty.hard,     // unreachable: hardest is always 0–5
    };
  }

  int _clueCount(Board board) {
    var count = 0;
    for (var r = 0; r < board.config.size; r++) {
      for (var c = 0; c < board.config.size; c++) {
        if (!board.isEmpty(r, c)) count++;
      }
    }
    return count;
  }
}
