import 'dart:math';

import 'board.dart';
import 'difficulty.dart';
import 'generator.dart';
import 'grid_config.dart';

/// Result of a difficulty-targeted generation attempt.
class DifficultyResult {
  final Board puzzle;
  final Board solution;
  final Difficulty actualGrade;

  /// Number of generation attempts made (1-indexed). Always 1 for 6×6, which
  /// has no grade-match loop.
  final int attempts;

  /// True iff the grade-match loop exhausted its attempt cap (see
  /// [PuzzleService.generateForDifficulty]) without hitting the target
  /// difficulty exactly, and served the closest bestSoFar candidate instead.
  /// Always false for 6×6.
  final bool fellBack;

  DifficultyResult(
    this.puzzle,
    this.solution,
    this.actualGrade,
    this.attempts,
    this.fellBack,
  );
}

/// Difficulty-targeted puzzle generation, shared by the app and diagnostic
/// tooling. Wraps [Generator] + [DifficultyGrader] with the retry/fallback
/// policy used to hit a requested [Difficulty] tier.
class PuzzleService {
  static const maxAttempts = 50;
  static const mediumMaxAttempts = 25; // Medium's ~18% yield ceiling means grinding to 50 just delays an inevitable easy-side fallback

  int _defaultMaxAttemptsFor(Difficulty target) =>
      target == Difficulty.medium ? mediumMaxAttempts : maxAttempts;

  /// Per-attempt clue-count hint for the generator, swept every 10 attempts.
  /// 9×9 hard/expert have no hint (generator minimizes as far as uniqueness
  /// allows); 6×6 uses fixed clue-density band tops (see engine README /
  /// CLAUDE.md "Known deviations" — the technique grader only ever yields
  /// Beginner on 6×6, so 6×6 never runs the grade-match loop).
  int? targetCluesFor(GridConfig config, Difficulty d, int attempt) {
    final step = attempt ~/ 10; // 0 for attempts 0–9, 1 for 10–19, …
    if (config.size == 9) {
      return switch (d) {
        Difficulty.beginner => 50,
        Difficulty.easy => 40 - step * 2, // 40→38→36→34→32
        Difficulty.medium => (24 + step).clamp(24, 26), // 24→25→26; both directions probed (see probeMediumYield) — 24-front-load won on fallback (6% vs 12% for 26-front-load), tail was ~unchanged either way (structural, not sweep-fixable)
        Difficulty.hard => 30 - step * 2, // 30→28→26→24 per 10-attempt step
        Difficulty.expert => null,
      };
    } else {
      // 6×6: fixed band tops — technique grader yields only Beginner on 6×6
      // (220-puzzle probe: easy=2, medium=0); difficulty assigned from requested tier.
      return switch (d) {
        Difficulty.beginner => 20, // band 18–20
        Difficulty.easy => 17, // band 15–17
        Difficulty.medium => 14, // band 13–14
        Difficulty.hard => 12, // band 11–12
        _ => 12,
      };
    }
  }

  /// Generates a puzzle targeting [target] difficulty on [config].
  ///
  /// 9×9 runs a grade-match loop (up to [maxAttempts], or a per-tier default
  /// via [_defaultMaxAttemptsFor] when omitted): each attempt grades the
  /// generated puzzle and returns immediately on an exact match; on
  /// exhaustion, serves the closest-graded attempt seen (ties broken toward
  /// the easier side).
  ///
  /// 6×6 is a single-pass, fixed clue-density generation — the technique
  /// grader only ever yields Beginner on 6×6, so grading would be
  /// meaningless; [target] is served directly as [DifficultyResult.actualGrade].
  DifficultyResult generateForDifficulty(
    GridConfig config,
    Difficulty target, {
    required Random rng,
    int? maxAttempts,
  }) {
    if (config.size != 9) {
      final result = Generator().generate(
        config,
        targetClues: targetCluesFor(config, target, 0),
        seed: rng.nextInt(0xFFFFFF),
      );
      return DifficultyResult(result.puzzle, result.solution, target, 1, false);
    }

    final cap = maxAttempts ?? _defaultMaxAttemptsFor(target);
    GeneratedPuzzle? bestSoFar;
    Difficulty? bestGraded;
    int bestDistance = 999;
    for (var i = 0; i < cap; i++) {
      final clueHint = targetCluesFor(config, target, i);
      final result = Generator().generate(
        config,
        targetClues: clueHint,
        seed: rng.nextInt(0xFFFFFF),
      );
      final graded = DifficultyGrader().grade(result.puzzle, result.solution);
      if (graded == target) {
        return DifficultyResult(
          result.puzzle,
          result.solution,
          graded,
          i + 1,
          false,
        );
      }
      final dist = (graded.index - target.index).abs();
      if (bestSoFar == null ||
          dist < bestDistance ||
          (dist == bestDistance && graded.index < bestGraded!.index)) {
        bestSoFar = result;
        bestGraded = graded;
        bestDistance = dist;
      }
    }
    return DifficultyResult(
      bestSoFar!.puzzle,
      bestSoFar.solution,
      bestGraded!,
      cap,
      true,
    );
  }
}
