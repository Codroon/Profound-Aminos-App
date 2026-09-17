import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/theme/app_theme.dart';
import 'package:woo_management_app/features/auth/presentation/pages/admin_login_screen.dart';

/// The sign-in page without Firebase: nothing here reaches the network, so
/// what's covered is the form — validation, the password toggle, and the
/// button's resting state.
void main() {
  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.darkTheme, home: const AdminLoginPage()),
    );
    await tester.pump();
  }

  testWidgets('submitting empty fields explains what is missing', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.tap(find.text('Sign in'));
    await tester.pump();

    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
  });

  testWidgets('an address without @ is rejected before any request', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextFormField).first, 'owner');
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.text('Enter a valid email'), findsOneWidget);
  });

  testWidgets('the eye toggles password visibility', (tester) async {
    await pump(tester);
    final password = find.byType(TextFormField).last;
    await tester.enterText(password, 'hunter2');
    await tester.pump();

    EditableText editable() => tester.widget<EditableText>(
      find.descendant(of: password, matching: find.byType(EditableText)),
    );
    expect(editable().obscureText, isTrue);

    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(editable().obscureText, isFalse);
    expect(find.byTooltip('Hide password'), findsOneWidget);
  });
}
