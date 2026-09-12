import 'package:flutter/material.dart';

import '../core/domain/date_window.dart';
import '../core/theme/app_tokens.dart';
import 'date_filter_sheet.dart';

/// The control that opens the app's shared date filter.
///
/// One pill everywhere, so the filter looks and behaves the same on every card
/// — and so a card gains "Yesterday" and custom ranges simply by using it. The
/// cards that used a row of chips could never offer a custom range at all, and
/// adding presets to them meant adding chips nobody could fit on screen.
class DateFilterPill extends StatelessWidget {
  const DateFilterPill({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final DateWindow selected;
  final ValueChanged<DateWindow> onChanged;

  Future<void> _pick(BuildContext context) async {
    final picked = await DateFilterSheet.show(context, current: selected);
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Semantics(
      button: true,
      label: 'Date filter, ${selected.label}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _pick(context),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: t.background,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: t.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.event_outlined, size: 16, color: t.textSecondary),
                const SizedBox(width: 6),
                Text(
                  selected.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: t.textPrimary,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: t.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
