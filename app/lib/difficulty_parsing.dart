import 'package:engine/engine.dart';

Difficulty? parseDifficulty(String name) {
  try {
    return Difficulty.values.firstWhere((d) => d.name == name);
  } catch (_) {
    return null;
  }
}
