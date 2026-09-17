import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/theme/app_theme.dart';
import 'package:woo_management_app/features/onboarding/presentation/pages/intro_tour_page.dart';

/// A host page with a button that pushes the tour the way the shell does.
Widget _host({required VoidCallback onDone}) {
  return MaterialApp(
    theme: AppTheme.darkTheme,
    home: Builder(
      builder:
          (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed:
                    () => Navigator.of(
                      context,
                    ).push(IntroTourPage.route(onDone: onDone)),
                child: const Text('open'),
              ),
            ),
          ),
    ),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Next walks the three slides and Get started finishes once', (
    tester,
  ) async {
    var done = 0;
    await tester.pumpWidget(_host(onDone: () => done++));
    await _open(tester);

    expect(find.text('Today, at a glance'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Get started'), findsNothing);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Shipments and customers'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Alerts that matter'), findsOneWidget);
    expect(find.text('Get started'), findsOneWidget);
    expect(done, 0);

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(done, 1);
    expect(find.text('open'), findsOneWidget); // back on the host
    expect(find.text('Alerts that matter'), findsNothing);
  });

  testWidgets('Skip finishes from the first slide', (tester) async {
    var done = 0;
    await tester.pumpWidget(_host(onDone: () => done++));
    await _open(tester);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(done, 1);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('system back counts as finishing, not as escaping', (
    tester,
  ) async {
    var done = 0;
    await tester.pumpWidget(_host(onDone: () => done++));
    await _open(tester);

    final NavigatorState navigator = tester.state(find.byType(Navigator));
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(done, 1);
    expect(find.text('open'), findsOneWidget);
  });
}
