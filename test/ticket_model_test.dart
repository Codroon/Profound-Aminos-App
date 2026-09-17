import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/support/domain/ticket.dart';
import 'package:woo_management_app/features/support/domain/ticket_status.dart';

/// Shaped like the live Richpanel responses (identities changed), because the
/// documented shape and the real one disagree in ways that matter here.
Map<String, dynamic> liveTicket({
  String status = 'OPEN',
  String assignee = '9de103a8-agent',
  String lastSender = 'operator',
  Map<String, dynamic>? customer,
  dynamic tags = const ['tag-1', 'tag-2'],
  String channel = 'email_from_widget',
  List<Map<String, dynamic>>? comments,
}) {
  return {
    'id': 'df5476d4-ad26-49e7-ac10-d63297348436',
    'created_at': '2026-09-17T04:05:54.913Z',
    'updated_at': '2026-09-17T16:08:43.905Z',
    'closed_at': '2026-09-17T04:26:07.690Z',
    'last_message_sender_type': lastSender,
    'assignee_id': assignee,
    'priority': 'LOW',
    'recipient': 'support@example.com',
    'status': status,
    'subject': 'Your contact request on Profound Aminos',
    'via': {
      'channel': channel,
      'source': {
        'from': {'id': 'harold@example.com'},
        'to': {'id': 'support@example.com'},
      },
    },
    'comments':
        comments ??
        [
          {
            'attachments': [],
            'author_id': '601681ee-customer',
            'created_at': '2026-09-17T04:05:54.913Z',
            'body':
                'fullName: Harold K\nsubject1: Refund\nemail: harold@example.com',
            'html_body': '',
            'id': 'c1',
            'plain_body':
                'fullName: Harold K\nsubject1: Refund\nemail: harold@example.com',
            'type': 'Comment',
            'via': {'channel': ''},
            'is_operator': false,
          },
          {
            'attachments': [],
            'author_id': 'operator',
            'created_at': '2026-09-17T04:05:59.732Z',
            'body':
                'You’ll get replies here and in your email: <br/> ✉️ <b>harold@example.com</b>',
            'html_body': '',
            'id': 'c2',
            'plain_body':
                'You’ll get replies here and in your email: <br/> ✉️ <b>harold@example.com</b>',
            'type': 'Comment',
            'via': {'channel': 'messenger'},
            'is_operator': true,
          },
          {
            'attachments': [],
            'author_id': '9de103a8-agent',
            'created_at': '2026-09-17T04:26:06.989Z',
            'body':
                '<p style="margin: 0px;">Hello Harold,</p><p style="margin: 0px;"><br></p><p style="margin: 0px;">Thanks for reaching out.</p>',
            'html_body':
                '<p style="margin: 0px;">Hello Harold,</p><p style="margin: 0px;"><br></p><p style="margin: 0px;">Thanks for reaching out.</p>',
            'id': '<010101a0@us-west-2.amazonses.com>',
            'plain_body':
                '<p style="margin: 0px;">Hello Harold,</p><p style="margin: 0px;"><br></p><p style="margin: 0px;">Thanks for reaching out.</p>',
            'type': 'Comment',
            'via': {'channel': ''},
            'is_operator': true,
            'cc_emails': [],
          },
        ],
    'url': 'https://app.richpanel.com/helpdesk/df5476d4',
    'satisfaction_rating': {},
    'tags': tags,
    'customFields': {},
    'conversation_no': 7757,
    'app_client_id': 'app-1',
    'is_trashed': false,
    'customer_profile':
        customer ??
        {
          'id': '601681ee-customer',
          'name': 'Harold James Kilborn',
          'email': 'harold@example.com',
          'type': 'customer',
        },
  };
}

void main() {
  group('Ticket.tryParse', () {
    test('reads the fields the inbox and conversation need', () {
      final t = Ticket.tryParse(liveTicket())!;
      expect(t.id, 'df5476d4-ad26-49e7-ac10-d63297348436');
      expect(t.number, 7757);
      expect(t.displayNumber, '#7757');
      expect(t.status, TicketStatus.open);
      expect(t.assigneeId, '9de103a8-agent');
      expect(t.isUnassigned, isFalse);
      expect(t.tagIds, ['tag-1', 'tag-2']);
      expect(t.customerName, 'Harold James Kilborn');
      expect(t.customerInitials, 'HJ');
      expect(t.channel.family, ChannelFamily.email);
      expect(t.channel.label, 'Contact form');
      expect(t.url, 'https://app.richpanel.com/helpdesk/df5476d4');
      expect(t.isHighPriority, isFalse);
      expect(t.updatedAt, DateTime.parse('2026-09-17T16:08:43.905Z'));
    });

    test('classifies messages by who wrote them', () {
      final t = Ticket.tryParse(liveTicket())!;
      expect(t.messages.map((m) => m.kind), [
        MessageKind.customer,
        MessageKind.system,
        MessageKind.agent,
      ]);
      expect(t.messages[2].authorId, '9de103a8-agent');
      expect(t.messages[1].authorId, isNull);
    });

    test('strips the HTML that hides inside plain_body', () {
      final t = Ticket.tryParse(liveTicket())!;
      expect(t.messages[2].text, 'Hello Harold,\n\nThanks for reaching out.');
      expect(t.messages[2].html, contains('<p'));
      expect(
        t.messages[1].text,
        'You’ll get replies here and in your email:\n✉️ harold@example.com',
      );
      // A body with no markup carries no html.
      expect(t.messages[0].html, isNull);
    });

    test('preview is the latest message, flattened', () {
      final t = Ticket.tryParse(liveTicket())!;
      expect(t.preview, 'Hello Harold, Thanks for reaching out.');
    });

    test(
      'needsReply is true only for open tickets where the customer spoke last',
      () {
        expect(
          Ticket.tryParse(liveTicket(lastSender: 'customer'))!.needsReply,
          isTrue,
        );
        expect(
          Ticket.tryParse(liveTicket(lastSender: 'operator'))!.needsReply,
          isFalse,
        );
        expect(
          Ticket.tryParse(
            liveTicket(status: 'CLOSED', lastSender: 'customer'),
          )!.needsReply,
          isFalse,
        );
      },
    );

    test('"unassigned" becomes null', () {
      final t = Ticket.tryParse(liveTicket(assignee: 'unassigned'))!;
      expect(t.assigneeId, isNull);
      expect(t.isUnassigned, isTrue);
    });

    test('falls back through email and sender before naming the channel', () {
      final byEmail =
          Ticket.tryParse(
            liveTicket(
              customer: {'id': 'x', 'name': '', 'email': 'jo@example.com'},
            ),
          )!;
      expect(byEmail.customerName, 'jo@example.com');
      expect(byEmail.customerInitials, 'JE');

      final bySender =
          Ticket.tryParse(
            liveTicket(customer: {'id': 'x', 'name': '', 'email': ''}),
          )!;
      expect(bySender.customerName, 'harold@example.com');

      final messenger = liveTicket(
        channel: 'messenger',
        customer: {'id': 'x', 'name': '', 'email': ''},
      );
      (messenger['via'] as Map)['source'] = {'from': {}, 'to': {}};
      final t = Ticket.tryParse(messenger)!;
      expect(t.customerName, 'Messenger customer');
      expect(t.customerInitials, '?');
      expect(t.channel.family, ChannelFamily.chat);
    });

    test('tags may be null, ids, or objects', () {
      expect(Ticket.tryParse(liveTicket(tags: null))!.tagIds, isEmpty);
      expect(
        Ticket.tryParse(
          liveTicket(
            tags: [
              {'id': 'a', 'name': 'urgent'},
              'b',
            ],
          ),
        )!.tagIds,
        ['a', 'b'],
      );
    });

    test('an imported conversation has no number and no "#"', () {
      final json = liveTicket()..remove('conversation_no');
      json['id'] = 'gorgias-profoundaminos-30819546';
      final t = Ticket.tryParse(json)!;
      expect(t.number, isNull);
      expect(t.displayNumber, '');
    });

    test('a row without an id is skipped, not thrown on', () {
      expect(Ticket.tryParse({'subject': 'x'}), isNull);
      expect(Ticket.tryParse(liveTicket()..['id'] = ''), isNull);
    });

    test('an unrecognised status is kept as unknown with its raw value', () {
      final t = Ticket.tryParse(liveTicket(status: 'PENDING_REVIEW'))!;
      expect(t.status, TicketStatus.unknown);
      expect(t.rawStatus, 'PENDING_REVIEW');
    });

    test('messages are ordered oldest first regardless of arrival order', () {
      final json = liveTicket();
      final comments = (json['comments'] as List).reversed.toList();
      json['comments'] = comments;
      final t = Ticket.tryParse(json)!;
      expect(t.messages.first.id, 'c1');
      expect(t.messages.last.id, '<010101a0@us-west-2.amazonses.com>');
    });
  });

  group('TicketMessage', () {
    test('a Note, or a non-public comment, is a private note', () {
      final byType =
          TicketMessage.tryParse({
            'id': 'n1',
            'type': 'Note',
            'body': 'internal',
            'is_operator': true,
            'author_id': 'agent-1',
          })!;
      expect(byType.kind, MessageKind.note);
      expect(byType.isPrivate, isTrue);

      final byFlag =
          TicketMessage.tryParse({
            'id': 'n2',
            'type': 'Comment',
            'public': false,
            'body': 'internal',
            'is_operator': true,
            'author_id': 'agent-1',
          })!;
      expect(byFlag.kind, MessageKind.note);
    });

    test('attachments may be bare URLs or objects', () {
      final m =
          TicketMessage.tryParse({
            'id': 'a1',
            'body': '',
            'is_operator': false,
            'attachments': [
              'https://cdn.example.com/a.jpg',
              {'url': 'https://cdn.example.com/b.pdf', 'name': 'b.pdf'},
              '',
            ],
          })!;
      expect(m.attachments, [
        'https://cdn.example.com/a.jpg',
        'https://cdn.example.com/b.pdf',
      ]);
      expect(m.hasAttachments, isTrue);
    });
  });

  group('contact form dumps', () {
    const dump =
        'fullName: Brianna Martin \nsubject1: Feedback\n'
        'email: brianna@example.com\nphone: 15302289023';

    test('are recognised and labelled, in order', () {
      final fields = parseContactForm(dump)!;
      expect(fields.map((f) => f.label), ['Name', 'Topic', 'Email', 'Phone']);
      expect(fields[1].value, 'Feedback');
      expect(fields[0].value, 'Brianna Martin');
    });

    test('prose is left alone, even with a colon in it', () {
      expect(parseContactForm('Note: it arrived cloudy.\nThanks'), isNull);
      expect(parseContactForm('Hi there'), isNull);
      expect(parseContactForm('a: 1\nb: 2'), isNull); // no known key
    });

    test('known keys get their label, unknown keys are humanised', () {
      final fields =
          parseContactForm(
            'email: a@b.c\norderNumber: 276775\nshippingAddress: 1 Main St',
          )!;
      expect(fields[1].label, 'Order');
      expect(fields[2].label, 'Shipping address');
    });

    test('only a customer message can be a form', () {
      final customer =
          TicketMessage.tryParse({
            'id': 'f1',
            'body': dump,
            'is_operator': false,
          })!;
      expect(customer.isContactForm, isTrue);
      expect(customer.formTopic, 'Feedback');

      final agent =
          TicketMessage.tryParse({
            'id': 'f2',
            'body': dump,
            'is_operator': true,
            'author_id': 'agent-1',
          })!;
      expect(agent.isContactForm, isFalse);
    });

    test(
      'the preview skips the form and names its topic when nothing else exists',
      () {
        final onlyForm =
            Ticket.tryParse(
              liveTicket(
                comments: [
                  {
                    'id': 'f',
                    'body': dump,
                    'is_operator': false,
                    'created_at': '2026-09-17T04:05:54.913Z',
                  },
                ],
              ),
            )!;
        expect(onlyForm.preview, 'Contact form · Feedback');

        // The live ticket's first message is a form; its preview is the reply.
        final t = Ticket.tryParse(liveTicket())!;
        expect(t.messages.first.isContactForm, isTrue);
        expect(t.preview, 'Hello Harold, Thanks for reaching out.');
      },
    );
  });

  group('preview edge cases', () {
    test(
      'a private note is labelled, an attachment-only message is described',
      () {
        final note =
            Ticket.tryParse(
              liveTicket(
                comments: [
                  {
                    'id': 'n',
                    'type': 'Note',
                    'body': 'call them back',
                    'is_operator': true,
                    'author_id': 'agent-1',
                    'created_at': '2026-09-17T04:05:54.913Z',
                  },
                ],
              ),
            )!;
        expect(note.preview, 'Note: call them back');

        final photo =
            Ticket.tryParse(
              liveTicket(
                comments: [
                  {
                    'id': 'p',
                    'body': '',
                    'is_operator': false,
                    'attachments': ['https://cdn.example.com/a.jpg'],
                    'created_at': '2026-09-17T04:05:54.913Z',
                  },
                ],
              ),
            )!;
        expect(photo.preview, 'Sent an attachment');

        final empty = Ticket.tryParse(liveTicket(comments: []))!;
        expect(empty.preview, 'Your contact request on Profound Aminos');
      },
    );
  });

  group('copyWith', () {
    test('can clear the assignee, and leaves it alone when not mentioned', () {
      final t = Ticket.tryParse(liveTicket())!;
      expect(
        t.copyWith(status: TicketStatus.closed).assigneeId,
        '9de103a8-agent',
      );
      expect(t.copyWith(assigneeId: null).assigneeId, isNull);
      expect(t.copyWith(assigneeId: 'other').assigneeId, 'other');
    });

    test('a status change updates the raw value too', () {
      final t = Ticket.tryParse(liveTicket())!;
      final closed = t.copyWith(status: TicketStatus.closed);
      expect(closed.status, TicketStatus.closed);
      expect(closed.rawStatus, 'CLOSED');
    });
  });

  group('TicketChannel', () {
    test('maps the channels seen on the live account', () {
      expect(const TicketChannel('email').label, 'Email');
      expect(const TicketChannel('messenger').label, 'Messenger');
      expect(const TicketChannel('messenger').family, ChannelFamily.chat);
      expect(const TicketChannel('phone').family, ChannelFamily.phone);
      expect(const TicketChannel('twilio-sms').label, 'SMS');
      expect(
        const TicketChannel('instagram_comment').family,
        ChannelFamily.social,
      );
      expect(const TicketChannel('').label, 'Unknown');
      expect(
        const TicketChannel('something_new').family,
        ChannelFamily.unknown,
      );
    });
  });

  test('TicketPage.hasMore follows the cursor', () {
    expect(const TicketPage(tickets: []).hasMore, isFalse);
    expect(const TicketPage(tickets: [], nextCursor: '').hasMore, isFalse);
    expect(const TicketPage(tickets: [], nextCursor: 'abc').hasMore, isTrue);
  });
}
