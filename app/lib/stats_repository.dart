import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:engine/engine.dart';

class StatsRecord {
  const StatsRecord({
    required this.gamesStarted,
    required this.gamesCompleted,
    this.bestTimeSecs,
  });

  final int gamesStarted;
  final int gamesCompleted;
  final int? bestTimeSecs; // null = no hint-free completion recorded yet

  StatsRecord copyWith({
    int? gamesStarted,
    int? gamesCompleted,
    int? bestTimeSecs,
    bool clearBestTime = false,
  }) {
    return StatsRecord(
      gamesStarted: gamesStarted ?? this.gamesStarted,
      gamesCompleted: gamesCompleted ?? this.gamesCompleted,
      bestTimeSecs: clearBestTime ? null : (bestTimeSecs ?? this.bestTimeSecs),
    );
  }

  // Compact JSON keys: s=started, c=completed, b=bestTimeSecs
  factory StatsRecord.fromJson(Map<String, dynamic> json) => StatsRecord(
        gamesStarted: (json['s'] as num?)?.toInt() ?? 0,
        gamesCompleted: (json['c'] as num?)?.toInt() ?? 0,
        bestTimeSecs: (json['b'] as num?)?.toInt(),
      );

  Map<String, dynamic> toJson() => {
        's': gamesStarted,
        'c': gamesCompleted,
        if (bestTimeSecs != null) 'b': bestTimeSecs,
      };

  double? get successPercent =>
      gamesStarted > 0 ? (gamesCompleted / gamesStarted) * 100 : null;
}

class StatsRepository {
  // Stable key: sudoku_stats_{gridSize}_{difficultyName}
  // e.g. sudoku_stats_9_medium, sudoku_stats_6_hard
  static String _key(int gridSize, Difficulty d) =>
      'sudoku_stats_${gridSize}_${d.name}';

  Future<StatsRecord> _load(SharedPreferences prefs, int gridSize, Difficulty d) {
    final raw = prefs.getString(_key(gridSize, d));
    if (raw == null) return Future.value(const StatsRecord(gamesStarted: 0, gamesCompleted: 0));
    try {
      return Future.value(StatsRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>));
    } catch (_) {
      return Future.value(const StatsRecord(gamesStarted: 0, gamesCompleted: 0));
    }
  }

  Future<void> _save(SharedPreferences prefs, int gridSize, Difficulty d, StatsRecord record) =>
      prefs.setString(_key(gridSize, d), jsonEncode(record.toJson()));

  Future<void> recordGameStarted(int gridSize, Difficulty d) async {
    final prefs = await SharedPreferences.getInstance();
    final record = await _load(prefs, gridSize, d);
    await _save(prefs, gridSize, d, record.copyWith(gamesStarted: record.gamesStarted + 1));
  }

  // Returns true iff this completion set a NEW best time — computed inside the
  // same !hintUsed block that gates the bestTimeSecs write, so a caller's "New
  // best!" label can never disagree with whether a record was actually stored.
  // A hinted game returns false unconditionally, even if it was the fastest.
  Future<bool> recordGameCompleted(
      int gridSize, Difficulty d, Duration elapsed, bool hintUsed) async {
    final prefs = await SharedPreferences.getInstance();
    final record = await _load(prefs, gridSize, d);
    final secs = elapsed.inSeconds;
    int? newBest = record.bestTimeSecs;
    var isNewBest = false;
    if (!hintUsed) {
      if (newBest == null || secs < newBest) {
        newBest = secs;
        isNewBest = true;
      }
    }
    await _save(
      prefs,
      gridSize,
      d,
      record.copyWith(
        gamesCompleted: record.gamesCompleted + 1,
        bestTimeSecs: newBest,
      ),
    );
    return isNewBest;
  }

  // Returns all 9 records: 5 for 9×9 (Beginner–Expert) + 4 for 6×6 (Beginner–Hard).
  Future<Map<(int, Difficulty), StatsRecord>> getStatsForAll() async {
    final prefs = await SharedPreferences.getInstance();
    const nineByNine = [
      Difficulty.beginner,
      Difficulty.easy,
      Difficulty.medium,
      Difficulty.hard,
      Difficulty.expert,
    ];
    const sixBySix = [
      Difficulty.beginner,
      Difficulty.easy,
      Difficulty.medium,
      Difficulty.hard,
    ];
    final result = <(int, Difficulty), StatsRecord>{};
    for (final d in nineByNine) {
      result[(9, d)] = await _load(prefs, 9, d);
    }
    for (final d in sixBySix) {
      result[(6, d)] = await _load(prefs, 6, d);
    }
    return result;
  }

  // Wipes every persisted stats record. Used only by account deletion — a
  // deleted account has no owner to return to, so its stats go with it. (Log
  // out deliberately does NOT call this: the same person signs back in.)
  //
  // Iterates Difficulty.values for both grid sizes rather than the per-size
  // tier lists above: removing a key that was never written is a harmless
  // no-op, and this cannot drift if a tier is ever added to a size.
  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    for (final size in const [6, 9]) {
      for (final d in Difficulty.values) {
        await prefs.remove(_key(size, d));
      }
    }
  }
}
