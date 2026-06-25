import 'package:engine/src/board.dart';
import 'package:engine/src/difficulty.dart';
import 'package:engine/src/generator.dart';
import 'package:engine/src/grid_config.dart';
import 'package:test/test.dart';

// Verified complete grids used to construct fixtures.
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

const _solved6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 3, 1, 5, 6, 4,
  5, 6, 4, 2, 3, 1,
  3, 4, 5, 6, 1, 2,
  6, 1, 2, 3, 4, 5,
];

void main() {
  final cfg9 = GridConfig.classic9();
  final cfg6 = GridConfig.six();
  final grader = DifficultyGrader();

  // ---------------------------------------------------------------------------
  // No-throw, valid enum, determinism — tested on seeded generated puzzles.
  // ---------------------------------------------------------------------------

  group('grade — generated 9×9 puzzles', () {
    for (final seed in [1, 42, 99]) {
      // Generate once per seed; tests close over the result.
      final r = Generator().generate(cfg9, seed: seed, targetClues: 35);

      test('seed=$seed does not throw', () {
        expect(() => grader.grade(r.puzzle, r.solution), returnsNormally);
      });

      test('seed=$seed returns a valid Difficulty', () {
        expect(Difficulty.values, contains(grader.grade(r.puzzle, r.solution)));
      });

      test('seed=$seed is deterministic', () {
        expect(
          grader.grade(r.puzzle, r.solution),
          equals(grader.grade(r.puzzle, r.solution)),
        );
      });
    }
  });

  group('grade — generated 6×6 puzzles', () {
    for (final seed in [1, 7, 13]) {
      final r = Generator().generate(cfg6, seed: seed);

      test('seed=$seed does not throw', () {
        expect(() => grader.grade(r.puzzle, r.solution), returnsNormally);
      });

      test('seed=$seed returns a valid Difficulty', () {
        expect(Difficulty.values, contains(grader.grade(r.puzzle, r.solution)));
      });

      test('seed=$seed is deterministic', () {
        expect(
          grader.grade(r.puzzle, r.solution),
          equals(grader.grade(r.puzzle, r.solution)),
        );
      });

      test('seed=$seed never returns Expert (6×6 spec cap)', () {
        expect(grader.grade(r.puzzle, r.solution), isNot(Difficulty.expert));
      });
    }
  });

  // ---------------------------------------------------------------------------
  // Verified Beginner fixtures.
  //
  // A puzzle is provably naked-singles-only when every removed cell is the
  // unique missing digit in its row, column, AND box simultaneously.  The
  // removed cells below are in distinct rows, columns, and boxes so they are
  // fully independent: solving one does not change the candidate set of any
  // other.
  //
  // Verification for the 9×9 fixture (cells removed: (0,2)=4, (4,5)=3, (8,8)=9):
  //   (0,2): row 0 missing only 4 | col 2 missing only 4 | box(0,0) missing only 4
  //   (4,5): row 4 missing only 3 | col 5 missing only 3 | box(1,1) missing only 3
  //   (8,8): row 8 missing only 9 | col 8 missing only 9 | box(2,2) missing only 9
  //
  // Verification for the 6×6 fixture (cells removed: (0,1)=2, (3,4)=3):
  //   (0,1): row 0 missing only 2 | col 1 missing only 2 | box(0,0) missing only 2
  //   (3,4): row 3 missing only 3 | col 4 missing only 3 | box(1,1) missing only 3
  // ---------------------------------------------------------------------------

  group('grade — verified Beginner fixtures', () {
    test('9×9 fully solved board (0 empty cells) → Beginner', () {
      final b = Board.fromList(cfg9, List.of(_solved9));
      expect(grader.grade(b, b), Difficulty.beginner);
    });

    test('6×6 fully solved board (0 empty cells) → Beginner', () {
      final b = Board.fromList(cfg6, List.of(_solved6));
      expect(grader.grade(b, b), Difficulty.beginner);
    });

    test('9×9 with 3 forced naked singles → Beginner', () {
      final cells = List.of(_solved9)
        ..[0 * 9 + 2] = 0 // (0,2) = 4
        ..[4 * 9 + 5] = 0 // (4,5) = 3
        ..[8 * 9 + 8] = 0; // (8,8) = 9
      expect(
        grader.grade(
          Board.fromList(cfg9, cells),
          Board.fromList(cfg9, List.of(_solved9)),
        ),
        Difficulty.beginner,
      );
    });

    test('6×6 with 2 forced naked singles → Beginner', () {
      final cells = List.of(_solved6)
        ..[0 * 6 + 1] = 0 // (0,1) = 2
        ..[3 * 6 + 4] = 0; // (3,4) = 3
      expect(
        grader.grade(
          Board.fromList(cfg6, cells),
          Board.fromList(cfg6, List.of(_solved6)),
        ),
        Difficulty.beginner,
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Monotonicity sanity check.
  //
  // A sparser puzzle (fewer clues, harder) should grade >= a denser one.
  // We compare Difficulty.index values — higher index = harder tier.
  //
  // The dense fixture is the verified Beginner (Difficulty.index == 0), so this
  // confirms the sparse puzzle grades no easier than Beginner and that the
  // grader's output respects the ordering on this pair.
  // ---------------------------------------------------------------------------

  group('grade — monotonicity (sparser ≥ denser)', () {
    test('9×9: minimised (seed=42, ≤25 clues) ≥ near-complete (3 empty cells)', () {
      final denseCells = List.of(_solved9)
        ..[0 * 9 + 2] = 0
        ..[4 * 9 + 5] = 0
        ..[8 * 9 + 8] = 0;
      final denseGrade = grader.grade(
        Board.fromList(cfg9, denseCells),
        Board.fromList(cfg9, List.of(_solved9)),
      );

      final sparse = Generator().generate(cfg9, seed: 42, targetClues: 25);
      final sparseGrade = grader.grade(sparse.puzzle, sparse.solution);

      expect(sparseGrade.index, greaterThanOrEqualTo(denseGrade.index));
    });

    test('6×6: minimised (seed=7) ≥ near-complete (2 empty cells)', () {
      final denseCells = List.of(_solved6)
        ..[0 * 6 + 1] = 0
        ..[3 * 6 + 4] = 0;
      final denseGrade = grader.grade(
        Board.fromList(cfg6, denseCells),
        Board.fromList(cfg6, List.of(_solved6)),
      );

      final sparse = Generator().generate(cfg6, seed: 7);
      final sparseGrade = grader.grade(sparse.puzzle, sparse.solution);

      expect(sparseGrade.index, greaterThanOrEqualTo(denseGrade.index));
    });
  });
}
