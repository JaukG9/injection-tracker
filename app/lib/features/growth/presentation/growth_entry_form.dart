import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../../data/local/database/app_database.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/services/growth_math.dart';
import '../../../domain/services/unit_converter.dart';

/// The height, weight, date and notes fields, shared by the "log" card on the
/// Growth screen and the "edit" sheet, so both validate identically and a
/// corrected measurement is entered exactly the way it was first entered.
class GrowthEntryFields extends StatelessWidget {
  const GrowthEntryFields({
    super.key,
    required this.height,
    required this.weight,
    required this.notes,
    required this.measuredAt,
    required this.onPickDate,
    required this.units,
    this.heightError,
    this.weightError,
    this.autofocus = false,
  });

  final TextEditingController height;
  final TextEditingController weight;
  final TextEditingController notes;
  final DateTime measuredAt;
  final VoidCallback onPickDate;
  final UnitSystem units;
  final String? heightError;
  final String? weightError;
  final bool autofocus;

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('MMM d, yyyy');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: height,
                autofocus: autofocus,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Height (${UnitConverter.heightUnitLabel(units)})',
                  errorText: heightError,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: weight,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Weight (${UnitConverter.weightUnitLabel(units)})',
                  errorText: weightError,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: notes,
          decoration: const InputDecoration(labelText: 'Notes (optional)'),
        ),
        const SizedBox(height: 6),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: const Text('Date measured'),
          subtitle: Text(
            isSameDay(measuredAt, DateTime.now())
                ? 'Today (${df.format(measuredAt)})'
                : df.format(measuredAt),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onPickDate,
        ),
      ],
    );
  }
}

/// A parsed, validated measurement ready to store.
class GrowthEntryValues {
  const GrowthEntryValues({this.heightCm, this.weightKg});
  final double? heightCm;
  final double? weightKg;
}

/// What went wrong, per field, so the errors land under the right input.
class GrowthEntryErrors {
  const GrowthEntryErrors({this.height, this.weight, this.form});
  final String? height;
  final String? weight;

  /// An error about the entry as a whole, e.g. neither field filled in.
  final String? form;

  bool get isEmpty => height == null && weight == null && form == null;
}

/// Parses and sanity-checks the two measurement fields.
///
/// Blank fields are allowed (an entry can be height only, or weight only) but
/// an entry with neither is rejected, as is anything outside the plausible
/// range, which is nearly always a typo or the wrong unit.
({GrowthEntryValues? values, GrowthEntryErrors errors}) parseGrowthEntry({
  required String heightText,
  required String weightText,
  required UnitSystem units,
}) {
  String? heightError;
  String? weightError;
  double? heightCm;
  double? weightKg;

  final h = heightText.trim();
  if (h.isNotEmpty) {
    final parsed = double.tryParse(h);
    if (parsed == null || parsed <= 0) {
      heightError = 'Enter a number above zero';
    } else {
      final cm = UnitConverter.heightToCm(parsed, units);
      if (!GrowthLimits.heightIsPlausible(cm)) {
        heightError = 'That looks out of range. Check the '
            '${UnitConverter.heightUnitLabel(units)} value.';
      } else {
        heightCm = cm;
      }
    }
  }

  final w = weightText.trim();
  if (w.isNotEmpty) {
    final parsed = double.tryParse(w);
    if (parsed == null || parsed <= 0) {
      weightError = 'Enter a number above zero';
    } else {
      final kg = UnitConverter.weightToKg(parsed, units);
      if (!GrowthLimits.weightIsPlausible(kg)) {
        weightError = 'That looks out of range. Check the '
            '${UnitConverter.weightUnitLabel(units)} value.';
      } else {
        weightKg = kg;
      }
    }
  }

  if (heightError != null || weightError != null) {
    return (
      values: null,
      errors: GrowthEntryErrors(height: heightError, weight: weightError),
    );
  }
  if (heightCm == null && weightKg == null) {
    return (
      values: null,
      errors: const GrowthEntryErrors(form: 'Enter a height, a weight, or both.'),
    );
  }
  return (
    values: GrowthEntryValues(heightCm: heightCm, weightKg: weightKg),
    errors: const GrowthEntryErrors(),
  );
}

/// Opens the editor for an existing measurement. Returns true if it was saved.
///
/// Editing writes over the same row, so the entry keeps its place in the
/// history and everything derived from it (BMI, growth velocity, the trend
/// chart, percentiles) simply recomputes from the corrected numbers.
Future<bool> editGrowthEntry(
  BuildContext context,
  WidgetRef ref,
  GrowthEntryRow entry,
) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _EditGrowthEntrySheet(entry: entry),
  );
  return saved ?? false;
}

class _EditGrowthEntrySheet extends ConsumerStatefulWidget {
  const _EditGrowthEntrySheet({required this.entry});

  final GrowthEntryRow entry;

  @override
  ConsumerState<_EditGrowthEntrySheet> createState() =>
      _EditGrowthEntrySheetState();
}

class _EditGrowthEntrySheetState extends ConsumerState<_EditGrowthEntrySheet> {
  late final TextEditingController _height;
  late final TextEditingController _weight;
  late final TextEditingController _notes;

  /// The text each field started with. A field the user did not touch keeps its
  /// stored value exactly, rather than being rewritten from the one-decimal
  /// figure on screen: in imperial units that rounding would nudge the reading
  /// by a fraction every time the sheet was opened and saved.
  late final String _initialHeightText;
  late final String _initialWeightText;

  late DateTime _measuredAt;
  GrowthEntryErrors _errors = const GrowthEntryErrors();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final units = ref.read(activeUnitSystemProvider);
    final e = widget.entry;
    _height = TextEditingController(
      text: e.heightCm == null
          ? ''
          : _trim(UnitConverter.heightFromCm(e.heightCm!, units)),
    );
    _weight = TextEditingController(
      text: e.weightKg == null
          ? ''
          : _trim(UnitConverter.weightFromKg(e.weightKg!, units)),
    );
    _notes = TextEditingController(text: e.notes ?? '');
    _initialHeightText = _height.text;
    _initialWeightText = _weight.text;
    _measuredAt = e.measuredAt;
  }

  /// One decimal is the precision measurements are taken at; trailing ".0" is
  /// noise in an input the user is about to retype.
  static String _trim(double v) {
    final s = v.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  @override
  void dispose() {
    _height.dispose();
    _weight.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _measuredAt.isAfter(now) ? now : _measuredAt,
      firstDate: DateTime(now.year - 100),
      lastDate: now,
    );
    if (picked == null) return;
    setState(() {
      // Keep the original time so same-day entries hold their order.
      _measuredAt = DateTime(picked.year, picked.month, picked.day,
          _measuredAt.hour, _measuredAt.minute);
    });
  }

  Future<void> _save() async {
    final units = ref.read(activeUnitSystemProvider);
    final parsed = parseGrowthEntry(
      heightText: _height.text,
      weightText: _weight.text,
      units: units,
    );
    if (parsed.values == null) {
      setState(() => _errors = parsed.errors);
      return;
    }
    setState(() {
      _errors = const GrowthEntryErrors();
      _saving = true;
    });
    final notes = _notes.text.trim();
    final untouchedHeight = _height.text.trim() == _initialHeightText.trim();
    final untouchedWeight = _weight.text.trim() == _initialWeightText.trim();
    await ref.read(growthRepositoryProvider).update(
          widget.entry.id,
          measuredAt: _measuredAt,
          heightCm: untouchedHeight
              ? widget.entry.heightCm
              : parsed.values!.heightCm,
          weightKg: untouchedWeight
              ? widget.entry.weightKg
              : parsed.values!.weightKg,
          notes: notes.isEmpty ? null : notes,
        );
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final units = ref.watch(activeUnitSystemProvider);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Edit measurement',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                'Correct a typo or update the date. The charts and statistics '
                'update straight away.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              const SizedBox(height: 16),
              GrowthEntryFields(
                height: _height,
                weight: _weight,
                notes: _notes,
                measuredAt: _measuredAt,
                onPickDate: _pickDate,
                units: units,
                heightError: _errors.height,
                weightError: _errors.weight,
                autofocus: true,
              ),
              if (_errors.form != null) ...[
                const SizedBox(height: 8),
                Text(_errors.form!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _saving ? null : () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: const Text('Save changes'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
