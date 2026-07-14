import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sudoku_app/app_theme.dart';
import 'package:sudoku_app/main.dart';

// Screen-render regression gate, NOT a launch test. It pumps SelectionScreen
// directly and deliberately does not go through SudokuApp: SudokuApp.home is
// AuthGate with requireAuth = true, so a real launch test would have to fake
// BOTH Firebase Auth (authStatusNotifier never leaves AuthStatus.unknown here,
// so AuthGate renders the content-less _AuthSplash) and the Firestore
// users/{uid} read that _SignedInGate blocks routing on. Restoring
// pumpWidget(SudokuApp()) re-creates a test that cannot pass. See CLAUDE.md,
// Testing rule.
void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // SelectionScreen.initState loads the saved game through
    // GameStateRepository, which hits shared_preferences.
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('SelectionScreen renders Play', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        // Literal scope: no Firebase app exists here, so currentUserScope()
        // would throw. See SelectionScreen.userScope.
        home: const SelectionScreen(userScope: 'test_uid'),
      ),
    );
    await tester.pump(); // flush the async saved-game load
    expect(find.text('Play'), findsOneWidget);
  });
}
