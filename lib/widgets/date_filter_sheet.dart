import 'package:flutter/material.dart';

import '../core/domain/date_window.dart';
import '../core/theme/app_tokens.dart';
import '../core/utils/store_time.dart';

/// The app's one date filter: the fixed presets plus a range the user picks.
///
/// Shared so every filtering screen offers the same options — before this,
/// each feature had its own period enum with five relative presets and no way
/// to ask for a specific day.
class DateFilterSheet extends StatelessWidget {
  const DateFilterSheet._({required this.current});

  final DateWindow current;

  /// Opens the sheet and resolves to the chosen window, or null if dismissed.
  static Future<DateWindow?> show(
    BuildContext context, {
    required DateWindow current,
  }) {
    return showModalBottomSheet<DateWindow>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => DateFilterSheet._(current: current),
    );
  }

  /// Opens the range picker, then closes the sheet with the result. Dismissing
  /// the picker leaves the sheet open on the presets rather than closing both.
  Future<void> _pickCustomRange(BuildContext context) async {
    final navigator = Navigator.of(context);
    final now = StoreTime.now();
    final storeToday = DateTime(now.year, now.month, now.day);

    final picked = await showDateRangePicker(
      context: context,
      // The store's day, not the device's: an admin ahead of the store must not
      // be offered a day the store hasn't started yet.
      lastDate: storeToday,
      firstDate: DateTime(2018, 1, 1),
      initialDateRange:
          current.after == null
              ? null
              : DateTimeRange(
                start: current.after!,
                end: current.before ?? storeToday,
              ),
      helpText: 'Select date range',
    );

    if (picked == null) return;
    navigator.pop(DateWindow.custom(picked.start, picked.end));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Container(
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.symmetric(vertical: 12),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: t.textSecondary.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Filter by date',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: t.textPrimary,
                  ),
                ),
              ),
            ),
            // The presets scroll: nine of them plus a custom row is taller than
            // a bottom sheet's default ceiling on a small phone, and an
            // overflowing sheet loses its last option entirely.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...DatePreset.values.map((preset) {
                      final isSelected = current.preset == preset;
                      return ListTile(
                        onTap:
                            () => Navigator.pop(context, DateWindow.of(preset)),
                        title: Text(
                          preset.label,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                            color: isSelected ? t.primary : t.textPrimary,
                          ),
                        ),
                        trailing:
                            isSelected
                                ? Icon(Icons.check_circle, color: t.primary)
                                : null,
                      );
                    }),
                    Divider(color: t.border.withValues(alpha: 0.6), height: 1),
                    ListTile(
                      onTap: () => _pickCustomRange(context),
                      leading: Icon(
                        Icons.date_range_outlined,
                        color: current.isCustom ? t.primary : t.textSecondary,
                        size: 20,
                      ),
                      title: Text(
                        // Once a range is active the row states it, so the
                        // button's short label ("3 – 7 Sep") isn't the only
                        // place it appears.
                        current.isCustom ? current.label : 'Custom range…',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight:
                              current.isCustom
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                          color: current.isCustom ? t.primary : t.textPrimary,
                        ),
                      ),
                      trailing:
                          current.isCustom
                              ? Icon(Icons.check_circle, color: t.primary)
                              : Icon(
                                Icons.chevron_right_rounded,
                                color: t.textSecondary.withValues(alpha: 0.7),
                              ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
