import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/theme/app_theme.dart';
import 'package:woo_management_app/widgets/confirm_sheet.dart';

void main() {
  /// Opens the sheet and hands back a getter for its result future. The
  /// future is wrapped in a closure rather than returned from this async
  /// function directly: returning a future from an async function chains on
  /// it, and the test would wait for an answer it hasn't given yet.
  Future<Future<bool> Function()> open(WidgetTester tester) async {
    late Future<bool> pending;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () {
                      pending = ConfirmSheet.show(
                        context,
                        title: 'Log out?',
                        message: 'You will need to sign in again.',
                        confirmLabel: 'Log out',
                        destructive: true,
                      );
                    },
                    child: const Text('ask'),
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    expect(find.text('Log out?'), findsOneWidget);
    return () => pending;
  }

  testWidgets('confirming resolves true', (tester) async {
    final result = await open(tester);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    // Checked before awaiting: a missed tap would otherwise hang the suite.
    expect(find.text('Log out?'), findsNothing);
    expect(await result(), isTrue);
  });

  testWidgets('Cancel resolves false', (tester) async {
    final result = await open(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Log out?'), findsNothing);
    expect(await result(), isFalse);
  });

  testWidgets('dismissing the sheet counts as no', (tester) async {
    final result = await open(tester);
    // Tap the scrim above the sheet.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('Log out?'), findsNothing);
    expect(await result(), isFalse);
  });
}
