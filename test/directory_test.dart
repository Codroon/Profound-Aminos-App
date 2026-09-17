import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/support/domain/directory.dart';

void main() {
  group('Agent.tryParse', () {
    test('drops the literal "undefined" Richpanel splices into names', () {
      final a = Agent.tryParse({'id': '1', 'name': 'Michael undefined'})!;
      expect(a.name, 'Michael');
      expect(a.initials, 'M');
    });

    test('falls back to the email, then a generic label', () {
      expect(Agent.tryParse({'id': '1', 'email': 'k@x.com'})!.name, 'k@x.com');
      expect(Agent.tryParse({'id': '1'})!.name, 'Agent');
      expect(Agent.tryParse({'name': 'no id'}), isNull);
    });
  });

  group('Tag.tryParse', () {
    test(
      'treats Richpanel\'s "Not Available" placeholder as no description',
      () {
        expect(
          Tag.tryParse({
            'id': 't',
            'name': 'x',
            'description': 'Not Available',
          })!.description,
          isNull,
        );
        expect(
          Tag.tryParse({
            'id': 't',
            'name': 'x',
            'description': 'N/A',
          })!.description,
          isNull,
        );
        expect(
          Tag.tryParse({
            'id': 't',
            'name': 'x',
            'description': 'Refund asked',
          })!.description,
          'Refund asked',
        );
      },
    );

    test('needs both an id and a name', () {
      expect(Tag.tryParse({'id': 't'}), isNull);
      expect(Tag.tryParse({'name': 'x'}), isNull);
    });
  });
}
