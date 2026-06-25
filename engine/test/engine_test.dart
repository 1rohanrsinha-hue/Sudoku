import 'package:engine/engine.dart';
import 'package:test/test.dart';

void main() {
  test('barrel exports are reachable', () {
    final config = GridConfig.classic9();
    final result = Generator().generate(config, seed: 0);
    expect(result.puzzle.config, equals(config));
    expect(DifficultyGrader().grade(result.puzzle, result.solution),
        isA<Difficulty>());
  });
}
