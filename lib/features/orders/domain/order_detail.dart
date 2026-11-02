import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';

import '../../../core/domain/order_status.dart';
import '../../../core/utils/html_text.dart';

/// A postal address as WooCommerce stores it on an order. Billing carries
/// an email and phone; shipping usually only a phone.
class OrderAddress extends Equatable {
  const OrderAddress({
    this.firstName = '',
    this.lastName = '',
    this.company = '',
    this.address1 = '',
    this.address2 = '',
    this.city = '',
    this.state = '',
    this.postcode = '',
    this.country = '',
    this.email = '',
    this.phone = '',
  });

  final String firstName;
  final String lastName;
  final String company;
  final String address1;
  final String address2;
  final String city;
  final String state;
  final String postcode;

  /// Two-letter ISO code, as WooCommerce requires (`US`, `GB`).
  final String country;
  final String email;
  final String phone;

  static const OrderAddress empty = OrderAddress();

  factory OrderAddress.fromJson(Map<String, dynamic>? json) {
    final j = json ?? const <String, dynamic>{};
    String s(String k) => (j[k]?.toString() ?? '').trim();
    return OrderAddress(
      firstName: s('first_name'),
      lastName: s('last_name'),
      company: s('company'),
      address1: s('address_1'),
      address2: s('address_2'),
      city: s('city'),
      state: s('state'),
      postcode: s('postcode'),
      country: s('country'),
      email: s('email'),
      phone: s('phone'),
    );
  }

  /// The shape WooCommerce accepts back on `PUT /orders/{id}`.
  Map<String, dynamic> toJson({bool includeEmail = true}) => {
    'first_name': firstName,
    'last_name': lastName,
    'company': company,
    'address_1': address1,
    'address_2': address2,
    'city': city,
    'state': state,
    'postcode': postcode,
    'country': country,
    if (includeEmail) 'email': email,
    'phone': phone,
  };

  String get fullName => '$firstName $lastName'.trim();

  bool get isEmpty => address1.isEmpty && city.isEmpty && fullName.isEmpty;

  /// Lines for display, empty ones dropped.
  List<String> get lines =>
      [
        if (fullName.isNotEmpty) fullName,
        if (company.isNotEmpty) company,
        if (address1.isNotEmpty) address1,
        if (address2.isNotEmpty) address2,
        [city, state, postcode].where((p) => p.isNotEmpty).join(', '),
        if (country.isNotEmpty) country,
      ].where((l) => l.isNotEmpty).toList();

  OrderAddress copyWith({
    String? firstName,
    String? lastName,
    String? company,
    String? address1,
    String? address2,
    String? city,
    String? state,
    String? postcode,
    String? country,
    String? email,
    String? phone,
  }) => OrderAddress(
    firstName: firstName ?? this.firstName,
    lastName: lastName ?? this.lastName,
    company: company ?? this.company,
    address1: address1 ?? this.address1,
    address2: address2 ?? this.address2,
    city: city ?? this.city,
    state: state ?? this.state,
    postcode: postcode ?? this.postcode,
    country: country ?? this.country,
    email: email ?? this.email,
    phone: phone ?? this.phone,
  );

  @override
  List<Object?> get props => [
    firstName,
    lastName,
    company,
    address1,
    address2,
    city,
    state,
    postcode,
    country,
    email,
    phone,
  ];
}

/// One product line on an order.
class OrderLine extends Equatable {
  const OrderLine({
    required this.id,
    required this.productId,
    required this.variationId,
    required this.name,
    required this.sku,
    required this.quantity,
    required this.price,
    required this.subtotal,
    required this.total,
    this.imageUrl,
  });

  final int id;
  final int productId;
  final int variationId;
  final String name;
  final String sku;
  final int quantity;

  /// Unit price after discounts, as WooCommerce reports it.
  final double price;
  final double subtotal;
  final double total;
  final String? imageUrl;

  factory OrderLine.fromJson(Map<String, dynamic> j) {
    final image = j['image'];
    final src = image is Map ? image['src']?.toString() : null;
    return OrderLine(
      id: _int(j['id']),
      productId: _int(j['product_id']),
      variationId: _int(j['variation_id']),
      name: (j['name']?.toString() ?? '').trim(),
      sku: (j['sku']?.toString() ?? '').trim(),
      quantity: _int(j['quantity']),
      price: _d(j['price']),
      subtotal: _d(j['subtotal']),
      total: _d(j['total']),
      imageUrl: (src ?? '').isEmpty ? null : src,
    );
  }

  @override
  List<Object?> get props => [
    id,
    productId,
    variationId,
    name,
    sku,
    quantity,
    price,
    subtotal,
    total,
    imageUrl,
  ];
}

/// A shipment tracking entry.
///
/// This store records tracking in two places. Labels bought through its
/// shipping label plugin land in the order's `asp_wc_shipment_source` meta
/// (carrier, service, a linked number, ship date); numbers typed by hand go
/// through the Advanced Shipment Tracking plugin. Only the second kind can
/// be removed from the app.
class ShipmentTracking extends Equatable {
  const ShipmentTracking({
    required this.id,
    required this.provider,
    required this.number,
    this.service,
    this.url,
    this.dateShipped,
    this.removable = true,
  });

  /// The plugin's own id (a hex string), needed to delete.
  final String id;

  /// Human name, e.g. "UPS".
  final String provider;

  /// The service level when known, e.g. "UPS Next Day Air".
  final String? service;
  final String number;
  final String? url;
  final DateTime? dateShipped;
  final bool removable;

  factory ShipmentTracking.fromJson(Map<String, dynamic> j) {
    final provider =
        (j['formatted_tracking_provider'] ??
                j['tracking_provider'] ??
                j['custom_tracking_provider'] ??
                '')
            .toString()
            .trim();
    final link =
        (j['formatted_tracking_link'] ??
                j['tracking_link'] ??
                j['custom_tracking_link'] ??
                '')
            .toString()
            .trim();
    final shipped = j['date_shipped']?.toString();
    return ShipmentTracking(
      id: (j['tracking_id'] ?? j['id'] ?? '').toString(),
      provider: provider,
      number: (j['tracking_number']?.toString() ?? '').trim(),
      url: link.isEmpty ? null : link,
      dateShipped: _parseShipDate(shipped),
    );
  }

  static final RegExp _anchor = RegExp(
    r"""<a[^>]*href=['"]([^'"]+)['"][^>]*>([^<]+)</a>""",
    caseSensitive: false,
  );

  /// Reads the label plugin's meta value. One label can carry several
  /// parcels, each as its own linked number.
  static List<ShipmentTracking> fromLabelMeta(Object? value) {
    if (value is! Map) return const [];
    final raw = value['trackingnumber']?.toString() ?? '';
    if (raw.trim().isEmpty) return const [];
    final carrier = (value['carrier_name']?.toString() ?? '').trim();
    final service =
        (value['service_name']?.toString() ?? '')
            .replaceAll(RegExp('[®™]'), '')
            .trim();
    final date = _parseShipDate(value['shippingdate']?.toString());
    final anchors = _anchor.allMatches(raw).toList();
    final entries =
        anchors.isNotEmpty
            ? [
              for (final m in anchors)
                (number: m.group(2)!.trim(), url: m.group(1)!.trim()),
            ]
            : [
              for (final n in raw.split(RegExp(r'[,\s]+')))
                if (n.trim().isNotEmpty) (number: n.trim(), url: null),
            ];
    return [
      for (final e in entries)
        ShipmentTracking(
          id: 'label:${e.number}',
          provider: carrier.isEmpty ? 'Carrier' : carrier,
          service: service.isEmpty ? null : service,
          number: e.number,
          url: e.url,
          dateShipped: date,
          removable: false,
        ),
    ];
  }

  /// `2026-09-18` from one plugin, `September 18, 2026` from the other.
  static DateTime? _parseShipDate(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso;
    // Some plugins send a unix timestamp.
    final unix = int.tryParse(s);
    if (unix != null && unix > 100000) {
      return DateTime.fromMillisecondsSinceEpoch(unix * 1000);
    }
    try {
      return DateFormat('MMMM d, y', 'en_US').parseLoose(s);
    } catch (_) {
      return null;
    }
  }

  @override
  List<Object?> get props => [
    id,
    provider,
    service,
    number,
    url,
    dateShipped,
    removable,
  ];
}

/// A carrier for the picker: one the tracking plugin knows (by [slug]), or
/// one of the app's own with a [urlTemplate], used when the store has no
/// carriers configured.
class TrackingProvider extends Equatable {
  const TrackingProvider({
    required this.slug,
    required this.name,
    this.country,
    this.urlTemplate,
  });

  final String slug;
  final String name;
  final String? country;

  /// `{n}` is replaced with the tracking number. Set only on built in
  /// carriers, which are sent to the plugin as custom ones.
  final String? urlTemplate;

  bool get builtIn => urlTemplate != null;

  String linkFor(String number) =>
      (urlTemplate ?? '').replaceAll('{n}', Uri.encodeComponent(number));

  /// What the app offers when the store's own list is empty.
  static const List<TrackingProvider> common = [
    TrackingProvider(
      slug: 'ups',
      name: 'UPS',
      urlTemplate: 'https://www.ups.com/track?tracknum={n}',
    ),
    TrackingProvider(
      slug: 'usps',
      name: 'USPS',
      urlTemplate: 'https://tools.usps.com/go/TrackConfirmAction?tLabels={n}',
    ),
    TrackingProvider(
      slug: 'fedex',
      name: 'FedEx',
      urlTemplate: 'https://www.fedex.com/fedextrack/?trknbr={n}',
    ),
    TrackingProvider(
      slug: 'dhl',
      name: 'DHL',
      urlTemplate: 'https://www.dhl.com/en/express/tracking.html?AWB={n}',
    ),
  ];

  @override
  List<Object?> get props => [slug, name, country, urlTemplate];
}

/// A note on the order: private to staff, or sent to the customer.
class OrderNote extends Equatable {
  const OrderNote({
    required this.id,
    required this.author,
    required this.text,
    required this.customerNote,
    this.createdAt,
  });

  final int id;
  final String author;
  final String text;
  final bool customerNote;

  /// UTC.
  final DateTime? createdAt;

  factory OrderNote.fromJson(Map<String, dynamic> j) {
    final gmt = j['date_created_gmt']?.toString();
    return OrderNote(
      id: _int(j['id']),
      author: (j['author']?.toString() ?? '').trim(),
      text: htmlToPlainText(j['note']?.toString() ?? '').trim(),
      customerNote: j['customer_note'] == true,
      createdAt:
          gmt == null || gmt.isEmpty
              ? null
              : DateTime.tryParse(gmt.endsWith('Z') ? gmt : '${gmt}Z'),
    );
  }

  @override
  List<Object?> get props => [id, author, text, customerNote, createdAt];
}

/// A refund already issued against the order.
class OrderRefund extends Equatable {
  const OrderRefund({
    required this.id,
    required this.amount,
    required this.reason,
    this.createdAt,
  });

  final int id;
  final double amount;
  final String reason;
  final DateTime? createdAt;

  factory OrderRefund.fromJson(Map<String, dynamic> j) {
    final gmt = j['date_created_gmt']?.toString();
    return OrderRefund(
      id: _int(j['id']),
      amount: _d(j['amount'] ?? j['total']).abs(),
      reason: (j['reason']?.toString() ?? '').trim(),
      createdAt:
          gmt == null || gmt.isEmpty
              ? null
              : DateTime.tryParse(gmt.endsWith('Z') ? gmt : '${gmt}Z'),
    );
  }

  @override
  List<Object?> get props => [id, amount, reason, createdAt];
}

/// Everything the order screen shows, from `GET /orders/{id}`.
class OrderDetail extends Equatable {
  const OrderDetail({
    required this.id,
    required this.number,
    required this.status,
    required this.currency,
    required this.createdAt,
    required this.billing,
    required this.shipping,
    required this.lines,
    required this.subtotal,
    required this.discountTotal,
    required this.shippingTotal,
    required this.taxTotal,
    required this.total,
    required this.refundedTotal,
    required this.paymentMethod,
    required this.customerNote,
    required this.customerId,
    this.paymentMethodId = '',
    this.transactionId = '',
    this.labelTrackings = const [],
  });

  final int id;
  final String number;
  final OrderStatus status;
  final String currency;

  /// Store time, as WooCommerce sends `date_created`.
  final DateTime? createdAt;
  final OrderAddress billing;
  final OrderAddress shipping;
  final List<OrderLine> lines;
  final double subtotal;
  final double discountTotal;
  final double shippingTotal;
  final double taxTotal;
  final double total;

  /// Sum of refunds already issued.
  final double refundedTotal;

  /// "Credit card (Stripe)", as the customer saw it.
  final String paymentMethod;
  final String paymentMethodId;
  final String transactionId;

  /// What the customer typed at checkout.
  final String customerNote;
  final int customerId;

  /// Tracking written by the store's shipping label plugin, read from the
  /// order itself. Shown alongside anything added by hand.
  final List<ShipmentTracking> labelTrackings;

  double get refundable => (total - refundedTotal).clamp(0, double.infinity);

  /// Paid orders are where item edits move money and stock.
  bool get isPaid =>
      status == OrderStatus.processing || status == OrderStatus.completed;

  /// A gateway the store can refund through automatically. Manual methods
  /// (bank transfer, cash on delivery, cheque) can only be recorded.
  bool get gatewaySupportsRefund =>
      paymentMethodId.isNotEmpty &&
      !const {'bacs', 'cheque', 'cod', ''}.contains(paymentMethodId);

  factory OrderDetail.fromJson(Map<String, dynamic> j) {
    final rawLines = j['line_items'];
    final lines = [
      for (final l in rawLines is List ? rawLines : const [])
        if (l is Map<String, dynamic>) OrderLine.fromJson(l),
    ];
    // WooCommerce lists refunds on the order as {id, reason, total} with a
    // negative total; the full refund objects come from the refunds route.
    final rawRefunds = j['refunds'];
    var refunded = 0.0;
    for (final r in rawRefunds is List ? rawRefunds : const []) {
      if (r is Map) refunded += _d(r['total']).abs();
    }
    final created = j['date_created']?.toString();
    final labelTrackings = <ShipmentTracking>[];
    final meta = j['meta_data'];
    for (final m in meta is List ? meta : const []) {
      if (m is Map && m['key'] == 'asp_wc_shipment_source') {
        labelTrackings.addAll(ShipmentTracking.fromLabelMeta(m['value']));
      }
    }
    return OrderDetail(
      id: _int(j['id']),
      number: (j['number']?.toString() ?? '').trim(),
      status: OrderStatus.fromApi(j['status']?.toString()),
      currency: (j['currency']?.toString() ?? 'USD').trim(),
      createdAt:
          created == null || created.isEmpty
              ? null
              : DateTime.tryParse(created),
      billing: OrderAddress.fromJson(j['billing'] as Map<String, dynamic>?),
      shipping: OrderAddress.fromJson(j['shipping'] as Map<String, dynamic>?),
      lines: lines,
      subtotal: lines.fold(0.0, (n, l) => n + l.subtotal),
      discountTotal: _d(j['discount_total']),
      shippingTotal: _d(j['shipping_total']),
      taxTotal: _d(j['total_tax']),
      total: _d(j['total']),
      refundedTotal: refunded,
      paymentMethod: (j['payment_method_title']?.toString() ?? '').trim(),
      paymentMethodId: (j['payment_method']?.toString() ?? '').trim(),
      transactionId: (j['transaction_id']?.toString() ?? '').trim(),
      customerNote: (j['customer_note']?.toString() ?? '').trim(),
      customerId: _int(j['customer_id']),
      labelTrackings: labelTrackings,
    );
  }

  @override
  List<Object?> get props => [
    id,
    number,
    status,
    currency,
    createdAt,
    billing,
    shipping,
    lines,
    subtotal,
    discountTotal,
    shippingTotal,
    taxTotal,
    total,
    refundedTotal,
    paymentMethod,
    paymentMethodId,
    transactionId,
    customerNote,
    customerId,
    labelTrackings,
  ];
}

/// One line's new quantity; zero removes the line.
class LineQuantityChange extends Equatable {
  const LineQuantityChange({required this.lineId, required this.quantity});

  final int lineId;
  final int quantity;

  @override
  List<Object?> get props => [lineId, quantity];
}

/// What to refund: either an amount on its own, or specific lines (whose
/// amounts are summed) plus an optional extra amount for shipping.
class RefundRequest extends Equatable {
  const RefundRequest({
    required this.amount,
    this.reason = '',
    this.lines = const [],
    this.throughGateway = true,
    this.restock = true,
  });

  final double amount;
  final String reason;
  final List<RefundLine> lines;

  /// Ask the payment gateway to return the money too, not just record it.
  final bool throughGateway;

  /// Put refunded item quantities back in stock.
  final bool restock;

  @override
  List<Object?> get props => [amount, reason, lines, throughGateway, restock];
}

class RefundLine extends Equatable {
  const RefundLine({
    required this.lineId,
    required this.quantity,
    required this.total,
  });

  final int lineId;
  final int quantity;
  final double total;

  @override
  List<Object?> get props => [lineId, quantity, total];
}

/// A new tracking entry to add.
class NewTracking extends Equatable {
  const NewTracking({
    required this.number,
    this.providerSlug,
    this.customProvider,
    this.customUrl,
    this.dateShipped,
    this.markCompleted = false,
  });

  final String number;

  /// A slug from the providers list, or null with [customProvider] set.
  final String? providerSlug;
  final String? customProvider;
  final String? customUrl;
  final DateTime? dateShipped;

  /// Also move the order to Completed, as the plugin offers.
  final bool markCompleted;

  @override
  List<Object?> get props => [
    number,
    providerSlug,
    customProvider,
    customUrl,
    dateShipped,
    markCompleted,
  ];
}

double _d(Object? v) => v == null ? 0 : (double.tryParse(v.toString()) ?? 0);
int _i(Object? v) =>
    v == null ? 0 : (int.tryParse(v.toString()) ?? _d(v).round());
int _int(Object? v) => _i(v);

/// A product to put on an order. Name, price and image are only for showing
/// the draft line; WooCommerce prices the line itself when it is saved.
class NewLine extends Equatable {
  const NewLine({
    required this.productId,
    required this.name,
    required this.price,
    this.variationId = 0,
    this.quantity = 1,
    this.imageUrl,
  });

  final int productId;
  final int variationId;
  final int quantity;
  final String name;
  final double price;
  final String? imageUrl;

  NewLine withQuantity(int q) => NewLine(
    productId: productId,
    variationId: variationId,
    quantity: q,
    name: name,
    price: price,
    imageUrl: imageUrl,
  );

  @override
  List<Object?> get props => [
    productId,
    variationId,
    quantity,
    name,
    price,
    imageUrl,
  ];
}

/// A catalogue product found by the picker's search.
class ProductHit extends Equatable {
  const ProductHit({
    required this.id,
    required this.name,
    required this.sku,
    required this.price,
    required this.isVariable,
    required this.inStock,
    this.imageUrl,
  });

  final int id;
  final String name;
  final String sku;
  final double price;

  /// Has variations (sizes, strengths); one must be chosen.
  final bool isVariable;
  final bool inStock;
  final String? imageUrl;

  factory ProductHit.fromJson(Map<String, dynamic> j) {
    final images = j['images'];
    final first = images is List && images.isNotEmpty ? images.first : null;
    final src = first is Map ? first['src']?.toString() : null;
    return ProductHit(
      id: _int(j['id']),
      name: (j['name']?.toString() ?? '').trim(),
      sku: (j['sku']?.toString() ?? '').trim(),
      price: _d(j['price']),
      isVariable: j['type']?.toString() == 'variable',
      inStock: j['stock_status']?.toString() != 'outofstock',
      imageUrl: (src ?? '').isEmpty ? null : src,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    sku,
    price,
    isVariable,
    inStock,
    imageUrl,
  ];
}

/// One variation of a variable product, e.g. "10 mg".
class VariationHit extends Equatable {
  const VariationHit({
    required this.id,
    required this.label,
    required this.price,
    required this.inStock,
  });

  final int id;
  final String label;
  final double price;
  final bool inStock;

  factory VariationHit.fromJson(Map<String, dynamic> j) {
    final attrs = j['attributes'];
    final label = [
      for (final a in attrs is List ? attrs : const [])
        if (a is Map && (a['option']?.toString() ?? '').isNotEmpty)
          a['option'].toString(),
    ].join(', ');
    return VariationHit(
      id: _int(j['id']),
      label: label.isEmpty ? 'Variation #${_int(j['id'])}' : label,
      price: _d(j['price']),
      inStock: j['stock_status']?.toString() != 'outofstock',
    );
  }

  @override
  List<Object?> get props => [id, label, price, inStock];
}

/// What happened in PluginHive when an address was saved.
///
/// The site's `pa/v1` endpoint saves the address in WooCommerce and then,
/// when PluginHive already holds the order, pushes the same address there.
/// This is its answer about that second half.
enum AddressSyncOutcome {
  /// PluginHive took the new address.
  updated,

  /// PluginHive does not have the order yet (it only ingests at processing).
  notInPluginHive,

  /// A label already exists, so the address on it cannot change here. The
  /// label has to be voided and recreated in PluginHive.
  labelInTheWay,

  /// WooCommerce saved it but PluginHive refused. [AddressSync.error] says why.
  failed,

  /// The endpoint is not on the site (or the app password is missing), so
  /// the plain WooCommerce save was used and PluginHive was not involved.
  unavailable,
}

class AddressSync extends Equatable {
  const AddressSync(this.outcome, {this.error});

  const AddressSync.unavailable() : this(AddressSyncOutcome.unavailable);

  final AddressSyncOutcome outcome;
  final String? error;

  /// From the `pluginhive` block of the endpoint's response.
  factory AddressSync.fromJson(Object? raw) {
    if (raw is! Map) return const AddressSync.unavailable();
    final error = raw['error']?.toString();
    if (error != null && error.isNotEmpty) {
      return AddressSync(AddressSyncOutcome.failed, error: error);
    }
    if (raw['found'] == false) {
      return const AddressSync(AddressSyncOutcome.notInPluginHive);
    }
    if (raw['labelInTheWay'] == true) {
      return const AddressSync(AddressSyncOutcome.labelInTheWay);
    }
    if (raw['updated'] == true) {
      return const AddressSync(AddressSyncOutcome.updated);
    }
    return const AddressSync(
      AddressSyncOutcome.failed,
      error: 'PluginHive gave no answer',
    );
  }

  @override
  List<Object?> get props => [outcome, error];
}

/// An address save: the order as WooCommerce now has it, plus what
/// PluginHive did with it.
class AddressSaveResult extends Equatable {
  const AddressSaveResult(this.order, this.sync);

  final OrderDetail order;
  final AddressSync sync;

  @override
  List<Object?> get props => [order, sync];
}
