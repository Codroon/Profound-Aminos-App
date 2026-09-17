import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/support/domain/ticket_status.dart';

/// Status used to be six sets of string literals scattered across the support
/// feature, and the detail screen threw a Flutter assertion whenever a ticket
/// arrived in a state its hardcoded dropdown didn't know about. These tests pin
/// the behaviour that replaced it.
void main() {
  group('TicketStatus.fromApi', () {
    test('parses the three Richpanel states, case-insensitively', () {
      expect(TicketStatus.fromApi('OPEN'), TicketStatus.open);
      expect(TicketStatus.fromApi('open'), TicketStatus.open);
      expect(TicketStatus.fromApi('SNOOZED'), TicketStatus.snoozed);
      expect(TicketStatus.fromApi('snoozed'), TicketStatus.snoozed);
      expect(TicketStatus.fromApi('CLOSED'), TicketStatus.closed);
      expect(TicketStatus.fromApi(' Closed '), TicketStatus.closed);
    });

    test('folds legacy Gorgias states onto their nearest equivalent', () {
      // Tickets cached before the migration still render sensibly.
      expect(TicketStatus.fromApi('pending'), TicketStatus.open);
      expect(TicketStatus.fromApi('spam'), TicketStatus.closed);
      expect(TicketStatus.fromApi('resolved'), TicketStatus.closed);
    });

    test('falls back to unknown instead of throwing', () {
      expect(TicketStatus.fromApi(null), TicketStatus.unknown);
      expect(TicketStatus.fromApi(''), TicketStatus.unknown);
      expect(TicketStatus.fromApi('something_new'), TicketStatus.unknown);
    });
  });

  group('writing back', () {
    test('sends uppercase values', () {
      expect(TicketStatus.open.apiValue, 'OPEN');
      expect(TicketStatus.snoozed.apiValue, 'SNOOZED');
      expect(TicketStatus.closed.apiValue, 'CLOSED');
    });

    test(
      'unknown cannot be written, so it can never silently reopen a ticket',
      () {
        expect(() => TicketStatus.unknown.apiValue, throwsStateError);
        expect(TicketStatus.unknown.canBeSet, isFalse);
        expect(TicketStatus.open.canBeSet, isTrue);
      },
    );
  });

  group('UI surfaces', () {
    test('every status has a label, including unknown', () {
      for (final s in TicketStatus.values) {
        expect(s.label, isNotEmpty);
      }
    });

    test('unknown is offered neither for selection nor as a filter', () {
      expect(TicketStatus.selectable, isNot(contains(TicketStatus.unknown)));
      expect(TicketStatus.filters, isNot(contains(TicketStatus.unknown)));
    });

    test('filters lead with "All" (null)', () {
      expect(TicketStatus.filters.first, isNull);
      expect(TicketStatus.filters.length, TicketStatus.selectable.length + 1);
    });
  });
}
