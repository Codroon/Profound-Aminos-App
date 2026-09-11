import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:woo_management_app/core/theme/app_theme.dart';
import 'package:woo_management_app/core/utils/store_time.dart';
import 'package:woo_management_app/features/home/presentation/widgets/dashboard/dashboard_bento.dart';

/// The dashboard header dates every figure on the screen, so it has to speak
/// the store's calendar rather than the device's. The admin's device is hours
/// ahead of the store, which regularly puts the two on different days — and
/// when it does, the header has to say whose clock it means, or a date that is
/// "wrong" by a day reads as a bug.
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

    expect(find.textContaining(format.format(StoreTime.now())), findsOneWidget);
  });

  testWidgets('shows the store day, not the device day, when they differ',
      (tester) async {
    final deviceNow = DateTime.now();
    // An offset that puts the store exactly one day behind the device, so the
    // two calendar days can never coincide.
    StoreTime.setOffset(deviceNow.timeZoneOffset - const Duration(days: 1));

    await pumpHeader(tester);

    final storeDay = format.format(deviceNow.subtract(const Duration(days: 1)));
    expect(find.text('Today · $storeDay · store time'), findsOneWidget);
    expect(find.textContaining(format.format(deviceNow)), findsNothing);
  });

  testWidgets('stays quiet about the clock when the days agree',
      (tester) async {
    // Store in the viewer's own timezone: naming the clock would be noise.
    final deviceNow = DateTime.now();
    StoreTime.setOffset(deviceNow.timeZoneOffset);

    await pumpHeader(tester);

    expect(find.text('Today · ${format.format(deviceNow)}'), findsOneWidget);
    expect(find.textContaining('store time'), findsNothing);
  });
}
