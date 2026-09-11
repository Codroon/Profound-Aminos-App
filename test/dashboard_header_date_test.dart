import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:woo_management_app/core/theme/app_theme.dart';
import 'package:woo_management_app/core/utils/store_time.dart';
import 'package:woo_management_app/features/home/presentation/widgets/dashboard/dashboard_bento.dart';

/// The dashboard header dates every figure on the screen, so it has to speak
/// the store's calendar rather than the device's. The admin's device is hours
/// ahead of the store, which regularly puts the two on different days.
void main() {
  final format = DateFormat('EEEE, d MMMM');

  tearDown(StoreTime.reset);

  Future<void> pumpHeader(WidgetTester tester) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: DashboardHeader()),
        ),
      );

  testWidgets('dates the dashboard in the store calendar', (tester) async {
    StoreTime.setOffset(const Duration(hours: -5));
    await pumpHeader(tester);

    expect(find.text('Today · ${format.format(StoreTime.now())}'),
        findsOneWidget);
  });

  testWidgets('shows the store day, not the device day, when they differ',
      (tester) async {
    final deviceNow = DateTime.now();
    // An offset that puts the store exactly one day behind the device, so the
    // two calendar days can never coincide.
    StoreTime.setOffset(deviceNow.timeZoneOffset - const Duration(days: 1));

    await pumpHeader(tester);

    expect(
      find.text(
          'Today · ${format.format(deviceNow.subtract(const Duration(days: 1)))}'),
      findsOneWidget,
    );
    expect(find.text('Today · ${format.format(deviceNow)}'), findsNothing);
  });

  // The not-yet-loaded case is deliberately not covered here: with no offset
  // set, the header asks StoreTime to load one, which would reach for the
  // network from a widget test. StoreTime.now()'s device-clock fallback is
  // part of its own contract.
}
