import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/domain/order_status.dart';
import 'package:woo_management_app/features/orders/bloc/order_detail_cubit.dart';
import 'package:woo_management_app/features/orders/data/order_repository.dart';
import 'package:woo_management_app/features/orders/domain/order_detail.dart';
import 'package:woo_management_app/features/store/data/woo_api_client.dart';

OrderDetail order({
  OrderStatus status = OrderStatus.processing,
  double total = 150.45,
  OrderAddress? shipping,
}) => OrderDetail(
  id: 1,
  number: '1',
  status: status,
  currency: 'USD',
  createdAt: DateTime(2026, 9, 17),
  billing: const OrderAddress(
    firstName: 'Hannah',
    lastName: 'Lis',
    email: 'h@example.com',
  ),
  shipping:
      shipping ??
      const OrderAddress(
        firstName: 'Hannah',
        lastName: 'Lis',
        address1: '12 Elm St',
      ),
  lines: const [
    OrderLine(
      id: 901,
      productId: 69,
      variationId: 0,
      name: 'Tz',
      sku: '',
      quantity: 2,
      price: 65,
      subtotal: 130,
      total: 130,
    ),
  ],
  subtotal: 130,
  discountTotal: 0,
  shippingTotal: 8.5,
  taxTotal: 0,
  total: total,
  refundedTotal: 0,
  paymentMethod: 'Stripe',
  paymentMethodId: 'stripe',
  customerNote: '',
  customerId: 42,
);

class FakeOrders implements OrderRepository {
  OrderDetail current = order();
  List<OrderNote> noteList = [];
  List<ShipmentTracking> trackingList = [];
  List<OrderRefund> refundList = [];
  bool failNotes = false;
  bool failWrites = false;
  final List<String> calls = [];

  @override
  Future<OrderDetail> fetch(int id) async {
    calls.add('fetch');
    return current;
  }

  @override
  Future<List<OrderNote>> notes(int id) async {
    calls.add('notes');
    if (failNotes) throw const WooApiException(WooApiErrorKind.server, 'down');
    return noteList;
  }

  @override
  Future<List<OrderRefund>> refunds(int id) async => refundList;

  @override
  Future<List<ShipmentTracking>> trackings(int id) async => trackingList;

  @override
  Future<List<TrackingProvider>> trackingProviders(int id) async {
    calls.add('providers');
    return const [TrackingProvider(slug: 'usps', name: 'USPS')];
  }

  void _maybeFail() {
    if (failWrites) {
      throw const WooApiException(
        WooApiErrorKind.badResponse,
        'PUT /orders/1 -> 400 Invalid refund amount.',
        statusCode: 400,
      );
    }
  }

  @override
  Future<OrderDetail> updateStatus(int id, OrderStatus status) async {
    calls.add('status ${status.apiValue}');
    _maybeFail();
    return current = order(status: status);
  }

  @override
  Future<AddressSaveResult> updateAddresses(
    int id, {
    OrderAddress? billing,
    OrderAddress? shipping,
    String actor = '',
  }) async {
    calls.add('addresses');
    _maybeFail();
    return AddressSaveResult(
      current = order(shipping: shipping),
      const AddressSync(AddressSyncOutcome.updated),
    );
  }

  @override
  Future<OrderDetail> updateLines(
    int id,
    List<LineQuantityChange> changes, {
    List<NewLine> additions = const [],
  }) async {
    calls.add(
      'lines ${changes.map((c) => '${c.lineId}=${c.quantity}').join(',')}'
      '${additions.isEmpty ? '' : ' +${additions.map((a) => a.productId).join(',')}'}',
    );
    _maybeFail();
    return current = order(total: 73.5);
  }

  @override
  Future<List<ProductHit>> searchProducts(String query) async => const [];

  @override
  Future<List<VariationHit>> variations(int productId) async => const [];

  @override
  Future<OrderNote> addNote(
    int id,
    String text, {
    required bool toCustomer,
  }) async {
    calls.add('note $toCustomer');
    _maybeFail();
    final n = OrderNote(
      id: noteList.length + 1,
      author: 'App',
      text: text,
      customerNote: toCustomer,
      createdAt: DateTime.now(),
    );
    noteList = [n, ...noteList];
    return n;
  }

  @override
  Future<void> deleteNote(int id, int noteId) async {
    calls.add('deleteNote $noteId');
    _maybeFail();
  }

  @override
  Future<List<ShipmentTracking>> addTracking(
    int id,
    NewTracking tracking,
  ) async {
    calls.add(
      'tracking ${tracking.number} completed=${tracking.markCompleted}',
    );
    _maybeFail();
    if (tracking.markCompleted) current = order(status: OrderStatus.completed);
    trackingList = [
      ShipmentTracking(id: 'x', provider: 'USPS', number: tracking.number),
    ];
    return trackingList;
  }

  @override
  Future<void> deleteTracking(int id, String trackingId) async {
    calls.add('deleteTracking $trackingId');
    _maybeFail();
  }

  @override
  Future<OrderRefund> refund(int id, RefundRequest request) async {
    calls.add('refund ${request.amount}');
    _maybeFail();
    final r = OrderRefund(
      id: 5,
      amount: request.amount,
      reason: request.reason,
      createdAt: DateTime.now(),
    );
    refundList = [...refundList, r];
    current = order(total: 150.45);
    return r;
  }
}

void main() {
  test('load brings the order, then notes, refunds and tracking', () async {
    final repo =
        FakeOrders()
          ..noteList = [
            OrderNote(
              id: 1,
              author: 'system',
              text: 'Paid',
              customerNote: false,
              createdAt: DateTime.now(),
            ),
          ]
          ..trackingList = const [
            ShipmentTracking(id: 'a', provider: 'USPS', number: '9400'),
          ];
    final cubit = OrderDetailCubit(repo, 1);
    await cubit.load();
    expect(cubit.state.order?.number, '1');
    expect(cubit.state.notes, hasLength(1));
    expect(cubit.state.trackings.single.number, '9400');
    expect(cubit.state.loading, isFalse);
    expect(cubit.state.notesUnavailable, isFalse);
  });

  test('a notes failure leaves the order on screen', () async {
    final repo = FakeOrders()..failNotes = true;
    final cubit = OrderDetailCubit(repo, 1);
    await cubit.load();
    expect(cubit.state.hasOrder, isTrue);
    expect(cubit.state.notesUnavailable, isTrue);
    expect(cubit.state.failure, isNull);
  });

  test('writes wait for the store and show what it returned', () async {
    final repo = FakeOrders();
    final cubit = OrderDetailCubit(repo, 1);
    await cubit.load();

    expect(await cubit.changeStatus(OrderStatus.completed), isNull);
    expect(cubit.state.order?.status, OrderStatus.completed);
    expect(cubit.state.busy, isFalse);

    expect(
      await cubit.saveLines(const [
        LineQuantityChange(lineId: 901, quantity: 1),
      ]),
      isNull,
    );
    expect(cubit.state.order?.total, 73.5);
    expect(repo.calls, contains('lines 901=1'));

    expect(await cubit.addNote('Shipping Monday', toCustomer: true), isNull);
    expect(cubit.state.notes.first.text, 'Shipping Monday');

    expect(
      await cubit.addTracking(
        const NewTracking(
          number: '9400',
          providerSlug: 'usps',
          markCompleted: true,
        ),
      ),
      isNull,
    );
    expect(cubit.state.trackings.single.number, '9400');
    expect(
      cubit.state.order?.status,
      OrderStatus.completed,
    ); // re-read after the plugin changed it

    expect(
      await cubit.refund(const RefundRequest(amount: 65, reason: 'One short')),
      isNull,
    );
    expect(cubit.state.refunds.single.amount, 65);
  });

  test(
    'a refused write returns WooCommerce\'s own reason and changes nothing',
    () async {
      final repo = FakeOrders();
      final cubit = OrderDetailCubit(repo, 1);
      await cubit.load();
      repo.failWrites = true;

      final error = await cubit.refund(const RefundRequest(amount: 9999));
      expect(error, 'Invalid refund amount.');
      expect(cubit.state.refunds, isEmpty);
      expect(cubit.state.busy, isFalse);
      expect(cubit.state.order?.status, OrderStatus.processing);
    },
  );

  test('providers are fetched once', () async {
    final repo = FakeOrders();
    final cubit = OrderDetailCubit(repo, 1);
    expect((await cubit.providers()).single.slug, 'usps');
    await cubit.providers();
    expect(repo.calls.where((c) => c == 'providers'), hasLength(1));
  });
}
