import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/theme/app_theme.dart';
import 'package:woo_management_app/features/support/data/customer_order_history.dart';
import 'package:woo_management_app/features/support/presentation/widgets/customer_orders_sheet.dart';
import 'package:woo_management_app/features/support/presentation/widgets/customer_orders_strip.dart';

/// Valerie's case: a run of failed and cancelled attempts this week on top
/// of orders that went through, 60 in all, newest first.
List<Map<String, dynamic>> history() {
  final out = <Map<String, dynamic>>[];
  const statuses = ['failed', 'cancelled', 'failed'];
  for (var i = 0; i < 60; i++) {
    final day = DateTime(2026, 12, 15).subtract(Duration(days: i * 4));
    String two(int n) => n.toString().padLeft(2, '0');
    out.add({
      'id': 342166 - i,
      'number': '${342166 - i}',
      'status':
          i < 3
              ? statuses[i]
              : i % 7 == 0
              ? 'cancelled'
              : i % 11 == 0
              ? 'refunded'
              : 'completed',
      'total': i.isEven ? '269.36' : '95.90',
      'date_created': '${day.year}-${two(day.month)}-${two(day.day)}T10:00:00',
      'billing': {
        'first_name': 'Valerie',
        'last_name': 'Berg',
        'email': 'valerieann0605@gmail.com',
      },
      'line_items': [
        {'name': 'GLP/GIP-Tz 75mg 5ml research vial with a long name', 'quantity': 2},
        {'name': 'Bacteriostatic Water', 'quantity': 1},
      ],
      'payment_method_title': i.isEven ? 'Affirm' : 'Credit card (Stripe)',
      'refunds': const [],
    });
  }
  return out;
}

class Source implements CustomerOrdersSource {
  Source(this.all);

  final List<Map<String, dynamic>> all;

  @override
  Future<CustomerOrdersPage> page(String email, int page, int perPage) async {
    final start = (page - 1) * perPage;
    final rows =
        start >= all.length
            ? <Map<String, dynamic>>[]
            : all.sublist(start, (start + perPage).clamp(0, all.length));
    return (rows: rows, total: all.length);
  }
}

final pushed = <RouteSettings>[];

Widget host(Widget child, {required bool dark}) => MaterialApp(
  theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
  onGenerateRoute: (s) {
    pushed.add(s);
    return MaterialPageRoute(builder: (_) => Scaffold(body: Text('route ${s.name}')));
  },
  home: Scaffold(body: Column(children: [child, const Expanded(child: SizedBox())])),
);

void main() {
  for (final dark in [false, true]) {
    for (final size in const [Size(360, 690), Size(412, 915)]) {
      final label = '${dark ? 'dark' : 'light'} ${size.width.toInt()}';

      testWidgets('the ticket line leads with the order that went through, $label', (tester) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          host(
            CustomerOrdersStrip(
              email: 'valerieann0605@gmail.com',
              customerName: 'valerieann0605',
              source: Source(history()),
            ),
            dark: dark,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('#342163'), findsOneWidget);
        expect(find.textContaining('3 failed since'), findsOneWidget);
        expect(find.textContaining('60 orders'), findsOneWidget);
      });

      testWidgets('the whole history scrolls, filters, and opens an order, $label', (tester) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        pushed.clear();

        await tester.pumpWidget(
          host(
            CustomerOrdersStrip(
              email: 'valerieann0605@gmail.com',
              customerName: 'valerieann0605',
              source: Source(history()),
            ),
            dark: dark,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(CustomerOrdersStrip));
        await tester.pumpAndSettle();

        expect(find.text('Orders from valerieann0605'), findsOneWidget);
        expect(find.text('Spent'), findsOneWidget);
        expect(find.text('Failed or cancelled'), findsOneWidget);
        expect(find.textContaining('Customer since'), findsOneWidget);
        expect(find.textContaining('December 2026'), findsOneWidget);
        expect(find.textContaining('Affirm'), findsWidgets);

        // Both controls sit together at the top.
        expect(find.text('Hide failed & cancelled'), findsOneWidget);
        expect(find.textContaining('Search all'), findsOneWidget);

        // The oldest order is reachable, at the end of a list that scrolls.
        final list = find.descendant(
          of: find.byType(CustomerOrdersSheet),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(find.textContaining('#342107'), 500, scrollable: list.first);
        await tester.scrollUntilVisible(
          find.text('That is every order billed to this email.'),
          300,
          scrollable: list.first,
        );

        // Set the failed and cancelled attempts aside.
        await tester.scrollUntilVisible(find.text('Hide failed & cancelled'), -500, scrollable: list.first);
        await tester.tap(find.text('Hide failed & cancelled'));
        await tester.pumpAndSettle();
        expect(find.text('Failed & cancelled hidden'), findsOneWidget);
        expect(find.textContaining('#342166'), findsNothing);

        // An order opens on its own screen.
        await tester.tap(
          find
              .descendant(
                of: find.byType(CustomerOrdersSheet),
                matching: find.textContaining('#342163'),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(pushed.last.name, '/order');
        expect(pushed.last.arguments, 342163);
      });
    }
  }

  testWidgets('search all opens the order search with the email filled in', (tester) async {
    pushed.clear();
    await tester.pumpWidget(
      host(
        CustomerOrdersStrip(
          email: 'valerieann0605@gmail.com',
          customerName: 'valerieann0605',
          source: Source(history()),
        ),
        dark: false,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CustomerOrdersStrip));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Search all'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerOrdersSheet), findsNothing);
    expect(pushed.single.name, '/orders/search');
    expect(pushed.single.arguments, 'valerieann0605@gmail.com');
  });

  testWidgets('a customer with one order goes straight to it', (tester) async {
    pushed.clear();
    await tester.pumpWidget(
      host(
        CustomerOrdersStrip(
          email: 'valerieann0605@gmail.com',
          customerName: 'valerieann0605',
          source: Source([history()[5]]),
        ),
        dark: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('orders'), findsNothing);
    await tester.tap(find.byType(CustomerOrdersStrip));
    await tester.pumpAndSettle();
    expect(pushed.single.arguments, 342161);
  });

  testWidgets('no orders under the email offers a search by name', (tester) async {
    pushed.clear();
    await tester.pumpWidget(
      host(
        CustomerOrdersStrip(
          email: 'nobody@example.com',
          customerName: 'Nobody Here',
          source: Source(const []),
        ),
        dark: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No orders under this email'), findsOneWidget);
    await tester.tap(find.byType(CustomerOrdersStrip));
    await tester.pumpAndSettle();
    expect(pushed.single.arguments, 'Nobody Here');
  });
}
