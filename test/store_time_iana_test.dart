import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/utils/store_time.dart';

/// Richpanel's reporting API takes an IANA zone; WordPress only gives us the
/// numeric offset. The fixed Etc zones bridge the two — with the sign the
/// other way round, which is the whole reason this is pinned by a test.
void main() {
  tearDown(StoreTime.reset);

  test('is null until the store offset has loaded', () {
    StoreTime.reset();
    expect(StoreTime.ianaName, isNull);
  });

  test('UTC−5 is Etc/GMT+5 — the sign inverts', () {
    StoreTime.setOffset(const Duration(hours: -5));
    expect(StoreTime.ianaName, 'Etc/GMT+5');
  });

  test('positive offsets and zero', () {
    StoreTime.setOffset(const Duration(hours: 14));
    expect(StoreTime.ianaName, 'Etc/GMT-14');
    StoreTime.setOffset(Duration.zero);
    expect(StoreTime.ianaName, 'UTC');
  });

  test('half-hour offsets have no Etc zone, so callers fall back to UTC', () {
    StoreTime.setOffset(const Duration(hours: 5, minutes: 30));
    expect(StoreTime.ianaName, isNull);
  });
}
