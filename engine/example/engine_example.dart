import 'package:engine/engine.dart';

void main() {
  final config = GridConfig.classic9();
  final result = Generator().generate(config, seed: 42);
  final difficulty = DifficultyGrader().grade(result.puzzle, result.solution);
  print('Generated 9×9 puzzle — difficulty: $difficulty');
}
