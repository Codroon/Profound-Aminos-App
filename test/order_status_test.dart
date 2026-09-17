import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/domain/order_status.dart';

/// Order status drives a live write to the store, so the mapping matters more
/// than most: sending the wrong slug either fails outright or moves a real
/// customer's order into a state nobody chose.
void main() {
  group('OrderStatus.fromApi', () {
    test('parses every core WooCommerce status', () {
      expect(OrderStatus.fromApi('pending'), OrderStatus.pending);
      expect(OrderStatus.fromApi('processing'), OrderStatus.processing);
      expect(OrderStatus.fromApi('on-hold'), OrderStatus.onHold);
      expect(OrderStatus.fromApi('completed'), OrderStatus.completed);
      expect(OrderStatus.fromApi('cancelled'), OrderStatus.cancelled);
      expect(OrderStatus.fromApi('refunded'), OrderStatus.refunded);
      expect(OrderStatus.fromApi('failed'), OrderStatus.failed);
    });

    test('tolerates the on-hold spellings that appear in the wild', () {
      // WooCommerce sends "on-hold"; caches and hand-written code often don't.
      for (final v in [
        'on-hold',
        'on_hold',
        'onhold',
        'ON-HOLD',
        ' On-Hold ',
      ]) {
        expect(OrderStatus.fromApi(v), OrderStatus.onHold, reason: v);
      }
    });

    test('accepts the American spelling of cancelled', () {
      expect(OrderStatus.fromApi('canceled'), OrderStatus.cancelled);
    });

    test('plugin-defined statuses become unknown, not a wrong guess', () {
      expect(OrderStatus.fromApi('awaiting-shipment'), OrderStatus.unknown);
      expect(OrderStatus.fromApi(null), OrderStatus.unknown);
      expect(OrderStatus.fromApi(''), OrderStatus.unknown);
    });
  });

  group('writing back', () {
    test('round-trips through the exact WooCommerce slug', () {
      for (final s in OrderStatus.selectable) {
        expect(OrderStatus.fromApi(s.apiValue), s);
      }
    });

    test('on-hold keeps its hyphen', () {
      // The single most likely thing to silently break a status write.
      expect(OrderStatus.onHold.apiValue, 'on-hold');
    });

    test('unknown refuses to be written', () {
      expect(() => OrderStatus.unknown.apiValue, throwsStateError);
      expect(OrderStatus.unknown.canBeSet, isFalse);
    });
  });

  group('UI contract', () {
    test('destructive transitions require confirmation', () {
      expect(OrderStatus.refunded.needsConfirmation, isTrue);
      expect(OrderStatus.cancelled.needsConfirmation, isTrue);
      expect(OrderStatus.failed.needsConfirmation, isTrue);
    });

    test('routine transitions do not', () {
      expect(OrderStatus.processing.needsConfirmation, isFalse);
      expect(OrderStatus.completed.needsConfirmation, isFalse);
      expect(OrderStatus.onHold.needsConfirmation, isFalse);
      expect(OrderStatus.pending.needsConfirmation, isFalse);
    });

    test('tones group sensibly for colour coding', () {
      expect(OrderStatus.completed.tone, StatusTone.positive);
      expect(OrderStatus.processing.tone, StatusTone.progress);
      expect(OrderStatus.pending.tone, StatusTone.waiting);
      expect(OrderStatus.onHold.tone, StatusTone.waiting);
      expect(OrderStatus.refunded.tone, StatusTone.danger);
      expect(OrderStatus.unknown.tone, StatusTone.neutral);
    });

    test('every status has a label and a pill-sized short label', () {
      for (final s in OrderStatus.values) {
        expect(s.label, isNotEmpty);
        expect(s.shortLabel, isNotEmpty);
        expect(s.shortLabel.length, lessThanOrEqualTo(s.label.length));
      }
      // "Pending payment" is too long for a pill.
      expect(OrderStatus.pending.shortLabel, 'Pending');
    });

    test('unknown is never offered as a choice', () {
      expect(OrderStatus.selectable, isNot(contains(OrderStatus.unknown)));
      expect(OrderStatus.selectable.length, OrderStatus.values.length - 1);
    });
  });
}
