import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'persisted_game_state.dart';

class GameStateRepository {
  static const _key = 'sudoku_active_game';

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
