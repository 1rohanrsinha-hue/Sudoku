// Diagnostic probe: measures PuzzleService.generateForDifficulty's real
// behavior per 9×9 tier (attempts-to-hit, wall-time, fallback/wrong-difficulty
// rate) to separate the two observed symptoms — slow spikes vs served-wrong-
// difficulty — and pin down whether both trace to grade-match rejection-
// sampling variance.
//
// Calls the SAME PuzzleService committed in engine/lib/src/puzzle_service.dart
// — no reimplementation of the loop here.
//
// Reproducibility note: each puzzle gets its own freshly-seeded `Random`
// (baseSeed + tierOffset + puzzleIndex), NOT the app's single unseeded
// shared `_rng`. That's intentional — we want a reproducible run so numbers
// can be compared across script edits, and it's the loop's *structural*
// behavior (attempts/cost per tier) being measured here, not production
// entropy. A fresh Random per puzzle (rather than one Random shared across
// the whole batch) keeps each puzzle's generation deterministic independent
// of how many puzzles ran before it.
//
// Run (release mode, for representative timing — see bottom of this file
// for the exact command).

import 'dart:math';

import 'package:engine/engine.dart';

const int N = 50; // puzzles per tier
const int baseSeed = 12345;

// A2 diagnostic mode: set true to run ONLY the raw clue-count -> grade yield
// sweep for Medium (probeMediumYield below) instead of the four-tier
// generateForDifficulty summary above. Bypasses PuzzleService entirely —
// calls Generator + DifficultyGrader directly per clue count, to see which
// clue counts actually yield a Medium grade before retuning the sweep.
const bool runMediumYieldOnly = false;

const int mediumYieldClueMin = 24;
const int mediumYieldClueMax = 34;
const int mediumYieldM = 20; // puzzles sampled per clue count
const int mediumYieldBaseSeed = 999000;

const List<Difficulty> _tiers = [
  Difficulty.easy,
  Difficulty.medium,
  Difficulty.hard,
  Difficulty.expert,
];

class _Sample {
  final int attempts;
  final bool fellBack;
  final Difficulty actualGrade;
  final double wallTimeMs;
  final int clueCount;

  _Sample(
    this.attempts,
    this.fellBack,
    this.actualGrade,
    this.wallTimeMs,
    this.clueCount,
  );
}

void main() {
  if (runMediumYieldOnly) {
    probeMediumYield();
    return;
  }

  final service = PuzzleService();
  final config = GridConfig.classic9();

  for (final tier in _tiers) {
    final tierOffset = tier.index * 1000000;
    final samples = <_Sample>[];

    for (var j = 0; j < N; j++) {
      final rng = Random(baseSeed + tierOffset + j);
      final sw = Stopwatch()..start();
      final result = service.generateForDifficulty(config, tier, rng: rng);
      sw.stop();

      samples.add(
        _Sample(
          result.attempts,
          result.fellBack,
          result.actualGrade,
          sw.elapsedMicroseconds / 1000.0,
          _clueCount(result.puzzle),
        ),
      );
    }

    _printTierSummary(tier, samples);
  }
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

// --- A2: clue-count -> grade yield sweep (Medium diagnostic) ---------------
//
// For each clue count in [mediumYieldClueMin, mediumYieldClueMax], generates
// mediumYieldM puzzles directly via Generator (NOT through PuzzleService's
// loop) and grades each with DifficultyGrader, tallying the resulting grade
// distribution at that clue count. Answers: which clue counts are
// Medium-rich, vs. which the current 34->26 sweep wastes attempts on because
// they mostly grade something else.
void probeMediumYield() {
  final config = GridConfig.classic9();

  print(
    '=== clue-count -> grade yield, 9x9 (M=$mediumYieldM per clue count) ===',
  );
  for (var clues = mediumYieldClueMin; clues <= mediumYieldClueMax; clues++) {
    final counts = <Difficulty, int>{for (final d in Difficulty.values) d: 0};

    for (var j = 0; j < mediumYieldM; j++) {
      final seed = mediumYieldBaseSeed + clues * 1000 + j;
      final result = Generator().generate(config, targetClues: clues, seed: seed);
      final graded = DifficultyGrader().grade(result.puzzle, result.solution);
      counts[graded] = (counts[graded] ?? 0) + 1;
    }

    final row = Difficulty.values
        .map((d) => '${d.name}=${counts[d]}')
        .join(' ');
    print('clues=$clues : $row');
  }
  print('');
}

// --- stats helpers (no dependencies) ---------------------------------------

num _min(List<num> xs) => xs.reduce((a, b) => a < b ? a : b);
num _max(List<num> xs) => xs.reduce((a, b) => a > b ? a : b);

num _percentile(List<num> sorted, double p) {
  if (sorted.length == 1) return sorted.first;
  final idx = (p * (sorted.length - 1)).round();
  return sorted[idx.clamp(0, sorted.length - 1)];
}

num _median(List<num> sorted) => _percentile(sorted, 0.5);
num _p90(List<num> sorted) => _percentile(sorted, 0.9);

String _fmt(num x) => x is double ? x.toStringAsFixed(1) : x.toString();

// --- reporting ---------------------------------------------------------------

void _printTierSummary(Difficulty tier, List<_Sample> samples) {
  final attempts = samples.map((s) => s.attempts as num).toList()..sort();
  final times = samples.map((s) => s.wallTimeMs as num).toList()..sort();
  final clues = samples.map((s) => s.clueCount as num).toList()..sort();
  final fallbackCount = samples.where((s) => s.fellBack).length;

  final gradeCounts = <Difficulty, int>{};
  for (final s in samples) {
    gradeCounts[s.actualGrade] = (gradeCounts[s.actualGrade] ?? 0) + 1;
  }
  final gradeDist = Difficulty.values
      .where((d) => gradeCounts.containsKey(d))
      .map((d) => '${d.name}=${gradeCounts[d]}')
      .join(' ');

  print('=== target: ${tier.name} (N=$N) ===');
  print(
    'attempts-to-hit : min=${_fmt(_min(attempts))} '
    'median=${_fmt(_median(attempts))} '
    'p90=${_fmt(_p90(attempts))} '
    'max=${_fmt(_max(attempts))}',
  );
  print(
    'wall-time ms    : min=${_fmt(_min(times))} '
    'median=${_fmt(_median(times))} '
    'p90=${_fmt(_p90(times))} '
    'max=${_fmt(_max(times))}',
  );
  print(
    'fallback rate   : $fallbackCount/$N '
    '(${(fallbackCount / N * 100).toStringAsFixed(1)}%) — wrong-difficulty rate',
  );
  print('served grades   : $gradeDist');
  print(
    'clue count      : min=${_fmt(_min(clues))} '
    'median=${_fmt(_median(clues))} '
    'max=${_fmt(_max(clues))}',
  );
  print('');
}
