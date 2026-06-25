import 'package:engine/src/board.dart';
import 'package:engine/src/grid_config.dart';
import 'package:engine/src/solver.dart';
import 'package:test/test.dart';

// 9×9 puzzle (Wikipedia example) and its unique solution.
const _puzzle9 = [
  5, 3, 0, 0, 7, 0, 0, 0, 0,
  6, 0, 0, 1, 9, 5, 0, 0, 0,
  0, 9, 8, 0, 0, 0, 0, 6, 0,
  8, 0, 0, 0, 6, 0, 0, 0, 3,
  4, 0, 0, 8, 0, 3, 0, 0, 1,
  7, 0, 0, 0, 2, 0, 0, 0, 6,
  0, 6, 0, 0, 0, 0, 2, 8, 0,
  0, 0, 0, 4, 1, 9, 0, 0, 5,
  0, 0, 0, 0, 8, 0, 0, 7, 9,
];

const _solved9 = [
  5, 3, 4, 6, 7, 8, 9, 1, 2,
  6, 7, 2, 1, 9, 5, 3, 4, 8,
  1, 9, 8, 3, 4, 2, 5, 6, 7,
  8, 5, 9, 7, 6, 1, 4, 2, 3,
  4, 2, 6, 8, 5, 3, 7, 9, 1,
  7, 1, 3, 9, 2, 4, 8, 5, 6,
  9, 6, 1, 5, 3, 7, 2, 8, 4,
  2, 8, 7, 4, 1, 9, 6, 3, 5,
  3, 4, 5, 2, 8, 6, 1, 7, 9,
];

// 6×6 puzzle derived from the known solution below; each missing cell
// has exactly one valid value given the constraints, so it is unique.
//
// Solution:  1 2 3 4 5 6
//            4 5 6 1 2 3
//            2 3 1 5 6 4
//            5 6 4 2 3 1
//            3 4 5 6 1 2
//            6 1 2 3 4 5
const _puzzle6 = [
  1, 0, 3, 4, 0, 6,
  4, 5, 0, 1, 2, 3,
  0, 3, 1, 5, 0, 4,
  5, 6, 4, 0, 3, 1,
  3, 0, 5, 6, 1, 0,
  6, 1, 0, 3, 4, 5,
];

const _solved6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 3, 1, 5, 6, 4,
  5, 6, 4, 2, 3, 1,
  3, 4, 5, 6, 1, 2,
  6, 1, 2, 3, 4, 5,
];

void main() {
  late Solver solver;
  setUp(() => solver = Solver());

  group('solve — 9×9', () {
    test('returns true for solvable puzzle', () {
      final b = Board.fromList(GridConfig.classic9(), _puzzle9);
      expect(solver.solve(b), isTrue);
    });

    test('fills board with the correct solution', () {
      final b = Board.fromList(GridConfig.classic9(), _puzzle9);
      solver.solve(b);
      for (var r = 0; r < 9; r++) {
        for (var c = 0; c < 9; c++) {
          expect(b.valueAt(r, c), _solved9[r * 9 + c], reason: '($r,$c)');
        }
      }
    });

    test('solved board passes isSolved', () {
      final b = Board.fromList(GridConfig.classic9(), _puzzle9);
      solver.solve(b);
      expect(b.isSolved, isTrue);
    });

    test('returns false and leaves board unchanged for contradictory board', () {
      final b = Board.empty(GridConfig.classic9());
      b.setValue(0, 0, 1);
      b.setValue(0, 1, 1); // two 1s in row 0 — no solution
      expect(solver.solve(b), isFalse);
      // pre-filled cells untouched; other cells still 0
      expect(b.valueAt(0, 0), 1);
      expect(b.valueAt(0, 1), 1);
      expect(b.valueAt(0, 2), 0);
    });
  });

  group('solve — 6×6', () {
    test('returns true and fills with correct solution', () {
      final b = Board.fromList(GridConfig.six(), _puzzle6);
      expect(solver.solve(b), isTrue);
      for (var r = 0; r < 6; r++) {
        for (var c = 0; c < 6; c++) {
          expect(b.valueAt(r, c), _solved6[r * 6 + c], reason: '($r,$c)');
        }
      }
    });

    test('solved board passes isSolved', () {
      final b = Board.fromList(GridConfig.six(), _puzzle6);
      solver.solve(b);
      expect(b.isSolved, isTrue);
    });
  });

  group('countSolutions', () {
    test('returns 1 for known-unique 9×9 puzzle', () {
      final b = Board.fromList(GridConfig.classic9(), _puzzle9);
      expect(solver.countSolutions(b), 1);
    });

    test('returns 1 for known-unique 6×6 puzzle', () {
      final b = Board.fromList(GridConfig.six(), _puzzle6);
      expect(solver.countSolutions(b), 1);
    });

    test('returns 0 for contradictory 9×9 board', () {
      final b = Board.empty(GridConfig.classic9());
      b.setValue(0, 0, 5);
      b.setValue(0, 4, 5); // two 5s in same row
      expect(solver.countSolutions(b), 0);
    });

    test('returns 0 for contradictory 6×6 board', () {
      final b = Board.empty(GridConfig.six());
      b.setValue(0, 0, 3);
      b.setValue(0, 2, 3); // two 3s in same row, same box
      expect(solver.countSolutions(b), 0);
    });

    test('returns ≥2 for empty 9×9 board (vastly underconstrained)', () {
      final b = Board.empty(GridConfig.classic9());
      expect(solver.countSolutions(b), greaterThanOrEqualTo(2));
    });

    test('returns ≥2 for empty 6×6 board', () {
      final b = Board.empty(GridConfig.six());
      expect(solver.countSolutions(b), greaterThanOrEqualTo(2));
    });

    test('does not mutate the caller board', () {
      final b = Board.fromList(GridConfig.classic9(), _puzzle9);
      // capture original state
      final snapshot = List.generate(
        9 * 9,
        (i) => b.valueAt(i ~/ 9, i % 9),
      );
      solver.countSolutions(b);
      for (var i = 0; i < 9 * 9; i++) {
        expect(b.valueAt(i ~/ 9, i % 9), snapshot[i], reason: 'cell $i');
      }
    });
  });

  group('countSolutions — limit short-circuit', () {
    test('limit=2 returns exactly 2 for empty 9×9 board', () {
      // ~6.7×10²¹ solutions exist — without short-circuiting this would
      // never complete; the test finishing proves the limit is respected.
      final count = solver.countSolutions(
        Board.empty(GridConfig.classic9()),
        limit: 2,
      );
      expect(count, 2);
    });

    test('limit=1 stops after finding the first solution', () {
      final count = solver.countSolutions(
        Board.fromList(GridConfig.classic9(), _puzzle9),
        limit: 1,
      );
      expect(count, 1);
    });

    test('limit=1 on empty board returns exactly 1', () {
      final count = solver.countSolutions(
        Board.empty(GridConfig.six()),
        limit: 1,
      );
      expect(count, 1);
    });

    test('default limit=2 on unique puzzle does not over-count', () {
      // unique puzzle: countSolutions must return exactly 1, never 2,
      // even though limit would allow up to 2
      expect(
        solver.countSolutions(Board.fromList(GridConfig.classic9(), _puzzle9)),
        1,
      );
    });
  });
}
