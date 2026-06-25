import 'package:flutter/material.dart';
import 'package:engine/engine.dart';

void main() {
  runApp(const SudokuApp());
}

class SudokuApp extends StatelessWidget {
  const SudokuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PuzzleScreen(),
    );
  }
}

class PuzzleScreen extends StatelessWidget {
  const PuzzleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final config = GridConfig.classic9();
    final result = Generator().generate(config, seed: 42);
    final puzzle = result.puzzle;

    // Record which cells are givens (non-zero in the puzzle board).
    final isGiven = List.generate(
      config.size,
      (r) => List.generate(
        config.size,
        (c) => !puzzle.isEmpty(r, c),
      ),
    );

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: AspectRatio(
              aspectRatio: 1,
              child: SudokuGrid(
                config: config,
                puzzle: puzzle,
                isGiven: isGiven,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SudokuGrid extends StatelessWidget {
  const SudokuGrid({
    super.key,
    required this.config,
    required this.puzzle,
    required this.isGiven,
  });

  final GridConfig config;
  final Board puzzle;
  final List<List<bool>> isGiven;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GridPainter(config: config, puzzle: puzzle, isGiven: isGiven),
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.config,
    required this.puzzle,
    required this.isGiven,
  });

  final GridConfig config;
  final Board puzzle;
  final List<List<bool>> isGiven;

  static const _thin = 1.0;
  static const _thick = 3.0;
  static const _outer = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    final n = config.size;
    final cellSize = size.width / n;

    final thinPaint = Paint()
      ..color = Colors.grey.shade400
      ..strokeWidth = _thin
      ..style = PaintingStyle.stroke;

    final thickPaint = Paint()
      ..color = Colors.black
      ..strokeWidth = _thick
      ..style = PaintingStyle.stroke;

    final outerPaint = Paint()
      ..color = Colors.black
      ..strokeWidth = _outer
      ..style = PaintingStyle.stroke;

    // Draw vertical lines.
    for (var col = 0; col <= n; col++) {
      final x = col * cellSize;
      final paint = _lineWeight(col, n, config.boxCols, thinPaint, thickPaint);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }

    // Draw horizontal lines.
    for (var row = 0; row <= n; row++) {
      final y = row * cellSize;
      final paint = _lineWeight(row, n, config.boxRows, thinPaint, thickPaint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }

    // Draw outer border on top to keep it crisp.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      outerPaint,
    );

    // Draw digits.
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        final v = puzzle.valueAt(r, c);
        if (v == 0) continue;

        final given = isGiven[r][c];
        final textStyle = TextStyle(
          fontSize: cellSize * 0.55,
          fontWeight: given ? FontWeight.w700 : FontWeight.w400,
          color: given ? Colors.black : Colors.blue.shade700,
        );

        final tp = TextPainter(
          text: TextSpan(text: '$v', style: textStyle),
          textDirection: TextDirection.ltr,
        )..layout();

        final offset = Offset(
          c * cellSize + (cellSize - tp.width) / 2,
          r * cellSize + (cellSize - tp.height) / 2,
        );
        tp.paint(canvas, offset);
      }
    }
  }

  // Returns the heavy paint on box boundaries, thin otherwise.
  // idx == 0 or idx == n → outer border handled separately.
  Paint _lineWeight(int idx, int n, int boxDim, Paint thin, Paint thick) {
    if (idx == 0 || idx == n) return thick;
    if (idx % boxDim == 0) return thick;
    return thin;
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}
