import 'package:flutter_test/flutter_test.dart';

import 'package:sudoku_app/main.dart';

void main() {
  testWidgets('SelectionScreen renders on launch', (WidgetTester tester) async {
    await tester.pumpWidget(const SudokuApp());
    await tester.pump();
    expect(find.text('Play'), findsOneWidget);
  });
}
