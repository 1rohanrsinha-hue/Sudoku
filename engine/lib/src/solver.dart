import 'board.dart';

class Solver {
  /// Fills [board] in-place with a solution using backtracking + MRV heuristic.
  /// Returns true if a solution was found (board is filled); false if none exists
  /// (board is restored to its original state).
  bool solve(Board board) {
    if (!_isLegal(board)) return false;
    final cell = _mostConstrained(board);
    if (cell == null) return board.isSolved;
    final (row, col) = cell;
    for (final v in board.config.digits) {
      if (board.isValidPlacement(row, col, v)) {
        board.setValue(row, col, v);
        if (solve(board)) return true;
        board.setValue(row, col, 0);
      }
    }
    return false;
  }

  /// Counts distinct solutions of [board], stopping the instant [limit] is
  /// reached. Use limit=2 for uniqueness checking: returns 0 (unsolvable),
  /// 1 (unique), or ≥limit (multiple). Does not mutate [board].
  int countSolutions(Board board, {int limit = 2}) {
    if (!_isLegal(board)) return 0;
    _solutions = 0;
    _solutionLimit = limit;
    _count(board.copy());
    return _solutions;
  }

  // Shared abort state for countSolutions; checked at every recursive entry so
  // the search stops globally the moment _solutionLimit is reached.
  var _solutions = 0;
  var _solutionLimit = 0;

  void _count(Board board) {
    if (_solutions >= _solutionLimit) return;
    final cell = _mostConstrained(board);
    if (cell == null) {
      if (board.isSolved) _solutions++;
      return;
    }
    final (row, col) = cell;
    for (final v in board.config.digits) {
      if (_solutions >= _solutionLimit) return;
      if (board.isValidPlacement(row, col, v)) {
        board.setValue(row, col, v);
        _count(board);
        board.setValue(row, col, 0);
      }
    }
  }

  // Returns false if any filled cell's value already appears in one of its peers.
  bool _isLegal(Board board) {
    final size = board.config.size;
    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        if (board.isEmpty(r, c)) continue;
        final v = board.valueAt(r, c);
        for (final (pr, pc) in board.peersOf(r, c)) {
          if (board.valueAt(pr, pc) == v) return false;
        }
      }
    }
    return true;
  }

  /// Returns the empty cell with the fewest valid candidates (MRV heuristic).
  /// Returns null if no empty cells remain.
  /// Breaks early on count ≤ 1: 0 means a dead-end (the caller's digit loop
  /// will find nothing), 1 means a naked single (no better choice exists).
  (int, int)? _mostConstrained(Board board) {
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
}
