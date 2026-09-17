import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../domain/directory.dart';
import 'support_sheet.dart';

/// Multi-select over the account's tags — nearly three hundred on this
/// account, so it searches, and it lists what's already applied first.
///
/// Returns the full set the admin settled on, or null if dismissed. The
/// caller diffs it against the ticket.
class TagPickerSheet extends StatefulWidget {
  const TagPickerSheet({
    super.key,
    required this.tags,
    required this.selected,
    required this.scrollController,
  });

  final List<Tag> tags;
  final Set<String> selected;
  final ScrollController scrollController;

  static Future<Set<String>?> show(
    BuildContext context, {
    required List<Tag> tags,
    required Set<String> selected,
  }) {
    return SupportSheet.showTall<Set<String>>(
      context,
      initialSize: 0.8,
      builder:
          (_, controller) => TagPickerSheet(
            tags: tags,
            selected: selected,
            scrollController: controller,
          ),
    );
  }

  @override
  State<TagPickerSheet> createState() => _TagPickerSheetState();
}

class _TagPickerSheetState extends State<TagPickerSheet> {
  late final Set<String> _selected = {...widget.selected};
  String _query = '';

  List<Tag> get _visible {
    final q = _query.toLowerCase();
    final all =
        q.isEmpty
            ? widget.tags
            : widget.tags
                .where((t) => t.name.toLowerCase().contains(q))
                .toList();
    // Applied tags first, so what's on the ticket is never buried under 280
    // others.
    final applied = all.where((t) => _selected.contains(t.id)).toList();
    final rest = all.where((t) => !_selected.contains(t.id)).toList();
    return [...applied, ...rest];
  }

  void _toggle(Tag tag) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.remove(tag.id)) _selected.add(tag.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final visible = _visible;
    final changed = !_setEquals(_selected, widget.selected);

    return SupportSheet(
      title: 'Tags',
      subtitle:
          _selected.isEmpty ? 'None applied' : '${_selected.length} applied',
      fill: true,
      trailing: TextButton(
        onPressed:
            changed
                ? () => Navigator.of(context).pop(Set<String>.of(_selected))
                : () => Navigator.of(context).pop(),
        child: Text(
          changed ? 'Apply' : 'Done',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: t.primary,
          ),
        ),
      ),
      child: Column(
        children: [
          SheetSearchField(
            hint: 'Search ${widget.tags.length} tags',
            onChanged: (q) => setState(() => _query = q.trim()),
          ),
          Expanded(
            child:
                visible.isEmpty
                    ? Center(
                      child: Text(
                        'No tag matches "$_query"',
                        style: TextStyle(color: t.textSecondary),
                      ),
                    )
                    : ListView.builder(
                      controller: widget.scrollController,
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final tag = visible[i];
                        final on = _selected.contains(tag.id);
                        return InkWell(
                          onTap: () => _toggle(tag),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.local_offer_outlined,
                                  size: 16,
                                  color: on ? t.primary : t.textSecondary,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tag.name,
                                        style: TextStyle(
                                          fontSize: 14.5,
                                          fontWeight:
                                              on
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                          color: on ? t.primary : t.textPrimary,
                                        ),
                                      ),
                                      if (tag.description != null &&
                                          tag.description!.isNotEmpty)
                                        Text(
                                          tag.description!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: t.textSecondary,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 150),
                                  child:
                                      on
                                          ? Icon(
                                            Icons.check_circle,
                                            key: const ValueKey('on'),
                                            color: t.primary,
                                            size: 20,
                                          )
                                          : Icon(
                                            Icons.circle_outlined,
                                            key: const ValueKey('off'),
                                            color: t.border,
                                            size: 20,
                                          ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
          ),
        ],
      ),
    );
  }

  static bool _setEquals(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}
