import 'package:equatable/equatable.dart';

import '../../../core/utils/html_text.dart';
import 'json_read.dart';
import 'ticket_status.dart';

/// Shapes here were taken from live Richpanel responses, not from the docs.
/// Where the two disagree — comments carry `is_operator`, not the documented
/// `sender_type`; `plain_body` is frequently HTML — the live shape wins.

/// The families a channel falls into. Richpanel reports 25-odd raw channel
/// identifiers; the UI only ever needs to know which of these it is looking at.
enum ChannelFamily { email, chat, sms, phone, social, unknown }

/// Where a conversation came from (`via.channel`).
class TicketChannel extends Equatable {
  const TicketChannel(this.raw);

  final String raw;

  static const TicketChannel unknown = TicketChannel('');

  ChannelFamily get family {
    switch (raw) {
      case 'email':
      case 'email_from_widget':
        return ChannelFamily.email;
      case 'messenger':
      case 'facebook_message':
      case 'instagram_message':
      case 'whatsapp':
      case 'tiktok_shop_message':
      case 'chat':
      case 'hellorep':
        return ChannelFamily.chat;
      case 'twilio-sms':
      case 'attentive':
      case 'klaviyosms':
      case 'consio-sms':
      case 'ringcentral-sms':
      case 'telebroad-sms':
      case 'aircall-sms':
        return ChannelFamily.sms;
      case 'phone':
      case 'aircall':
      case 'talkdesk':
      case 'justcall':
      case 'ringcentral':
      case 'telebroad':
      case 'consio':
        return ChannelFamily.phone;
      case 'facebook_feed_comment':
      case 'instagram_comment':
      case 'okendo_review':
      case 'judgeme_review':
        return ChannelFamily.social;
      default:
        return ChannelFamily.unknown;
    }
  }

  /// What to call it on screen. "Contact form" rather than the internal
  /// `email_from_widget`, because that is what the customer actually used.
  String get label {
    switch (raw) {
      case 'email':
        return 'Email';
      case 'email_from_widget':
        return 'Contact form';
      case 'messenger':
      case 'facebook_message':
        return 'Messenger';
      case 'instagram_message':
        return 'Instagram';
      case 'whatsapp':
        return 'WhatsApp';
      case 'tiktok_shop_message':
        return 'TikTok Shop';
      case 'chat':
      case 'hellorep':
        return 'Chat';
      case 'facebook_feed_comment':
        return 'Facebook comment';
      case 'instagram_comment':
        return 'Instagram comment';
      case 'okendo_review':
      case 'judgeme_review':
        return 'Review';
      case 'api':
        return 'API';
    }
    switch (family) {
      case ChannelFamily.sms:
        return 'SMS';
      case ChannelFamily.phone:
        return 'Phone';
      default:
        return raw.isEmpty ? 'Unknown' : raw;
    }
  }

  @override
  List<Object?> get props => [raw];
}

/// The person on the other end of a conversation.
class TicketCustomer extends Equatable {
  const TicketCustomer({this.id, this.name, this.email});

  final String? id;
  final String? name;
  final String? email;

  static const TicketCustomer none = TicketCustomer();

  static TicketCustomer fromJson(Map<String, dynamic>? json) {
    if (json == null) return none;
    return TicketCustomer(
      id: readString(json['id']),
      name: readString(json['name']),
      email: readString(json['email']),
    );
  }

  @override
  List<Object?> get props => [id, name, email];
}

/// Who wrote a message, from the reader's point of view.
enum MessageKind {
  /// The customer.
  customer,

  /// A human agent, visible to the customer.
  agent,

  /// An agent's private note — never sent to the customer.
  note,

  /// Automated: the auto-reply bot, a system notice.
  system,
}

/// One line of the key/value dump Richpanel's contact widget sends as a
/// conversation's opening message (`fullName: … / subject1: … / email: …`).
class ContactFormField extends Equatable {
  const ContactFormField(this.label, this.value);

  final String label;
  final String value;

  @override
  List<Object?> get props => [label, value];
}

final RegExp _formLine = RegExp(r'^([A-Za-z][A-Za-z0-9_ ]{0,30}):\s*(.+)$');

const Map<String, String> _formLabels = {
  'fullname': 'Name',
  'name': 'Name',
  'firstname': 'First name',
  'lastname': 'Last name',
  'subject1': 'Topic',
  'subject': 'Topic',
  'email': 'Email',
  'phone': 'Phone',
  'phonenumber': 'Phone',
  'orderid': 'Order',
  'ordernumber': 'Order',
  'order': 'Order',
  'message': 'Message',
};

/// Recognises the widget's form dump so it can be drawn as a card instead of
/// a wall of `key: value` text. Null for anything that reads like prose.
List<ContactFormField>? parseContactForm(String text) {
  final lines = text
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.length < 2) return null;

  final fields = <ContactFormField>[];
  var known = 0;
  for (final line in lines) {
    final m = _formLine.firstMatch(line);
    if (m == null) return null;
    final key = m[1]!.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
    final label = _formLabels[key];
    if (label != null) known++;
    fields.add(ContactFormField(label ?? _humanise(m[1]!), m[2]!.trim()));
  }
  return known == 0 ? null : fields;
}

/// `orderNumber` → `Order number`, `some_key` → `Some key`.
String _humanise(String key) {
  final spaced = key
      .replaceAll(RegExp(r'[_\s]+'), ' ')
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .trim()
      .toLowerCase();
  return spaced.isEmpty ? key : spaced[0].toUpperCase() + spaced.substring(1);
}

class TicketMessage extends Equatable {
  const TicketMessage({
    required this.id,
    required this.kind,
    required this.text,
    this.html,
    this.authorId,
    this.attachments = const [],
    this.channel = TicketChannel.unknown,
    this.createdAt,
    this.formFields,
  });

  final String id;
  final MessageKind kind;

  /// Readable text with any markup stripped and entities decoded.
  final String text;

  /// The original HTML when the message had any, for a rendered view.
  final String? html;

  /// Agent id for [MessageKind.agent]/[MessageKind.note]; the customer's
  /// identifier otherwise; null for automation.
  final String? authorId;

  /// Attachment URLs. Richpanel sends bare links.
  final List<String> attachments;

  final TicketChannel channel;
  final DateTime? createdAt;

  /// Set when the message is the contact widget's form dump; see
  /// [parseContactForm].
  final List<ContactFormField>? formFields;

  bool get isFromCustomer => kind == MessageKind.customer;
  bool get isPrivate => kind == MessageKind.note;
  bool get hasAttachments => attachments.isNotEmpty;
  bool get isContactForm => formFields != null;

  /// The form's "Topic" (the widget's `subject1`), when this is a form.
  String? get formTopic {
    for (final f in formFields ?? const <ContactFormField>[]) {
      if (f.label == 'Topic') return f.value;
    }
    return null;
  }

  /// Returns null when the row has no id, so a caller can skip it.
  static TicketMessage? tryParse(Map<String, dynamic> json) {
    final id = readString(json['id']);
    if (id == null) return null;

    final isOperator = readBool(json['is_operator']) ||
        readString(json['sender_type'])?.toLowerCase() == 'operator';
    final authorId = readString(json['author_id']);
    final type = readString(json['type'])?.toLowerCase();
    final isPublic = readBool(json['public'], fallback: true);

    final MessageKind kind;
    if (type == 'note' || !isPublic) {
      kind = MessageKind.note;
    } else if (!isOperator) {
      kind = MessageKind.customer;
    } else if (authorId == null || authorId == 'operator') {
      kind = MessageKind.system;
    } else {
      kind = MessageKind.agent;
    }

    final plain = readString(json['plain_body']);
    final body = readString(json['body']);
    final htmlBody = readString(json['html_body']);
    final source = plain ?? body ?? htmlBody ?? '';
    final html = htmlBody ??
        ((body != null && looksLikeHtml(body)) ? body : null) ??
        ((plain != null && looksLikeHtml(plain)) ? plain : null);

    final text = htmlToPlainText(source);
    return TicketMessage(
      id: id,
      kind: kind,
      text: text,
      html: html,
      authorId: kind == MessageKind.system ? null : authorId,
      attachments: _attachmentUrls(json['attachments']),
      channel: TicketChannel(
        readString(readMap(json['via'])?['channel']) ?? '',
      ),
      createdAt: readDate(json['created_at']),
      // Only the customer's side sends the form; an agent's "Name: …" line
      // is prose.
      formFields: kind == MessageKind.customer ? parseContactForm(text) : null,
    );
  }

  static List<String> _attachmentUrls(dynamic raw) {
    final out = <String>[];
    for (final item in readList(raw)) {
      if (item is String) {
        final s = item.trim();
        if (s.isNotEmpty) out.add(s);
      } else if (item is Map) {
        final url = readString(item['url']) ?? readString(item['link']);
        if (url != null) out.add(url);
      }
    }
    return out;
  }

  @override
  List<Object?> get props => [
        id,
        kind,
        text,
        html,
        authorId,
        attachments,
        channel,
        createdAt,
        formFields,
      ];
}

class Ticket extends Equatable {
  const Ticket({
    required this.id,
    required this.subject,
    required this.status,
    required this.rawStatus,
    this.number,
    this.isHighPriority = false,
    this.assigneeId,
    this.tagIds = const [],
    this.customer = TicketCustomer.none,
    this.channel = TicketChannel.unknown,
    this.senderAddress,
    this.createdAt,
    this.updatedAt,
    this.closedAt,
    this.url,
    this.isTrashed = false,
    this.lastMessageFromCustomer = false,
    this.messages = const [],
  });

  final String id;

  /// The human-facing sequential number, e.g. 7757. Absent on conversations
  /// imported from the previous helpdesk.
  final int? number;

  final String subject;
  final TicketStatus status;

  /// What Richpanel actually sent, kept for the [TicketStatus.unknown] case.
  final String rawStatus;
  final bool isHighPriority;

  /// Agent or team id; null when unassigned.
  final String? assigneeId;
  final List<String> tagIds;
  final TicketCustomer customer;
  final TicketChannel channel;

  /// The address or channel identifier the conversation came in from — the
  /// only handle on a customer whose profile has neither name nor email.
  final String? senderAddress;

  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? closedAt;

  /// Deep link into the Richpanel web app.
  final String? url;
  final bool isTrashed;
  final bool lastMessageFromCustomer;

  /// Oldest first.
  final List<TicketMessage> messages;

  bool get isUnassigned => assigneeId == null;

  /// `#7757`, or empty for an imported conversation with no number.
  String get displayNumber => number == null ? '' : '#$number';

  /// A name to show, always. Falls back through email and sender address
  /// before settling on the channel: "Messenger customer" beats "Unknown".
  String get customerName =>
      customer.name ??
      customer.email ??
      senderAddress ??
      '${channel.label} customer';

  /// Up to two initials for an avatar.
  String get customerInitials {
    final source = customer.name ?? customer.email ?? senderAddress ?? '';
    final words = source
        .split(RegExp(r'[\s@._-]+'))
        .where((w) => w.isNotEmpty && RegExp(r'^[A-Za-z]').hasMatch(w))
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) return words.first[0].toUpperCase();
    return '${words.first[0]}${words[1][0]}'.toUpperCase();
  }

  TicketMessage? get lastMessage =>
      messages.isEmpty ? null : messages.last;

  /// One line for the inbox: the latest thing somebody actually said.
  ///
  /// The contact widget's form dump is skipped — "fullName: … email: …" tells
  /// an agent nothing at a glance. When that is all there is, the form's topic
  /// stands in for it.
  String get preview {
    if (messages.isEmpty) return subject;
    TicketMessage? last;
    for (final m in messages.reversed) {
      if (!m.isContactForm) {
        last = m;
        break;
      }
    }
    if (last == null) {
      final topic = messages.last.formTopic;
      return topic == null ? 'Contact form' : 'Contact form · $topic';
    }
    final text = previewText(last.text, maxLength: 160);
    if (text.isEmpty) {
      return last.hasAttachments ? 'Sent an attachment' : subject;
    }
    return last.isPrivate ? 'Note: $text' : text;
  }

  /// Open and the customer spoke last — the tickets that need a human.
  bool get needsReply => status.isOpen && lastMessageFromCustomer;

  int get messageCount => messages.length;

  /// Returns null when the row has no usable id, so callers can skip it.
  static Ticket? tryParse(Map<String, dynamic> json) {
    final id = readString(json['id']);
    if (id == null) return null;

    final rawStatus = readString(json['status']) ?? '';
    final assignee = readString(json['assignee_id']);
    final via = readMap(json['via']);
    final from = readMap(readMap(via?['source'])?['from']);

    final messages = <TicketMessage>[];
    for (final row in readList(json['comments'])) {
      final map = readMap(row);
      if (map == null) continue;
      final parsed = TicketMessage.tryParse(map);
      if (parsed != null) messages.add(parsed);
    }
    messages.sort((a, b) {
      final x = a.createdAt, y = b.createdAt;
      if (x == null || y == null) return 0;
      return x.compareTo(y);
    });

    return Ticket(
      id: id,
      number: readInt(json['conversation_no']),
      subject: readString(json['subject']) ?? '(No subject)',
      status: TicketStatus.fromApi(rawStatus),
      rawStatus: rawStatus,
      isHighPriority: readString(json['priority'])?.toUpperCase() == 'HIGH',
      assigneeId: (assignee == null || assignee.toLowerCase() == 'unassigned')
          ? null
          : assignee,
      tagIds: _tagIds(json['tags']),
      customer: TicketCustomer.fromJson(readMap(json['customer_profile'])),
      channel: TicketChannel(readString(via?['channel']) ?? ''),
      senderAddress: readString(from?['address']) ?? readString(from?['id']),
      createdAt: readDate(json['created_at']),
      updatedAt: readDate(json['updated_at']),
      closedAt: readDate(json['closed_at']),
      url: readString(json['url']),
      isTrashed: readBool(json['is_trashed']),
      lastMessageFromCustomer:
          readString(json['last_message_sender_type'])?.toLowerCase() ==
              'customer',
      messages: messages,
    );
  }

  /// Tags arrive as ids, as objects, or as `null` — never assume.
  static List<String> _tagIds(dynamic raw) {
    final out = <String>[];
    for (final item in readList(raw)) {
      if (item is Map) {
        final id = readString(item['id']);
        if (id != null) out.add(id);
      } else {
        final id = readString(item);
        if (id != null) out.add(id);
      }
    }
    return out;
  }

  static const Object _unset = Object();

  Ticket copyWith({
    TicketStatus? status,
    String? rawStatus,
    Object? assigneeId = _unset,
    List<String>? tagIds,
    List<TicketMessage>? messages,
    bool? lastMessageFromCustomer,
    DateTime? updatedAt,
  }) {
    return Ticket(
      id: id,
      number: number,
      subject: subject,
      status: status ?? this.status,
      rawStatus: rawStatus ?? (status != null ? status.apiValue : this.rawStatus),
      isHighPriority: isHighPriority,
      assigneeId: identical(assigneeId, _unset)
          ? this.assigneeId
          : assigneeId as String?,
      tagIds: tagIds ?? this.tagIds,
      customer: customer,
      channel: channel,
      senderAddress: senderAddress,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      closedAt: closedAt,
      url: url,
      isTrashed: isTrashed,
      lastMessageFromCustomer:
          lastMessageFromCustomer ?? this.lastMessageFromCustomer,
      messages: messages ?? this.messages,
    );
  }

  @override
  List<Object?> get props => [
        id,
        number,
        subject,
        status,
        rawStatus,
        isHighPriority,
        assigneeId,
        tagIds,
        customer,
        channel,
        senderAddress,
        createdAt,
        updatedAt,
        closedAt,
        url,
        isTrashed,
        lastMessageFromCustomer,
        messages,
      ];
}

/// One page of the inbox plus the handle for the next.
class TicketPage extends Equatable {
  const TicketPage({required this.tickets, this.nextCursor});

  final List<Ticket> tickets;
  final String? nextCursor;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  @override
  List<Object?> get props => [tickets, nextCursor];
}
