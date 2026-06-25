import 'package:engine/src/generator.dart';
import 'package:engine/src/grid_config.dart';
import 'package:engine/src/solver.dart';
import 'package:test/test.dart';

// Helpers
int _clueCount(GeneratedPuzzle r) {
  final cfg = r.puzzle.config;
  var n = 0;
  for (var row = 0; row < cfg.size; row++) {
    for (var col = 0; col < cfg.size; col++) {
      if (!r.puzzle.isEmpty(row, col)) n++;
    }
  }
  return n;
}

void main() {
  // Each group computes its GeneratedPuzzle once at setup time.
  // targetClues=35 for 9×9 keeps hole-digging fast while producing a real puzzle.

  group('Generator — 9×9', () {
    final result = Generator().generate(
      GridConfig.classic9(),
      seed: 42,
      targetClues: 35,
    );

    test('puzzle has exactly one solution', () {
      expect(Solver().countSolutions(result.puzzle), 1);
    });

    test('solution is valid and complete', () {
      expect(result.solution.isSolved, isTrue);
    });

    test('givens match the solution', () {
      final cfg = GridConfig.classic9();
      for (var r = 0; r < cfg.size; r++) {
        for (var c = 0; c < cfg.size; c++) {
          if (!result.puzzle.isEmpty(r, c)) {
            expect(
              result.puzzle.valueAt(r, c),
              result.solution.valueAt(r, c),
              reason: '($r,$c)',
            );
          }
        }
      }
    });

    test('clue count is ≤ targetClues (35)', () {
      expect(_clueCount(result), lessThanOrEqualTo(35));
    });
  });

  group('Generator — 6×6', () {
    // No targetClues: 6×6 minimizes fully in well under a second.
    final result = Generator().generate(GridConfig.six(), seed: 7);

    test('puzzle has exactly one solution', () {
      expect(Solver().countSolutions(result.puzzle), 1);
    });

    test('solution is valid and complete', () {
      expect(result.solution.isSolved, isTrue);
    });

    test('givens match the solution', () {
      final cfg = GridConfig.six();
      for (var r = 0; r < cfg.size; r++) {
        for (var c = 0; c < cfg.size; c++) {
          if (!result.puzzle.isEmpty(r, c)) {
            expect(
              result.puzzle.valueAt(r, c),
              result.solution.valueAt(r, c),
              reason: '($r,$c)',
            );
          }
        }
      }
    });

    test('clue count is less than total cells (holes were dug)', () {
      expect(_clueCount(result), lessThan(GridConfig.six().totalCells));
    });
  });

  group('seed reproducibility', () {
    test('same seed → same 9×9 puzzle', () {
      final gen = Generator();
      final a = gen.generate(GridConfig.classic9(), seed: 99, targetClues: 35);
      final b = gen.generate(GridConfig.classic9(), seed: 99, targetClues: 35);
      final cfg = GridConfig.classic9();
      for (var r = 0; r < cfg.size; r++) {
        for (var c = 0; c < cfg.size; c++) {
          expect(
            a.puzzle.valueAt(r, c),
            b.puzzle.valueAt(r, c),
            reason: '($r,$c)',
          );
        }
      }
    });

    test('same seed → same 6×6 puzzle', () {
      final gen = Generator();
      final a = gen.generate(GridConfig.six(), seed: 13);
      final b = gen.generate(GridConfig.six(), seed: 13);
      final cfg = GridConfig.six();
      for (var r = 0; r < cfg.size; r++) {
        for (var c = 0; c < cfg.size; c++) {
          expect(
            a.puzzle.valueAt(r, c),
            b.puzzle.valueAt(r, c),
            reason: '($r,$c)',
          );
        }
      }
    });

    test('different seeds produce different 9×9 solutions', () {
      final gen = Generator();
      final a = gen.generate(GridConfig.classic9(), seed: 1, targetClues: 35);
      final b = gen.generate(GridConfig.classic9(), seed: 2, targetClues: 35);
      final cfg = GridConfig.classic9();
      var differences = 0;
      for (var r = 0; r < cfg.size; r++) {
        for (var c = 0; c < cfg.size; c++) {
          if (a.solution.valueAt(r, c) != b.solution.valueAt(r, c)) {
            differences++;
          }
        }
      }
      expect(differences, greaterThan(0));
    });
  });
}
