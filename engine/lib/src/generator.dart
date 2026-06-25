import 'dart:math';

import 'board.dart';
import 'grid_config.dart';
import 'solver.dart';

class GeneratedPuzzle {
  final Board puzzle;
  final Board solution;
  GeneratedPuzzle(this.puzzle, this.solution);
}

class Generator {
  final _solver = Solver();

  /// Generates a puzzle with a guaranteed unique solution.
  ///
  /// Builds a random complete solution (seeded for reproducibility), then
  /// removes cells one at a time — keeping each removal only when the board
  /// still has exactly one solution — until [targetClues] is reached or no
  /// further cell can be removed without breaking uniqueness.
  ///
  /// [targetClues] is an upper bound on clues left in the puzzle; null means
  /// minimize as far as uniqueness allows.
  GeneratedPuzzle generate(
    GridConfig config, {
    int? targetClues,
    int? seed,
  }) {
    final rng = Random(seed);

    // Step 1: fill an empty board with a valid random solution.
    final solution = Board.empty(config);
    _solveRandom(solution, rng);

    // Step 2: dig holes in random order, keeping each removal iff unique.
    final puzzle = solution.copy();
    final indices = List.generate(config.totalCells, (i) => i)..shuffle(rng);
    final minClues = targetClues ?? 0;

    for (final i in indices) {
      if (_clueCount(puzzle) <= minClues) break;
      final r = i ~/ config.size;
      final c = i % config.size;
      final saved = puzzle.valueAt(r, c);
      puzzle.setValue(r, c, 0);
      if (_solver.countSolutions(puzzle, limit: 2) != 1) {
        puzzle.setValue(r, c, saved);
      }
    }

    return GeneratedPuzzle(puzzle, solution);
  }

  // Backtracking solver with MRV heuristic and shuffled digit order.
  bool _solveRandom(Board board, Random rng) {
    final cell = _mrv(board);
    if (cell == null) return board.isSolved;
    final (row, col) = cell;
    final digits = List.of(board.config.digits)..shuffle(rng);
    for (final v in digits) {
      if (board.isValidPlacement(row, col, v)) {
        board.setValue(row, col, v);
        if (_solveRandom(board, rng)) return true;
        board.setValue(row, col, 0);
      }
    }
    return false;
  }

  // Most-constrained-variable heuristic: empty cell with fewest valid digits.
  (int, int)? _mrv(Board board) {
    (int, int)? best;
    var bestCount = board.config.size + 1;
    final size = board.config.size;
    outer:
    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        if (!board.isEmpty(r, c)) continue;
        var count = 0;
        for (final v in board.config.digits) {
          if (board.isValidPlacement(r, c, v)) count++;
        }
        if (count < bestCount) {
          bestCount = count;
          best = (r, c);
          if (bestCount <= 1) break outer;
        }
      }
    }
    return best;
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
