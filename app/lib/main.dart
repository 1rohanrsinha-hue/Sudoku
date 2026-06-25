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

class _PuzzleScreenState extends State<PuzzleScreen>
    with SingleTickerProviderStateMixin {
  late final GridConfig _config;
  late final Board _puzzle;
  late final List<List<bool>> _isGiven;
  (int, int)? _selected;
  int _boardVersion = 0;

  // Shake animation — only the most-recently-conflicted cell gets an offset.
  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnimation;
  (int, int)? _shakingCell;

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

    _shakeController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    // right → left → smaller right → settle: a damped single bounce.
    _shakeAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 6.0), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 6.0, end: -6.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -6.0, end: 3.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 3.0, end: -2.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -2.0, end: 0.0), weight: 1),
    ]).animate(_shakeController);
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  void _onCellTap(int row, int col) {
    setState(() {
      _selected = (_selected == (row, col)) ? null : (row, col);
    });
  }

  void _onDigit(int digit) {
    if (_selected == null) return;
    final (r, c) = _selected!;
    if (_isGiven[r][c]) return;
    setState(() {
      _puzzle.setValue(r, c, digit);
      _boardVersion++;
    });
    // Conflict check after placement: isValidPlacement checks peers, not self.
    if (!_puzzle.isValidPlacement(r, c, digit)) {
      _shakingCell = (r, c);
      _shakeController.forward(from: 0.0);
    }
  }

  void _onErase() {
    if (_selected == null) return;
    final (r, c) = _selected!;
    if (_isGiven[r][c]) return;
    setState(() {
      _puzzle.setValue(r, c, 0);
      _boardVersion++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: SudokuGrid(
                      config: _config,
                      puzzle: _puzzle,
                      isGiven: _isGiven,
                      selected: _selected,
                      boardVersion: _boardVersion,
                      shakeAnimation: _shakeAnimation,
                      shakingCell: _shakingCell,
                      onCellTap: _onCellTap,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: NumberPad(
                config: _config,
                onDigit: _onDigit,
                onErase: _onErase,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Board ─────────────────────────────────────────────────────────────────────

class SudokuGrid extends StatelessWidget {
  const SudokuGrid({
    super.key,
    required this.config,
    required this.puzzle,
    required this.isGiven,
    required this.selected,
    required this.boardVersion,
    required this.shakeAnimation,
    required this.shakingCell,
    required this.onCellTap,
  });

  final GridConfig config;
  final Board puzzle;
  final List<List<bool>> isGiven;
  final (int, int)? selected;
  final int boardVersion;
  final Animation<double> shakeAnimation;
  final (int, int)? shakingCell;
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
              boardVersion: boardVersion,
              shakeAnimation: shakeAnimation,
              shakingCell: shakingCell,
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
    required this.boardVersion,
    required this.shakeAnimation,
    required this.shakingCell,
  }) : super(repaint: shakeAnimation); // animation frames drive repaints directly

  final GridConfig config;
  final Board puzzle;
  final List<List<bool>> isGiven;
  final (int, int)? selected;
  final int boardVersion;
  final Animation<double> shakeAnimation;
  final (int, int)? shakingCell;

  static const _thin = 1.0;
  static const _thick = 3.0;
  static const _zoneColor = Color(0xFFD4E4FF);
  static const _selectedColor = Color(0xFF9BBFFF);

  @override
  void paint(Canvas canvas, Size size) {
    final n = config.size;
    final cellSize = size.width / n;

    // 1. Cell backgrounds.
    if (selected != null) {
      final (selRow, selCol) = selected!;
      final selBox = config.boxIndex(selRow, selCol);
      final zonePaint = Paint()..color = _zoneColor;
      final selPaint = Paint()..color = _selectedColor;

      for (var r = 0; r < n; r++) {
        for (var c = 0; c < n; c++) {
          if (r == selRow && c == selCol) {
            canvas.drawRect(_cellRect(r, c, cellSize), selPaint);
          } else if (r == selRow || c == selCol || config.boxIndex(r, c) == selBox) {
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
      canvas.drawLine(Offset(x, 0), Offset(x, size.height),
          _lineWeight(col, n, config.boxCols, thinPaint, thickPaint));
    }
    for (var row = 0; row <= n; row++) {
      final y = row * cellSize;
      canvas.drawLine(Offset(0, y), Offset(size.width, y),
          _lineWeight(row, n, config.boxRows, thinPaint, thickPaint));
    }
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), thickPaint);

    // 3. Digits.
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        final v = puzzle.valueAt(r, c);
        if (v == 0) continue;

        final given = isGiven[r][c];
        final conflict = !given && !puzzle.isValidPlacement(r, c, v);

        // Horizontal shake offset applies only to the most-recently-shaken cell.
        final isShaking =
            shakingCell != null && r == shakingCell!.$1 && c == shakingCell!.$2;
        final xShake = isShaking ? shakeAnimation.value : 0.0;

        final tp = TextPainter(
          text: TextSpan(
            text: '$v',
            style: TextStyle(
              fontSize: cellSize * 0.55,
              fontWeight: given ? FontWeight.w700 : FontWeight.w500,
              color: given
                  ? Colors.black
                  : conflict
                      ? const Color(0xFFD32F2F)
                      : const Color(0xFF1A6FC4),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        tp.paint(
          canvas,
          Offset(
            c * cellSize + (cellSize - tp.width) / 2 + xShake,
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
  bool shouldRepaint(_GridPainter old) =>
      old.selected != selected ||
      old.boardVersion != boardVersion ||
      old.shakingCell != shakingCell;
}

// ── Number pad ────────────────────────────────────────────────────────────────

class NumberPad extends StatelessWidget {
  const NumberPad({
    super.key,
    required this.config,
    required this.onDigit,
    required this.onErase,
  });

  final GridConfig config;
  final void Function(int digit) onDigit;
  final VoidCallback onErase;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          for (int d = 1; d <= config.size; d++) ...[
            Expanded(child: _PadButton(label: '$d', onTap: () => onDigit(d))),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: _PadButton(
              icon: Icons.backspace_outlined,
              onTap: onErase,
            ),
          ),
        ],
      ),
    );
  }
}

class _PadButton extends StatelessWidget {
  const _PadButton({this.label, this.icon, required this.onTap})
      : assert(label != null || icon != null);

  final String? label;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF0F4FF),
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: label != null
            ? Text(
                label!,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1A1A2E),
                ),
              )
            : Icon(icon, size: 22, color: const Color(0xFF1A1A2E)),
      ),
    );
  }
}
