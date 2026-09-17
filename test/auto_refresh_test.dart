import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/widgets/auto_refresh.dart';

/// The refresher's promises: it ticks on schedule, it stays quiet when its
/// screen isn't the one being looked at, and it catches up when the screen
/// comes back after missing a tick.
void main() {
  const interval = Duration(seconds: 10);

  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  /// Disposes the widget so its periodic timer is cancelled before the test
  /// framework checks for stray timers.
  Future<void> tearDownWidget(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  testWidgets('ticks once per interval, never twice while one is running', (
    tester,
  ) async {
    var ticks = 0;
    Completer<void>? running;
    await tester.pumpWidget(
      host(
        AutoRefresh(
          interval: interval,
          onRefresh: () async {
            ticks++;
            running = Completer<void>();
            await running!.future;
          },
          child: const SizedBox(),
        ),
      ),
    );

    await tester.pump(interval);
    expect(ticks, 1);
    // The first refresh is still running when the next two ticks fire.
    await tester.pump(interval);
    await tester.pump(interval);
    expect(ticks, 1);

    running!.complete();
    await tester.pump();
    await tester.pump(interval);
    expect(ticks, 2);

    running!.complete();
    await tester.pump();
    await tearDownWidget(tester);
  });

  testWidgets('does nothing when disabled', (tester) async {
    var ticks = 0;
    await tester.pumpWidget(
      host(
        AutoRefresh(
          interval: interval,
          enabled: false,
          onRefresh: () async => ticks++,
          child: const SizedBox(),
        ),
      ),
    );
    await tester.pump(interval * 3);
    expect(ticks, 0);
    await tearDownWidget(tester);
  });

  testWidgets('stays quiet on a hidden tab and catches up when it is shown', (
    tester,
  ) async {
    final current = ValueNotifier<int>(0);
    var ticks = 0;
    await tester.pumpWidget(
      host(
        TabSlot(
          index: 1,
          current: current,
          child: AutoRefresh(
            interval: interval,
            onRefresh: () async => ticks++,
            child: const SizedBox(),
          ),
        ),
      ),
    );

    await tester.pump(interval * 3);
    expect(ticks, 0, reason: 'tab 1 is not selected');

    current.value = 1;
    await tester.pump();
    await tester.pump();
    expect(ticks, 1, reason: 'a tick was missed while hidden → catch up');

    await tester.pump(interval);
    expect(ticks, 2);

    // Shown again without any tick having been missed: no extra refresh.
    current.value = 0;
    await tester.pump();
    current.value = 1;
    await tester.pump();
    await tester.pump();
    expect(ticks, 2);

    await tearDownWidget(tester);
    current.dispose();
  });

  testWidgets('pauses while another route is on top', (tester) async {
    var ticks = 0;
    late BuildContext pageContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            pageContext = context;
            return Scaffold(
              body: AutoRefresh(
                interval: interval,
                onRefresh: () async => ticks++,
                child: const SizedBox(),
              ),
            );
          },
        ),
      ),
    );

    await tester.pump(interval);
    expect(ticks, 1);

    Navigator.of(pageContext).push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('x'))),
    );
    await tester.pumpAndSettle();
    await tester.pump(interval * 2);
    expect(ticks, 1, reason: 'a page on top pauses the refresh');

    Navigator.of(pageContext).pop();
    await tester.pumpAndSettle();
    expect(
      ticks,
      2,
      reason: 'ticks were missed underneath → catch up on return',
    );
    await tester.pump(interval);
    expect(ticks, 3);
    await tearDownWidget(tester);
  });
}
