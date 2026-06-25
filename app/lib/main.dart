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

class PuzzleScreen extends StatefulWidget {
  const PuzzleScreen({super.key});

  @override
  State<PuzzleScreen> createState() => _PuzzleScreenState();
}

class _PuzzleScreenState extends State<PuzzleScreen> {
  late final GridConfig _config;
  late final Board _puzzle;
  late final List<List<bool>> _isGiven;
  (int, int)? _selected;

  @override
  void initState() {
    super.initState();
    _config = GridConfig.classic9();
    final result = Generator().generate(_config, seed: 42);
    _puzzle = result.puzzle;
    _isGiven = List.generate(
      _config.size,
      (r) => List.generate(_config.size, (c) => !_puzzle.isEmpty(r, c)),
    );
  }

  void _onCellTap(int row, int col) {
    setState(() {
      // Tapping the already-selected cell deselects it.
      _selected = (_selected == (row, col)) ? null : (row, col);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: AspectRatio(
              aspectRatio: 1,
              child: SudokuGrid(
                config: _config,
                puzzle: _puzzle,
                isGiven: _isGiven,
                selected: _selected,
                onCellTap: _onCellTap,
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
    required this.selected,
    required this.onCellTap,
  });

  final GridConfig config;
  final Board puzzle;
  final List<List<bool>> isGiven;
  final (int, int)? selected;
  final void Function(int row, int col) onCellTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cellSize = constraints.maxWidth / config.size;
        return GestureDetector(
          onTapDown: (details) {
            final col = (details.localPosition.dx / cellSize)
                .floor()
                .clamp(0, config.size - 1);
            final row = (details.localPosition.dy / cellSize)
                .floor()
                .clamp(0, config.size - 1);
            onCellTap(row, col);
          },
          child: CustomPaint(
            size: Size(constraints.maxWidth, constraints.maxHeight),
            painter: _GridPainter(
              config: config,
              puzzle: puzzle,
              isGiven: isGiven,
              selected: selected,
            ),
          ),
        );
      },
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.config,
    required this.puzzle,
    required this.isGiven,
    required this.selected,
  });

  final GridConfig config;
  final Board puzzle;
  final List<List<bool>> isGiven;
  final (int, int)? selected;

  static const _thin = 1.0;
  static const _thick = 3.0;

  // Highlight colours: zone (row/col/box peers), selected cell.
  static const _zoneColor = Color(0xFFD4E4FF);
  static const _selectedColor = Color(0xFF9BBFFF);

  @override
  void paint(Canvas canvas, Size size) {
    final n = config.size;
    final cellSize = size.width / n;

    // 1. Cell backgrounds — draw before lines so borders sit on top.
    if (selected != null) {
      final (selRow, selCol) = selected!;
      final selBox = config.boxIndex(selRow, selCol);

      final zonePaint = Paint()..color = _zoneColor;
      final selPaint = Paint()..color = _selectedColor;

      for (var r = 0; r < n; r++) {
        for (var c = 0; c < n; c++) {
          final isSelected = r == selRow && c == selCol;
          final inZone = r == selRow ||
              c == selCol ||
              config.boxIndex(r, c) == selBox;

          if (isSelected) {
            canvas.drawRect(_cellRect(r, c, cellSize), selPaint);
          } else if (inZone) {
            canvas.drawRect(_cellRect(r, c, cellSize), zonePaint);
          }
        }
      }
    }

    // 2. Grid lines.
    final thinPaint = Paint()
      ..color = Colors.grey.shade400
      ..strokeWidth = _thin
      ..style = PaintingStyle.stroke;

    final thickPaint = Paint()
      ..color = Colors.black
      ..strokeWidth = _thick
      ..style = PaintingStyle.stroke;

    for (var col = 0; col <= n; col++) {
      final x = col * cellSize;
      canvas.drawLine(
          Offset(x, 0), Offset(x, size.height), _lineWeight(col, n, config.boxCols, thinPaint, thickPaint));
    }

    for (var row = 0; row <= n; row++) {
      final y = row * cellSize;
      canvas.drawLine(
          Offset(0, y), Offset(size.width, y), _lineWeight(row, n, config.boxRows, thinPaint, thickPaint));
    }

    // Outer border drawn last so it's always crisp over any background.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      thickPaint,
    );

    // 3. Digits.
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

        tp.paint(
          canvas,
          Offset(
            c * cellSize + (cellSize - tp.width) / 2,
            r * cellSize + (cellSize - tp.height) / 2,
          ),
        );
      }
    }
  }

  Rect _cellRect(int row, int col, double cellSize) =>
      Rect.fromLTWH(col * cellSize, row * cellSize, cellSize, cellSize);

  Paint _lineWeight(int idx, int n, int boxDim, Paint thin, Paint thick) {
    if (idx == 0 || idx == n || idx % boxDim == 0) return thick;
    return thin;
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.selected != selected;
}
