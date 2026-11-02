import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/auth/staff_identity.dart';
import 'package:woo_management_app/core/domain/order_status.dart';
import 'package:woo_management_app/features/audit/data/audit_log.dart';
import 'package:woo_management_app/features/audit/domain/audit_entry.dart';
import 'package:woo_management_app/features/home/presentation/widgets/dashboard/dashboard_bento.dart';
import 'package:woo_management_app/features/orders/bloc/order_detail_cubit.dart';
import 'package:woo_management_app/features/orders/data/order_repository.dart';
import 'package:woo_management_app/features/orders/domain/order_detail.dart';
import 'package:woo_management_app/features/products/bloc/product_bloc.dart';
import 'package:woo_management_app/features/products/bloc/product_event.dart';
import 'package:woo_management_app/features/products/bloc/product_state.dart';
import 'package:woo_management_app/features/products/repository/product_repository.dart';
import 'package:woo_management_app/features/support/bloc/conversation_bloc.dart';
import 'package:woo_management_app/features/support/data/ticket_repository.dart';
import 'package:woo_management_app/features/support/domain/ticket.dart';
import 'package:woo_management_app/features/support/domain/ticket_status.dart';

OrderDetail _order({OrderStatus status = OrderStatus.processing}) =>
    OrderDetail(
      id: 311800,
      number: '311800',
      status: status,
      currency: 'USD',
      createdAt: DateTime(2026, 11, 1),
      billing: const OrderAddress(firstName: 'Hannah', lastName: 'Lis'),
      shipping: const OrderAddress(
        firstName: 'Hannah',
        lastName: 'Lis',
        address1: '12 Elm St',
        city: 'Austin',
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
      total: 138.5,
      refundedTotal: 0,
      paymentMethod: 'Stripe',
      customerNote: '',
      customerId: 42,
    );

/// Only the calls these tests make; anything else is a test bug.
class _OrderRepo implements OrderRepository {
  bool fail = false;

  @override
  Future<OrderDetail> fetch(int id) async => _order();
  @override
  Future<List<OrderNote>> notes(int id) async => const [];
  @override
  Future<List<OrderRefund>> refunds(int id) async => const [];
  @override
  Future<List<ShipmentTracking>> trackings(int id) async => const [];
  @override
  Future<OrderDetail> updateStatus(int id, OrderStatus status) async {
    if (fail) throw Exception('down');
    return _order(status: status);
  }

  @override
  Future<AddressSaveResult> updateAddresses(
    int id, {
    OrderAddress? billing,
    OrderAddress? shipping,
    String actor = '',
  }) async => AddressSaveResult(
    _order(),
    const AddressSync(AddressSyncOutcome.labelInTheWay),
  );

  @override
  Future<OrderRefund> refund(int id, RefundRequest request) async =>
      const OrderRefund(id: 1, amount: 65, reason: 'Damaged');

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

Ticket _ticket({TicketStatus status = TicketStatus.open}) => Ticket(
  id: 'tk1',
  number: 123,
  subject: 'Where is my order',
  status: status,
  rawStatus: status.apiValue,
  assigneeId: 'agent-1',
  tagIds: const [],
  messages: const [],
);

class _TicketRepo implements SupportTicketRepository {
  @override
  Future<Ticket> fetchTicket(String id) async => _ticket();
  @override
  Future<Ticket> setStatus(String id, TicketStatus status) async =>
      _ticket(status: status);
  @override
  Future<Ticket> assign(String id, String? assigneeId) async => _ticket();
  @override
  Future<Ticket> sendReply(
    String id, {
    required String body,
    required String authorId,
    bool privateNote = false,
  }) async => _ticket();

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

class _ProductRepo implements ProductRepository {
  @override
  Future<Map<String, dynamic>> createProduct(Map<String, dynamic> data) async =>
      {'id': 77, ...data};
  @override
  Future<Map<String, dynamic>> updateProduct(
    int id,
    Map<String, dynamic> data,
  ) async => {'id': id, ...data};
  @override
  Future<void> deleteProduct(int id) async {}
  @override
  Future<List<String>> uploadImages(List<File> images) async => const [];
  @override
  Future<List<dynamic>> getProducts({
    required int page,
    required int perPage,
    String? searchTerm,
  }) async => const [];
  @override
  Future<void> clearProductsCache() async {}
}

Future<ProductState> _settle(ProductBloc bloc, ProductEvent event) {
  final done = bloc.stream.firstWhere(
    (s) => s is ProductOperationSuccess || s is ProductError,
  );
  bloc.add(event);
  return done;
}

void main() {
  group('who is signed in', () {
    test('the name comes from the email when the account has none', () {
      expect(StaffIdentity.nameFor(email: 'megan@profoundaminos.com'), 'Megan');
      expect(StaffIdentity.nameFor(email: 'unsia.syed@x.com'), 'Unsia Syed');
      expect(StaffIdentity.nameFor(email: 'kenny_b@x.com'), 'Kenny B');
    });

    test('a display name on the account wins', () {
      expect(
        StaffIdentity.nameFor(displayName: 'Megan B', email: 'megan@x.com'),
        'Megan B',
      );
    });

    test('nothing to go on gives Admin', () {
      expect(StaffIdentity.nameFor(), 'Admin');
      expect(StaffIdentity.nameFor(email: '@x.com'), 'Admin');
    });

    test('the dashboard greets by the hour', () {
      expect(DashboardHeader.greeting('Megan', 9), 'Good morning, Megan');
      expect(DashboardHeader.greeting('Megan', 14), 'Good afternoon, Megan');
      expect(DashboardHeader.greeting('Megan', 20), 'Good evening, Megan');
      expect(DashboardHeader.greeting('', 9), 'Good morning');
    });
  });

  group('the entry written', () {
    test('carries who, what and the specifics, never a secret', () {
      final who = const StaffIdentity(
        uid: 'u1',
        name: 'Kenny',
        email: 'kenny@profoundaminos.com',
      );
      final event = AuditEvent.order(
        action: 'refund',
        number: '311800',
        customer: 'Hannah Lis',
        summary: 'Refunded \$65.00 on order #311800',
        details: {'amount': 65.0},
      );
      final doc = FirestoreAuditLog.payload(event, who);
      expect(doc['uid'], 'u1');
      expect(doc['actor'], 'Kenny');
      expect(doc['action'], 'order.refund');
      expect(doc['targetType'], 'order');
      expect(doc['targetId'], '311800');
      expect(doc['label'], 'Hannah Lis');
      expect(doc['details'], {'amount': 65.0});
      expect(doc.containsKey('at'), isFalse);
    });

    test('reads back what Firestore holds', () {
      final e = FirestoreAuditLog.entryFrom('abc', {
        'uid': 'u1',
        'actor': 'Kenny',
        'action': 'ticket.status',
        'summary': 'Closed ticket #123',
        'targetType': 'ticket',
        'targetId': 'tk1',
        'details': {'from': 'OPEN', 'to': 'CLOSED'},
      });
      expect(e.targetType, AuditTargetType.ticket);
      expect(e.details['to'], 'CLOSED');
      expect(e.at, isNull);
      expect(AuditEntry.typeFrom('nonsense'), AuditTargetType.other);
    });

    test('long text is trimmed for the log', () {
      expect(auditExcerpt('  two   words \n here '), 'two words here');
      expect(auditExcerpt('a' * 300).length, 200);
    });
  });

  group('orders', () {
    test('a status change is logged with the old and new status', () async {
      final log = MemoryAuditLog();
      final cubit = OrderDetailCubit(_OrderRepo(), 311800, audit: log);
      await cubit.load();
      expect(await cubit.changeStatus(OrderStatus.completed), isNull);
      final e = log.entries.single;
      expect(e.action, 'order.status');
      expect(e.summary, 'Marked order #311800 as completed');
      expect(e.targetId, '311800');
      expect(e.label, 'Hannah Lis');
      expect(e.details, {'from': 'processing', 'to': 'completed'});
      expect(e.actor, 'Test');
      await cubit.close();
    });

    test('a failed write is not logged', () async {
      final log = MemoryAuditLog();
      final repo = _OrderRepo()..fail = true;
      final cubit = OrderDetailCubit(repo, 311800, audit: log);
      await cubit.load();
      expect(await cubit.changeStatus(OrderStatus.completed), isNotNull);
      expect(log.entries, isEmpty);
      await cubit.close();
    });

    test('an address change names which address', () async {
      final log = MemoryAuditLog();
      final cubit = OrderDetailCubit(_OrderRepo(), 311800, audit: log);
      await cubit.load();
      await cubit.saveAddresses(
        shipping: const OrderAddress(
          firstName: 'Hannah',
          lastName: 'Lis',
          address1: '12 Elm St',
          address2: 'Apt 4',
          city: 'Austin',
        ),
      );
      final e = log.entries.single;
      expect(e.summary, 'Changed the shipping address on order #311800');
      expect(e.details['shipping'], contains('Apt 4'));
      expect(e.details.containsKey('billing'), isFalse);
      expect(e.details['pluginhive'], 'labelInTheWay');
      expect(cubit.lastAddressSync?.outcome, AddressSyncOutcome.labelInTheWay);
      await cubit.close();
    });

    test('a refund is logged with the amount', () async {
      final log = MemoryAuditLog();
      final cubit = OrderDetailCubit(_OrderRepo(), 311800, audit: log);
      await cubit.load();
      await cubit.refund(
        const RefundRequest(amount: 65, reason: 'Damaged', lines: []),
      );
      final e = log.entries.single;
      expect(e.action, 'order.refund');
      expect(e.summary, 'Refunded \$65.00 on order #311800');
      expect(e.details['reason'], 'Damaged');
      await cubit.close();
    });
  });

  group('tickets', () {
    test('closing a ticket is logged', () async {
      final log = MemoryAuditLog();
      final bloc = ConversationBloc(_TicketRepo(), ticketId: 'tk1', audit: log);
      bloc.add(const ConversationOpened('tk1'));
      await bloc.stream.firstWhere((s) => s.ticket != null);
      bloc.add(const ConversationStatusChanged(TicketStatus.closed));
      await bloc.stream.firstWhere(
        (s) => s.ticket?.status == TicketStatus.closed && !s.isBusy,
      );
      final e = log.entries.single;
      expect(e.action, 'ticket.status');
      expect(e.summary, 'Closed ticket #123');
      expect(e.targetId, 'tk1');
      expect(e.details['ticket'], 'ticket #123');
      await bloc.close();
    });

    test('a private note and a reply read differently', () async {
      final log = MemoryAuditLog();
      final bloc = ConversationBloc(_TicketRepo(), ticketId: 'tk1', audit: log);
      bloc.add(const ConversationOpened('tk1'));
      await bloc.stream.firstWhere((s) => s.ticket != null);
      bloc.add(
        const ConversationReplySent(
          body: 'Calling them back',
          authorId: 'agent-1',
          privateNote: true,
        ),
      );
      await bloc.stream.firstWhere(
        (s) => s.outbox.isEmpty && log.entries.isNotEmpty,
      );
      expect(log.entries.single.action, 'ticket.note');
      expect(log.entries.single.summary, 'Added a private note on ticket #123');
      expect(log.entries.single.details['text'], 'Calling them back');
      await bloc.close();
    });

    test('assigning names the person', () async {
      final log = MemoryAuditLog();
      final bloc = ConversationBloc(_TicketRepo(), ticketId: 'tk1', audit: log);
      bloc.add(const ConversationOpened('tk1'));
      await bloc.stream.firstWhere((s) => s.ticket != null);
      bloc.add(
        const ConversationAssigneeChanged('agent-2', assigneeName: 'Kenny'),
      );
      await bloc.stream.firstWhere((s) => !s.isBusy && log.entries.isNotEmpty);
      expect(log.entries.single.summary, 'Assigned ticket #123 to Kenny');
      await bloc.close();
    });
  });

  group('products', () {
    test('create, edit and delete are logged by name', () async {
      final log = MemoryAuditLog();
      final bloc = ProductBloc(repository: _ProductRepo(), audit: log);
      await _settle(
        bloc,
        const CreateProduct({'name': 'Tz', 'regular_price': '65'}, images: []),
      );
      await _settle(bloc, const UpdateProduct(77, {'name': 'Tz', 'sku': 'TZ'}));
      await _settle(bloc, const DeleteProduct(77, name: 'Tz'));
      expect(log.entries.map((e) => e.summary), [
        'Created product Tz',
        'Edited product Tz',
        'Deleted product Tz',
      ]);
      expect(log.entries[1].details['fields'], ['name', 'sku']);
      expect(log.entries.first.targetId, '77');
      await bloc.close();
    });
  });
}
