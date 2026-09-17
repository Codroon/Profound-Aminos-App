import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/domain/date_window.dart';
import 'package:woo_management_app/core/utils/store_time.dart';

/// The filter windows are the one place the store's clock and the device's
/// clock are guaranteed to disagree, and both bugs this file guards against
/// have already happened in the app.
void main() {
  tearDown(StoreTime.reset);

  test('a preset resolves its bounds on read, not at construction', () {
    // Constructed while StoreTime still answers from the device clock, which is
    // what happens on a cold start before the store's offset has loaded.
    StoreTime.setOffset(const Duration(hours: 14));
    const today = DateWindow.of(DatePreset.today);
    final beforeOffsetLoaded = today.after;

    // The real offset lands a moment later. 14h and -11h are always more than a
    // day apart, so the store's calendar day certainly changed.
    StoreTime.setOffset(const Duration(hours: -11));

    expect(
      today.after,
      isNot(beforeOffsetLoaded),
      reason:
          'a window frozen at construction keeps querying the wrong day — '
          'the shipping tab came back empty exactly this way',
    );
    final now = StoreTime.now();
    expect(today.after, DateTime(now.year, now.month, now.day));
  });

  test('yesterday stops one second before today starts', () {
    StoreTime.setOffset(const Duration(hours: -5));
    const today = DateWindow.of(DatePreset.today);
    const yesterday = DateWindow.of(DatePreset.yesterday);

    // `before` is inclusive in WooCommerce, so an order placed at 00:00:00
    // today must not be counted as yesterday's.
    expect(yesterday.before, today.after!.subtract(const Duration(seconds: 1)));
    expect(yesterday.after, today.after!.subtract(const Duration(days: 1)));
  });

  test('open-ended presets leave the upper bound unset', () {
    StoreTime.setOffset(const Duration(hours: -5));
    expect(const DateWindow.of(DatePreset.today).before, isNull);
    expect(const DateWindow.of(DatePreset.thisWeek).before, isNull);
    expect(const DateWindow.of(DatePreset.allTime).after, isNull);
    expect(const DateWindow.of(DatePreset.allTime).before, isNull);
  });

  test('a custom range covers whole days and stays fixed', () {
    StoreTime.setOffset(const Duration(hours: -5));
    final year = StoreTime.now().year;
    final window = DateWindow.custom(
      DateTime(year, 9, 3),
      DateTime(year, 9, 7),
    );

    expect(window.after, DateTime(year, 9, 3));
    expect(window.before, DateTime(year, 9, 7, 23, 59, 59));
    expect(window.isCustom, isTrue);
    expect(window.label, '3 to 7 Sep');

    // Unlike a preset, these are days the user named: they don't move when the
    // store's offset does.
    StoreTime.setOffset(const Duration(hours: 14));
    expect(window.after, DateTime(year, 9, 3));
  });

  test('a single-day range is that whole day', () {
    StoreTime.setOffset(const Duration(hours: -5));
    final year = StoreTime.now().year;
    final day = DateTime(year, 9, 3);
    final window = DateWindow.custom(day, day);

    expect(window.after, DateTime(year, 9, 3));
    expect(window.before, DateTime(year, 9, 3, 23, 59, 59));
    expect(window.label, '3 Sep');
  });

  test('a range spanning two months names both of them', () {
    StoreTime.setOffset(const Duration(hours: -5));
    final year = StoreTime.now().year;
    final window = DateWindow.custom(
      DateTime(year, 8, 28),
      DateTime(year, 9, 3),
    );

    expect(window.label, '28 Aug to 3 Sep');
  });

  test('a range spanning years keeps the years', () {
    StoreTime.setOffset(const Duration(hours: -5));
    final year = StoreTime.now().year;
    final window = DateWindow.custom(
      DateTime(year - 1, 12, 28),
      DateTime(year, 1, 3),
    );

    expect(window.label, '28 Dec ${year - 1} to 3 Jan $year');
  });

  test('trailing presets run from midnight up to now', () {
    StoreTime.setOffset(const Duration(hours: -5));
    final now = StoreTime.now();
    final midnight = DateTime(now.year, now.month, now.day);

    // These carry the Top Products / orders-card vocabulary into the shared
    // set. They end at "now", so the upper bound stays open.
    expect(
      const DateWindow.of(DatePreset.lastWeek).after,
      midnight.subtract(const Duration(days: 7)),
    );
    expect(const DateWindow.of(DatePreset.lastWeek).before, isNull);

    expect(
      const DateWindow.of(DatePreset.lastMonth).after,
      DateTime(now.year, now.month - 1, now.day),
    );
    expect(
      const DateWindow.of(DatePreset.lastYear).after,
      DateTime(now.year - 1, now.month, now.day),
    );
  });

  test('this-week and last-week are different windows', () {
    StoreTime.setOffset(const Duration(hours: -5));
    // "This Week" runs from Monday; "Last Week" is the trailing seven days.
    // Conflating them was the change this vocabulary exists to avoid.
    expect(
      const DateWindow.of(DatePreset.thisWeek).after,
      isNot(const DateWindow.of(DatePreset.lastWeek).after),
      skip:
          StoreTime.now().weekday == DateTime.monday
              ? 'on a Monday the two windows legitimately coincide'
              : null,
    );
  });

  group('previous', () {
    test('covers the same elapsed span, ending where this one starts', () {
      StoreTime.setOffset(const Duration(hours: -5));
      const today = DateWindow.of(DatePreset.today);
      final previous = today.previous!;

      // Not "all of yesterday": today so far against yesterday's same hours.
      // Whole-day snapping here would flatter every morning and shame every
      // evening.
      expect(previous.before, today.after);

      // Compared with a tolerance deliberately: `previous` resolves
      // StoreTime.now() when it is read, and this expectation resolves it
      // again a moment later. Demanding an exact match asks both calls to land
      // in the same instant, which is a coin toss, not a property of the code.
      final elapsed = StoreTime.now().difference(today.after!);
      expect(
        previous.before!.difference(previous.after!).inMilliseconds,
        closeTo(elapsed.inMilliseconds, 2000),
      );
      expect(previous.label, 'Yesterday');
    });

    test('a custom range steps back by its own length', () {
      StoreTime.setOffset(const Duration(hours: -5));
      final year = StoreTime.now().year;
      final window = DateWindow.custom(
        DateTime(year, 9, 3),
        DateTime(year, 9, 9),
      );
      final previous = window.previous!;

      expect(previous.before, window.after);
      expect(
        previous.before!.difference(previous.after!),
        window.before!.difference(window.after!),
      );
      expect(previous.label, 'Previous period');
    });

    test('all time has nothing before it', () {
      StoreTime.setOffset(const Duration(hours: -5));
      expect(const DateWindow.of(DatePreset.allTime).previous, isNull);
    });
  });

  test('presets compare equal so a re-pick is a no-op', () {
    expect(
      const DateWindow.of(DatePreset.today),
      const DateWindow.of(DatePreset.today),
    );
    expect(
      const DateWindow.of(DatePreset.today),
      isNot(const DateWindow.of(DatePreset.yesterday)),
    );
  });
}
