import 'dart:convert';
import 'dart:math';

import 'package:engine/engine.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:shared_preferences/shared_preferences.dart';

import 'difficulty_parsing.dart';

// A single banked puzzle. Serialized form matches PersistedGameState's flat
// row-major array idiom (see persisted_game_state.dart) — no new convention.
class PoolEntry {
  final List<int> puzzle;         // flat row-major
  final List<int> solution;       // flat row-major
  final String gradedDifficulty;  // Difficulty.name at generation time

  const PoolEntry({
    required this.puzzle,
    required this.solution,
    required this.gradedDifficulty,
  });

  // Typed accessor for gradedDifficulty, routed through the single shared
  // parser rather than each call site writing its own lookup.
  Difficulty? get difficulty => parseDifficulty(gradedDifficulty);

  // Rebuilds a DifficultyResult (the shape the app's generation path already
  // produces) from this entry's flat arrays, for use with GameScreen's
  // existing `pregenerated` param — no new GameScreen entry surface needed.
  // Null on an unparseable gradedDifficulty (corrupt data that slipped past
  // fromJson's shape check but isn't a real Difficulty name) — the caller
  // treats that identically to a pool miss and falls through to generation,
  // rather than crashing Play or serving a mislabeled puzzle.
  DifficultyResult? toDifficultyResult(GridConfig config) {
    final graded = difficulty;
    if (graded == null) return null;
    // attempts/fellBack are sentinels here — a pooled puzzle ran no
    // grade-match loop, so neither field carries real diagnostic meaning;
    // don't read them as signal for a pooled result.
    return DifficultyResult(
      Board.fromList(config, puzzle),
      Board.fromList(config, solution),
      graded,
      0,
      false,
    );
  }

  Map<String, dynamic> toJson() => {
        'puzzle': puzzle,
        'solution': solution,
        'gradedDifficulty': gradedDifficulty,
      };

  static PoolEntry? fromJson(dynamic raw) {
    try {
      if (raw is! Map) return null;
      final json = Map<String, dynamic>.from(raw);
      final puzzle = (json['puzzle'] as List)
          .map((e) => (e as num).toInt())
          .toList();
      final solution = (json['solution'] as List)
          .map((e) => (e as num).toInt())
          .toList();
      final gradedDifficulty = json['gradedDifficulty'] as String;
      return PoolEntry(
        puzzle: puzzle,
        solution: solution,
        gradedDifficulty: gradedDifficulty,
      );
    } catch (_) {
      return null;
    }
  }
}

// --- background isolate ------------------------------------------------------

class _PoolGenerationRequest {
  const _PoolGenerationRequest(this.config, this.target, this.seed);
  final GridConfig config;
  final Difficulty target;
  final int seed;
}

// Top-level function required by compute() — see puzzle_loading.dart's
// _generatePuzzleIsolate for the same pattern. Deliberately a separate,
// self-contained isolate entry point rather than importing puzzle_loading.dart:
// this file must stay decoupled from the UI/loading-screen layer so it's
// inert and unreachable from the running app after this step's commit.
DifficultyResult _generatePoolEntryIsolate(_PoolGenerationRequest request) {
  return PuzzleService().generateForDifficulty(
    request.config,
    request.target,
    rng: Random(request.seed),
  );
}

// --- pool ----------------------------------------------------------------------

// Background puzzle bank for the slow 9×9 tiers (Medium/Hard/Expert — see
// CLAUDE.md's "Structural generation wall-time tail" note). Keyed generally
// on (gridSize, difficulty) even though only those three tiers are ever
// refilled in practice; take()/refill() themselves have no tier restriction
// baked in.
class PuzzlePool {
  static const _key = 'sudoku_puzzle_pool';
  static const _poolVersion = 1;

  // Target bucket size. Soft target, not an invariant — refill() gates new
  // generation on this, but a bucket can transiently sit above it (see
  // refill() below), and take() never enforces it either.
  static const depth = 2;

  static String bucketKey(int gridSize, Difficulty difficulty) =>
      '${gridSize}_${difficulty.name}';

  // The pool only ever targets the slow 9×9 tiers — Beginner/Easy (9×9) and
  // all of 6×6 are already fast on-demand, so pooling them buys nothing.
  // Single source of truth: step 2 (SelectionScreen._onPlay's read) and
  // step 3 (post-game-start refill) both gate on this exact definition.
  static bool isSlowTier(GridConfig config, Difficulty difficulty) =>
      config.size == 9 &&
      (difficulty == Difficulty.medium ||
          difficulty == Difficulty.hard ||
          difficulty == Difficulty.expert);

  // Reused across calls — mirrors the app's "one Random field, never a fresh
  // Random() per call" convention (see PuzzleService's generation-RNG fix).
  final Random _rng = Random();

  Future<Map<String, List<PoolEntry>>> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        await prefs.remove(_key);
        return {};
      }
      final json = Map<String, dynamic>.from(decoded);
      if ((json['v'] as num?)?.toInt() != _poolVersion) {
        await prefs.remove(_key);
        return {};
      }
      final bucketsRaw = json['buckets'];
      if (bucketsRaw is! Map) {
        await prefs.remove(_key);
        return {};
      }
      final buckets = <String, List<PoolEntry>>{};
      for (final entry in Map<String, dynamic>.from(bucketsRaw).entries) {
        final list = entry.value;
        if (list is! List) continue;
        buckets[entry.key] =
            list.map(PoolEntry.fromJson).whereType<PoolEntry>().toList();
      }
      return buckets;
    } catch (_) {
      await prefs.remove(_key);
      return {};
    }
  }

  Future<void> _save(Map<String, List<PoolEntry>> pool) async {
    final prefs = await SharedPreferences.getInstance();
    final json = {
      'v': _poolVersion,
      'buckets': pool.map(
        (key, entries) =>
            MapEntry(key, entries.map((e) => e.toJson()).toList()),
      ),
    };
    await prefs.setString(_key, jsonEncode(json));
  }

  // Pops one entry for (config, difficulty), persists the shrunk pool, and
  // returns it. Total: null on a missing/empty bucket or any load failure —
  // never throws.
  Future<PoolEntry?> take(GridConfig config, Difficulty difficulty) async {
    try {
      final pool = await _load();
      final key = bucketKey(config.size, difficulty);
      final bucket = pool[key];
      if (bucket == null || bucket.isEmpty) return null;
      final entry = bucket.removeAt(0);
      await _save(pool);
      return entry;
    } catch (_) {
      return null;
    }
  }

  // Generates and banks ONE puzzle. Generation is gated on the requested
  // tier's current depth (no-op, no compute() call, if already >= depth) —
  // but once a generation has actually run, its result is ALWAYS stored,
  // filed under its real graded tier (which may differ from `difficulty`;
  // see PuzzleService.generateForDifficulty's bestSoFar fallback). A
  // completed generation is expensive; dropping it to preserve an exact
  // depth cap would waste exactly the work this pool exists to bank. So
  // depth is a soft target: the actual-tier bucket can transiently land at
  // depth + 1 when `difficulty` != actualGrade, and the next take() on that
  // tier draws it back down.
  Future<void> refill(GridConfig config, Difficulty difficulty) async {
    final pool = await _load();
    final requestedKey = bucketKey(config.size, difficulty);
    if ((pool[requestedKey]?.length ?? 0) >= depth) return;

    final result = await compute(
      _generatePoolEntryIsolate,
      _PoolGenerationRequest(config, difficulty, _rng.nextInt(0xFFFFFF)),
    );

    final size = config.size;
    final entry = PoolEntry(
      puzzle: List.generate(
          size * size, (i) => result.puzzle.valueAt(i ~/ size, i % size)),
      solution: List.generate(
          size * size, (i) => result.solution.valueAt(i ~/ size, i % size)),
      gradedDifficulty: result.actualGrade.name,
    );

    final actualKey = bucketKey(config.size, result.actualGrade);
    pool.putIfAbsent(actualKey, () => []).add(entry);
    await _save(pool);
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
