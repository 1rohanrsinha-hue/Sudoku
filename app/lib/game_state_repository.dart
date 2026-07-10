import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'persisted_game_state.dart';

class GameStateRepository {
  // Scope is a constructor argument, never read from FirebaseAuth here — this
  // class stays auth-agnostic and testable (construct it with any uid string).
  // Call sites resolve the scope via currentUserScope() in user_scope.dart.
  const GameStateRepository(this.uid);

  final String uid;

  // Stable key: sudoku_active_game_{uid}
  // e.g. sudoku_active_game_abc123, sudoku_active_game_guest
  //
  // The saved game is account-owned, so the key is namespaced by uid: two
  // accounts on one device each keep their own saved game, and signing into
  // either offers that account's Resume. Still 100% on-device — this is key
  // construction, not sync.
  //
  // load/save/clear all route through here, so no path can miss the namespace,
  // and a game saved under one uid is never found under another. Pre-namespacing
  // saves (the bare sudoku_active_game key) are deliberately NOT migrated —
  // pre-launch, all such data is throwaway.
  String get _key => 'sudoku_active_game_$uid';

  // Returns null when no save exists (key absent) or when the key is corrupt
  // (in which case the corrupt entry is also cleared). Does NOT clear on
  // key-absent — avoids a needless write on every cold start.
  Future<PersistedGameState?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final state = PersistedGameState.fromJson(json);
      if (state == null) await prefs.remove(_key);
      return state;
    } catch (_) {
      await prefs.remove(_key);
      return null;
    }
  }

  Future<void> save(PersistedGameState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(state.toJson()));
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
