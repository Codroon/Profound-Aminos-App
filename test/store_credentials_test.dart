import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/services/store_credentials.dart';

void main() {
  group('StoreCredentials.toStorage', () {
    test('maps the document fields onto the storage keys sign-in uses', () {
      final creds = StoreCredentials.toStorage({
        'wooKey': 'ck_1',
        'wooSecret': 'cs_1',
        'wooUrl': 'https://profoundaminos.com ',
        'wordPressUserName': 'mujtaba.abbas',
        'wpAppPassword': 'abcd efgh',
        'richpanelKey': ' rp_new ',
      });
      expect(creds, {
        'wooKey': 'ck_1',
        'wooSecret': 'cs_1',
        'wooUrl': 'https://profoundaminos.com',
        'wpUser': 'mujtaba.abbas',
        'wpPass': 'abcd efgh',
        'richpanelKey': 'rp_new',
        'wordPressUserName': 'mujtaba.abbas',
      });
    });

    test('a field missing from the document clears the stored value', () {
      final creds = StoreCredentials.toStorage({'wooKey': 'ck_1'});
      expect(creds['richpanelKey'], '');
      expect(creds['wpPass'], '');
      expect(creds.length, 7);
    });
  });

  group('StoreCredentials.toDocument', () {
    test('writes only the fields with a value, under the document names', () {
      final doc = StoreCredentials.toDocument({
        'wooKey': 'ck_1',
        'wooSecret': '',
        'wooUrl': null,
        'wpUser': 'mujtaba.abbas',
        'wpPass': 'abcd efgh',
        'wordPressUserName': 'mujtaba.abbas',
        'richpanelKey': ' rp_new ',
      });
      expect(doc, {
        'wooKey': 'ck_1',
        'wordPressUserName': 'mujtaba.abbas',
        'wpAppPassword': 'abcd efgh',
        'richpanelKey': 'rp_new',
      });
    });

    test('round trips through storage', () {
      const original = {
        'wooKey': 'ck_1',
        'wooSecret': 'cs_1',
        'wooUrl': 'https://profoundaminos.com',
        'wordPressUserName': 'mujtaba.abbas',
        'wpAppPassword': 'abcd efgh',
        'richpanelKey': 'rp_new',
      };
      expect(
        StoreCredentials.toDocument(StoreCredentials.toStorage(original)),
        original,
      );
    });
  });
}
