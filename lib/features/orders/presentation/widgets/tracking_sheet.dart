import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../widgets/labeled_field.dart';
import '../../domain/order_detail.dart';
import 'order_sheet.dart';

/// Add a tracking number. Returns the entry to create, or null.
///
/// The carrier comes from the store's own list (the tracking plugin builds
/// the tracking link from it), with a custom carrier as the fallback for
/// anything not listed.
class TrackingSheet extends StatefulWidget {
  const TrackingSheet({super.key, required this.providers});

  final Future<List<TrackingProvider>> providers;

  static Future<NewTracking?> show(
    BuildContext context, {
    required Future<List<TrackingProvider>> providers,
  }) {
    return OrderSheet.show<NewTracking>(
      context,
      builder: (_) => TrackingSheet(providers: providers),
    );
  }

  @override
  State<TrackingSheet> createState() => _TrackingSheetState();
}

class _TrackingSheetState extends State<TrackingSheet> {
  final _search = TextEditingController();
  final _number = TextEditingController();
  final _customName = TextEditingController();
  final _customUrl = TextEditingController();

  List<TrackingProvider> _all = const [];
  bool _loadingProviders = true;
  TrackingProvider? _selected;
  bool _custom = false;
  DateTime _date = DateTime.now();
  bool _markCompleted = false;

  @override
  void initState() {
    super.initState();
    widget.providers.then((list) {
      if (!mounted) return;
      setState(() {
        // A store with no carriers configured in its tracking plugin still
        // ships with someone; offer the usual ones.
        _all = list.isEmpty ? TrackingProvider.common : list;
        _loadingProviders = false;
      });
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _number.dispose();
    _customName.dispose();
    _customUrl.dispose();
    super.dispose();
  }

  List<TrackingProvider> get _matches {
    final q = _search.text.trim().toLowerCase();
    // A short list needs no searching: show it all.
    if (q.isEmpty) return _all.length <= 8 ? _all : const [];
    return _all
        .where(
          (p) =>
              p.name.toLowerCase().contains(q) ||
              p.slug.toLowerCase().contains(q),
        )
        .take(6)
        .toList();
  }

  bool get _ready =>
      _number.text.trim().isNotEmpty &&
      (_custom ? _customName.text.trim().isNotEmpty : _selected != null);

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 60)),
      lastDate: DateTime.now().add(const Duration(days: 7)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  void _submit() {
    Navigator.of(context).pop(
      NewTracking(
        number: _number.text.trim(),
        // The app's own carriers go to the plugin as custom ones, with the
        // tracking link already filled in.
        providerSlug: _custom || _selected!.builtIn ? null : _selected!.slug,
        customProvider:
            _custom
                ? _customName.text.trim()
                : (_selected!.builtIn ? _selected!.name : null),
        customUrl:
            _custom
                ? (_customUrl.text.trim().isNotEmpty
                    ? _customUrl.text.trim()
                    : null)
                : (_selected!.builtIn
                    ? _selected!.linkFor(_number.text.trim())
                    : null),
        dateShipped: _date,
        markCompleted: _markCompleted,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return OrderSheet(
      title: 'Add tracking',
      subtitle: 'The customer sees this on the order and in emails',
      primaryLabel: 'Add tracking',
      onPrimary: _ready ? _submit : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_custom) ...[
            if (_selected == null) ...[
              LabeledField(
                label: 'Carrier',
                controller: _search,
                hint:
                    _loadingProviders
                        ? 'Loading carriers…'
                        : 'Search, e.g. USPS',
                enabled: !_loadingProviders,
                onChanged: (_) => setState(() {}),
                suffix:
                    _search.text.isEmpty
                        ? const Icon(Icons.search_rounded)
                        : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(_search.clear),
                        ),
              ),
              if (_matches.isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final p in _matches)
                        InkWell(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            FocusScope.of(context).unfocus();
                            setState(() => _selected = p);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    p.name,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: t.textPrimary,
                                    ),
                                  ),
                                ),
                                if (p.country != null)
                                  Text(
                                    p.country!,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: t.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ] else if (_search.text.trim().isNotEmpty &&
                  !_loadingProviders) ...[
                const SizedBox(height: 6),
                Text(
                  'No carrier matches. Add it as a custom carrier below.',
                  style: TextStyle(fontSize: 12.5, color: t.textSecondary),
                ),
              ],
            ] else
              _SelectedCarrier(
                provider: _selected!,
                onChange:
                    () => setState(() {
                      _selected = null;
                      _search.clear();
                    }),
              ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed:
                    () => setState(() {
                      _custom = true;
                      _selected = null;
                    }),
                style: TextButton.styleFrom(
                  foregroundColor: t.primary,
                  padding: EdgeInsets.zero,
                  textStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('Carrier not listed? Add a custom one'),
              ),
            ),
          ] else ...[
            LabeledField(
              label: 'Carrier name',
              controller: _customName,
              hint: 'e.g. Local courier',
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            LabeledField(
              label: 'Tracking link (optional)',
              controller: _customUrl,
              hint: 'https://…/track/{tracking_number}',
              keyboardType: TextInputType.url,
            ),
            if (_all.isNotEmpty) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _custom = false),
                  style: TextButton.styleFrom(
                    foregroundColor: t.primary,
                    padding: EdgeInsets.zero,
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('Pick from the carrier list instead'),
                ),
              ),
            ],
          ],
          const SizedBox(height: 14),
          LabeledField(
            label: 'Tracking number',
            controller: _number,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.event_rounded, size: 20, color: t.textSecondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Shipped ${DateFormat('d MMM yyyy').format(_date)}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: t.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    'Change',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: t.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          LabeledSwitch(
            label: 'Mark order as completed',
            detail: 'Sends the completed email with the tracking in it',
            value: _markCompleted,
            onChanged: (v) => setState(() => _markCompleted = v),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _SelectedCarrier extends StatelessWidget {
  const _SelectedCarrier({required this.provider, required this.onChange});

  final TrackingProvider provider;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Carrier',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: t.textSecondary,
          ),
        ),
        const SizedBox(height: 7),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.primary.withValues(alpha: 0.6)),
          ),
          child: Row(
            children: [
              Icon(Icons.local_shipping_outlined, size: 20, color: t.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  provider.country == null
                      ? provider.name
                      : '${provider.name} · ${provider.country}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: t.textPrimary,
                  ),
                ),
              ),
              TextButton(
                onPressed: onChange,
                style: TextButton.styleFrom(
                  foregroundColor: t.primary,
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('Change'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
