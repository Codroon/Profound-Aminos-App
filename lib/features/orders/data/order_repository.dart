import '../../../core/domain/order_status.dart';
import '../../../core/utils/app_logger.dart';
import '../../store/data/woo_api_client.dart';
import '../domain/order_detail.dart';

/// Reading and editing one order.
///
/// Every write returns the order as WooCommerce has it afterwards, fetched
/// fresh, so the screen never shows an optimistic guess about money or
/// stock.
abstract class OrderRepository {
  Future<OrderDetail> fetch(int id);
  Future<List<OrderNote>> notes(int id);
  Future<List<OrderRefund>> refunds(int id);
  Future<List<ShipmentTracking>> trackings(int id);
  Future<List<TrackingProvider>> trackingProviders(int id);

  Future<OrderDetail> updateStatus(int id, OrderStatus status);

  /// Saves one or both addresses. Goes through the site's own endpoint,
  /// which also updates PluginHive, when that endpoint is installed;
  /// otherwise the plain WooCommerce save. [actor] is who is saving, for
  /// the order note the site writes.
  Future<AddressSaveResult> updateAddresses(
    int id, {
    OrderAddress? billing,
    OrderAddress? shipping,
    String actor = '',
  });
  Future<OrderDetail> updateLines(
    int id,
    List<LineQuantityChange> changes, {
    List<NewLine> additions = const [],
  });

  /// Published catalogue products matching [query], for adding to an order.
  Future<List<ProductHit>> searchProducts(String query);
  Future<List<VariationHit>> variations(int productId);
  Future<OrderNote> addNote(int id, String text, {required bool toCustomer});
  Future<void> deleteNote(int id, int noteId);
  Future<List<ShipmentTracking>> addTracking(int id, NewTracking tracking);
  Future<void> deleteTracking(int id, String trackingId);
  Future<OrderRefund> refund(int id, RefundRequest request);
}

class WooOrderRepository implements OrderRepository {
  WooOrderRepository(this._api, {WooApiClient? site}) : _site = site;

  /// The site's `/wp-json/pa/v1` namespace with the application password,
  /// where the address endpoint lives. Null when the app has no such client.
  final WooApiClient? _site;

  final WooApiClient _api;

  @override
  Future<OrderDetail> fetch(int id) async {
    final res = await _api.get('/orders/$id');
    return OrderDetail.fromJson(res.map);
  }

  @override
  Future<List<OrderNote>> notes(int id) async {
    final res = await _api.get('/orders/$id/notes', query: {'per_page': '50'});
    return [
      for (final n in res.list)
        if (n is Map<String, dynamic>) OrderNote.fromJson(n),
    ]..sort((a, b) {
      final x = a.createdAt, y = b.createdAt;
      if (x == null || y == null) return 0;
      return y.compareTo(x);
    });
  }

  @override
  Future<List<OrderRefund>> refunds(int id) async {
    final res = await _api.get('/orders/$id/refunds');
    return [
      for (final r in res.list)
        if (r is Map<String, dynamic>) OrderRefund.fromJson(r),
    ];
  }

  @override
  Future<List<ShipmentTracking>> trackings(int id) async {
    final res = await _api.get('/orders/$id/shipment-trackings');
    return [
      for (final t in res.list)
        if (t is Map<String, dynamic>) ShipmentTracking.fromJson(t),
    ];
  }

  /// The plugin groups carriers by country: `{ "United States": { "usps":
  /// "USPS" } }`. Flattened, with the country kept for the picker.
  @override
  Future<List<TrackingProvider>> trackingProviders(int id) async {
    final res = await _api.get('/orders/$id/shipment-trackings/providers');
    final out = <TrackingProvider>[];
    res.map.forEach((country, carriers) {
      if (carriers is Map) {
        carriers.forEach((slug, name) {
          out.add(
            TrackingProvider(
              slug: slug.toString(),
              name: name.toString(),
              country: country,
            ),
          );
        });
      }
    });
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  @override
  Future<OrderDetail> updateStatus(int id, OrderStatus status) async {
    final res = await _api.put(
      '/orders/$id',
      body: {'status': status.apiValue},
    );
    return OrderDetail.fromJson(res.map);
  }

  @override
  Future<AddressSaveResult> updateAddresses(
    int id, {
    OrderAddress? billing,
    OrderAddress? shipping,
    String actor = '',
  }) async {
    final body = {
      if (billing != null) 'billing': billing.toJson(),
      if (shipping != null) 'shipping': shipping.toJson(includeEmail: false),
    };
    final site = _site;
    if (site != null) {
      try {
        final res = await site.post(
          '/pluginhive/order/$id/address',
          body: {
            ...body,
            'note': actor.isEmpty ? 'the app' : '$actor, from the app',
          },
        );
        final sync = AddressSync.fromJson(res.map['pluginhive']);
        // The endpoint answers with a summary; the screen wants the whole
        // order as WooCommerce now has it.
        return AddressSaveResult(await fetch(id), sync);
      } on WooApiException catch (e) {
        // Not installed on the site, or the application password is missing
        // or wrong: save the ordinary way and say PluginHive was left out.
        // Anything else (network, a 500 from the snippet) is a real failure
        // and the person needs to see it, because WooCommerce may or may
        // not have saved by then.
        final skippable = const {
          WooApiErrorKind.notFound,
          WooApiErrorKind.noCredentials,
          WooApiErrorKind.unauthorized,
          WooApiErrorKind.forbidden,
        };
        if (!skippable.contains(e.kind)) rethrow;
        AppLog.error('Order', 'address endpoint skipped: $e');
      }
    }
    final res = await _api.put('/orders/$id', body: body);
    return AddressSaveResult(
      OrderDetail.fromJson(res.map),
      const AddressSync.unavailable(),
    );
  }

  /// A quantity of zero removes the line and [additions] become new lines,
  /// all in one save, so replacing a product is a single step. WooCommerce
  /// prices the new lines, recalculates totals and adjusts stock itself.
  @override
  Future<OrderDetail> updateLines(
    int id,
    List<LineQuantityChange> changes, {
    List<NewLine> additions = const [],
  }) async {
    final res = await _api.put(
      '/orders/$id',
      body: {
        'line_items': [
          for (final c in changes) {'id': c.lineId, 'quantity': c.quantity},
          for (final a in additions)
            {
              'product_id': a.productId,
              if (a.variationId > 0) 'variation_id': a.variationId,
              'quantity': a.quantity,
            },
        ],
      },
    );
    return OrderDetail.fromJson(res.map);
  }

  @override
  Future<List<ProductHit>> searchProducts(String query) async {
    final res = await _api.get(
      '/products',
      query: {
        'search': query.trim(),
        'status': 'publish',
        'per_page': '20',
        '_fields': 'id,name,sku,price,type,stock_status,images',
      },
    );
    return [
      for (final p in res.list)
        if (p is Map<String, dynamic>) ProductHit.fromJson(p),
    ];
  }

  @override
  Future<List<VariationHit>> variations(int productId) async {
    final res = await _api.get(
      '/products/$productId/variations',
      query: {'per_page': '50', '_fields': 'id,price,attributes,stock_status'},
    );
    return [
      for (final v in res.list)
        if (v is Map<String, dynamic>) VariationHit.fromJson(v),
    ];
  }

  @override
  Future<OrderNote> addNote(
    int id,
    String text, {
    required bool toCustomer,
  }) async {
    final res = await _api.post(
      '/orders/$id/notes',
      body: {'note': text.trim(), 'customer_note': toCustomer},
    );
    return OrderNote.fromJson(res.map);
  }

  @override
  Future<void> deleteNote(int id, int noteId) async {
    await _api.delete('/orders/$id/notes/$noteId', query: {'force': 'true'});
  }

  @override
  Future<List<ShipmentTracking>> addTracking(
    int id,
    NewTracking tracking,
  ) async {
    final date = tracking.dateShipped ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final res = await _api.post(
      '/orders/$id/shipment-trackings',
      body: {
        'tracking_number': tracking.number.trim(),
        if (tracking.providerSlug != null)
          'tracking_provider': tracking.providerSlug,
        if (tracking.customProvider != null)
          'custom_tracking_provider': tracking.customProvider,
        if (tracking.customUrl != null)
          'custom_tracking_link': tracking.customUrl,
        'date_shipped': '${date.year}-${two(date.month)}-${two(date.day)}',
        // The plugin's own flag: 1 marks the order completed, 0 leaves it.
        'status_shipped': tracking.markCompleted ? 1 : 0,
      },
    );
    // The plugin answers with the full list for the order.
    final body = res.body;
    final rows = body is List ? body : [if (body is Map) body];
    return [
      for (final t in rows)
        if (t is Map<String, dynamic>) ShipmentTracking.fromJson(t),
    ];
  }

  @override
  Future<void> deleteTracking(int id, String trackingId) async {
    await _api.delete('/orders/$id/shipment-trackings/$trackingId');
  }

  @override
  Future<OrderRefund> refund(int id, RefundRequest request) async {
    final res = await _api.post(
      '/orders/$id/refunds',
      body: {
        'amount': request.amount.toStringAsFixed(2),
        if (request.reason.trim().isNotEmpty) 'reason': request.reason.trim(),
        'api_refund': request.throughGateway,
        'api_restock': request.restock,
        if (request.lines.isNotEmpty)
          'line_items': [
            for (final l in request.lines)
              {
                'id': l.lineId,
                'quantity': l.quantity,
                'refund_total': l.total.toStringAsFixed(2),
              },
          ],
      },
    );
    return OrderRefund.fromJson(res.map);
  }
}
