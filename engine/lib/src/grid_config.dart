class GridConfig {
  final int boxRows;
  final int boxCols;
  final int size;
  final List<int> digits;
  final int totalCells;

  GridConfig(this.boxRows, this.boxCols)
      : assert(boxRows > 0 && boxCols > 0),
        size = boxRows * boxCols,
        digits = List.unmodifiable(
          List.generate(boxRows * boxCols, (i) => i + 1),
        ),
        totalCells = (boxRows * boxCols) * (boxRows * boxCols);

  factory GridConfig.classic9() => GridConfig(3, 3);
  factory GridConfig.six() => GridConfig(2, 3);

  int boxIndex(int row, int col) =>
      (row ~/ boxRows) * (size ~/ boxCols) + (col ~/ boxCols);

  int boxOriginRow(int row, int col) => (row ~/ boxRows) * boxRows;

  int boxOriginCol(int row, int col) => (col ~/ boxCols) * boxCols;

  @override
  bool operator ==(Object other) =>
      other is GridConfig &&
      boxRows == other.boxRows &&
      boxCols == other.boxCols;

  @override
  int get hashCode => Object.hash(boxRows, boxCols);

  @override
  String toString() => 'GridConfig(${size}x$size, box=${boxRows}x$boxCols)';
}
