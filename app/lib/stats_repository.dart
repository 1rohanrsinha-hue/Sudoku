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
  final int? bestTimeSecs; // null = no completion recorded yet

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
  // Scope is a constructor argument, never read from FirebaseAuth here — this
  // class stays auth-agnostic and testable (construct it with any uid string).
  // Call sites resolve the scope via currentUserScope() in user_scope.dart.
  const StatsRepository(this.uid);

  final String uid;

  // Stable key: sudoku_stats_{uid}_{gridSize}_{difficultyName}
  // e.g. sudoku_stats_abc123_9_medium, sudoku_stats_guest_6_hard
  //
  // Stats are account-owned, so the key is namespaced by uid: two accounts on
  // one device each keep their own stats, and signing into either shows that
  // account's data. Still 100% on-device — this is key construction, not sync.
  //
  // Every read, write, and removal in this class routes through here, so no
  // path can miss the namespace. Pre-namespacing keys (sudoku_stats_9_medium)
  // are deliberately NOT migrated — pre-launch, all such data is throwaway.
  String _key(int gridSize, Difficulty d) =>
      'sudoku_stats_${uid}_${gridSize}_${d.name}';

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

  // Returns true iff this completion set a NEW best time — computed in the same
  // place that writes bestTimeSecs, so a caller's "New best!" label can never
  // disagree with whether a record was actually stored.
  //
  // EVERY completion is eligible for a best time, hinted or not. This reverses
  // the original rule (hints disqualified a solve) at Amit's request — see
  // Decisions #2 in CLAUDE.md. There is deliberately ONE best time: no separate
  // hint-free record, no asterisk, no hint flag stored beside the time.
  //
  // Note for anyone reading old data: best times recorded BEFORE this change
  // were set under the hint-free rule, and hinted solves from back then were
  // never written and cannot be recovered. The new rule applies going forward
  // only. The stored shape ({s,c,b}) is unchanged, so there is nothing to
  // migrate.
  //
  // eligibleForBestTime is the ONE exception to "every completion competes",
  // and it is not about hints: a REPLAY of a puzzle the player has already seen
  // (the game-over dialog's "Play this again") is a second run at a known board,
  // so it records the completion but must never set the record. Defaults true —
  // an ordinary first attempt is unaffected. gamesCompleted increments either
  // way; only bestTimeSecs is suppressed, and the return is then false, so a
  // caller's "New best!" label still cannot disagree with what was stored.
  Future<bool> recordGameCompleted(
      int gridSize, Difficulty d, Duration elapsed,
      {bool eligibleForBestTime = true}) async {
    final prefs = await SharedPreferences.getInstance();
    final record = await _load(prefs, gridSize, d);
    final secs = elapsed.inSeconds;
    int? newBest = record.bestTimeSecs;
    var isNewBest = false;
    if (eligibleForBestTime && (newBest == null || secs < newBest)) {
      newBest = secs;
      isNewBest = true;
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

  // Wipes every stats record for THIS instance's uid — all tiers, both grid
  // sizes, one account. Other accounts' stats on the same device are untouched.
  // Used only by account deletion: a deleted account has no owner to return to,
  // so its stats go with it. (Log out deliberately does NOT call this: the same
  // person signs back in.)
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
