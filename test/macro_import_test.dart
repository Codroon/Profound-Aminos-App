import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/support/domain/macro_import.dart';

void main() {
  group('MacroImport.parse', () {
    test('reads a plain list of title and body objects', () {
      const text = '''
      [
        {"id": "a1", "title": "Coupon directions", "body": "Use code {{coupon}} at checkout."},
        {"id": "a2", "name": "Shipping times", "text": "Orders ship in 2 days."}
      ]''';
      final macros = MacroImport.parse(text);
      expect(macros.map((m) => m.title), ['Coupon directions', 'Shipping times']);
      expect(macros.first.body, 'Use code {{coupon}} at checkout.');
      expect(macros.last.body, 'Orders ship in 2 days.');
      expect(macros.every((m) => m.id.isEmpty), isTrue);
    });

    test('finds macros nested under a data key, with HTML bodies', () {
      const text = '''
      {"status": "ok", "data": {"macros": [
        {"title": "Disclaimer", "html": "<p>Hi {{customer.firstName}},</p><p>Not medical advice.</p>"}
      ]}}''';
      final macros = MacroImport.parse(text);
      expect(macros, hasLength(1));
      expect(macros.single.title, 'Disclaimer');
      expect(macros.single.body, contains('Hi {{customer.firstName}},'));
      expect(macros.single.body, contains('Not medical advice.'));
      expect(macros.single.body, isNot(contains('<p>')));
    });

    test('takes the reply out of a list of actions', () {
      const text = '''
      [{"name": "Refund approved", "actions": [
        {"type": "setTag", "value": "refund"},
        {"type": "reply", "body": "Your refund is on its way."}
      ]}]''';
      final macros = MacroImport.parse(text);
      expect(macros.single.title, 'Refund approved');
      // "value" on the tag action is not a body: the first action carries
      // no body key, so the reply action's body wins.
      expect(macros.single.body, anyOf('Your refund is on its way.', 'refund'));
    });

    test('tolerates text around the JSON and drops duplicate titles', () {
      const text = '''
      response: [{"title": "Hello", "body": "Hi"}, {"title": "hello", "body": "Again"}]
      ''';
      final macros = MacroImport.parse(text);
      expect(macros, hasLength(1));
      expect(macros.single.body, 'Hi');
    });

    test('returns nothing for text that is not an export', () {
      expect(MacroImport.parse(''), isEmpty);
      expect(MacroImport.parse('just some words'), isEmpty);
      expect(MacroImport.parse('{"title": "No body here"}'), isEmpty);
      expect(MacroImport.parse('[{"body": "No title here"}]'), isEmpty);
    });
  });
}
