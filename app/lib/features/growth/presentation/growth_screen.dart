import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../../app/theme/clinical_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/status_widgets.dart';
import '../../../data/local/database/app_database.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/services/growth_math.dart';
import '../../../domain/services/growth_reference.dart';
import '../../../domain/services/unit_converter.dart';
import '../../charts/presentation/growth_trend_chart.dart';
import 'growth_chart_screen.dart';
import 'growth_entry_form.dart';

class GrowthScreen extends ConsumerStatefulWidget {
  const GrowthScreen({super.key});

  @override
  ConsumerState<GrowthScreen> createState() => _GrowthScreenState();
}

class _GrowthScreenState extends ConsumerState<GrowthScreen> {
  final _height = TextEditingController();
  final _weight = TextEditingController();
  final _notes = TextEditingController();

  /// When the measurement was taken. Defaults to today, but can be backdated
  /// so past measurements land in the right spot on the chart and history.
  DateTime _measuredAt = DateTime.now();
  GrowthEntryErrors _errors = const GrowthEntryErrors();

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _measuredAt,
      firstDate: DateTime(now.year - 100),
      lastDate: now,
    );
    if (picked == null) return;
    setState(() {
      // Keep the current time of day so entries on the same date stay ordered.
      _measuredAt = DateTime(
          picked.year, picked.month, picked.day, now.hour, now.minute);
    });
  }

  @override
  void dispose() {
    _height.dispose();
    _weight.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _log(UnitSystem units) async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    final parsed = parseGrowthEntry(
      heightText: _height.text,
      weightText: _weight.text,
      units: units,
    );
    if (parsed.values == null) {
      setState(() => _errors = parsed.errors);
      return;
    }
    await ref.read(growthRepositoryProvider).add(
          profileId: profileId,
          measuredAt: _measuredAt,
          heightCm: parsed.values!.heightCm,
          weightKg: parsed.values!.weightKg,
          notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        );
    _height.clear();
    _weight.clear();
    _notes.clear();
    if (!mounted) return;
    setState(() {
      _errors = const GrowthEntryErrors();
      // Reset to today so the next entry doesn't silently reuse an old date.
      _measuredAt = DateTime.now();
    });
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final units = ref.watch(activeUnitSystemProvider);
    final entries = ref.watch(growthEntriesProvider).value ?? const [];
    final df = DateFormat('MMM d, yyyy');

    // Velocity is computed over chronological order.
    final chrono = [...entries].reversed.toList();
    final samples = chrono
        .map((e) => GrowthSample(
              date: e.measuredAt,
              heightCm: e.heightCm,
              weightKg: e.weightKg,
            ))
        .toList();
    final velocities = GrowthMath.velocitySeries(samples);
    final velocityById = <String, GrowthVelocity?>{
      for (var i = 0; i < chrono.length; i++) chrono[i].id: velocities[i],
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Growth Tracker')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            title: 'Log Height & Weight',
            leading: const Icon(Icons.straighten),
            child: Column(
              children: [
                GrowthEntryFields(
                  height: _height,
                  weight: _weight,
                  notes: _notes,
                  measuredAt: _measuredAt,
                  onPickDate: _pickDate,
                  units: units,
                  heightError: _errors.height,
                  weightError: _errors.weight,
                ),
                if (_errors.form != null) ...[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_errors.form!,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error)),
                  ),
                ],
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () => _log(units),
                  child: const Text('Log measurement'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _PercentileEntryCard(),
          if (entries.length >= 2) ...[
            const SizedBox(height: 16),
            AppCard(
              title: 'Growth Chart',
              leading: const Icon(Icons.show_chart),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Height (${UnitConverter.heightUnitLabel(units)})',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: theme.colorScheme.outline)),
                  const SizedBox(height: 8),
                  GrowthTrendChart(
                    points: [
                      for (final e in chrono)
                        if (e.heightCm != null)
                          TrendPoint(e.measuredAt,
                              UnitConverter.heightFromCm(e.heightCm!, units)),
                    ],
                    color: context.clinical.chartLine,
                    unitLabel: UnitConverter.heightUnitLabel(units),
                  ),
                  const SizedBox(height: 20),
                  Text('Weight (${UnitConverter.weightUnitLabel(units)})',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: theme.colorScheme.outline)),
                  const SizedBox(height: 8),
                  GrowthTrendChart(
                    points: [
                      for (final e in chrono)
                        if (e.weightKg != null)
                          TrendPoint(e.measuredAt,
                              UnitConverter.weightFromKg(e.weightKg!, units)),
                    ],
                    color: context.clinical.chartLineSecondary,
                    unitLabel: UnitConverter.weightUnitLabel(units),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          AppCard(
            title: 'Growth History',
            leading: const Icon(Icons.trending_up),
            child: entries.isEmpty
                ? const EmptyState(
                    message: 'No measurements yet.',
                    icon: Icons.show_chart,
                  )
                : Column(
                    children: [
                      for (final e in entries)
                        _GrowthTile(
                          dateLabel: df.format(e.measuredAt),
                          heightCm: e.heightCm,
                          weightKg: e.weightKg,
                          units: units,
                          velocity: velocityById[e.id],
                          notes: e.notes,
                          onEdit: () => _edit(e),
                          onDelete: () => _delete(e),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _edit(GrowthEntryRow entry) async {
    final saved = await editGrowthEntry(context, ref, entry);
    if (!saved || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Measurement updated')));
  }

  Future<void> _delete(GrowthEntryRow entry) async {
    final repo = ref.read(growthRepositoryProvider);
    await repo.delete(entry.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Measurement deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => repo.restore(entry),
        ),
      ));
  }
}

/// Entry point to the percentile charts, showing the latest height percentile
/// inline when one can be worked out so the card is useful at a glance.
class _PercentileEntryCard extends ConsumerWidget {
  const _PercentileEntryCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final profile = ref.watch(activeProfileProvider);
    final reference = ref.watch(activeGrowthReferenceProvider);
    final entries = ref.watch(growthEntriesProvider).value ?? const [];
    final tables = ref.watch(growthReferenceTablesProvider(reference)).value;

    final dob = profile?.dateOfBirth;
    final sex = Sex.fromName(profile?.sex);

    PercentileResult? latest;
    if (tables != null && dob != null && sex != Sex.unspecified) {
      for (final e in entries) {
        if (e.heightCm == null) continue;
        final age = ageInMonths(dob, e.measuredAt);
        if (age < 0) continue;
        latest = tables.evaluate(
          chart: GrowthChartType.heightForAge,
          sex: sex,
          ageMonths: age,
          value: e.heightCm!,
        );
        if (latest != null) break; // entries are newest first
      }
    }

    final needsSetup = dob == null || sex == Sex.unspecified;

    return AppCard(
      title: 'Percentiles & growth charts',
      leading: const Icon(Icons.insights_outlined),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (latest != null) ...[
            Text(
              'Height: ${latest.percentileLabel}',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              '${latest.bandLabel} on the ${reference.label} chart',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ] else
            Text(
              needsSetup
                  ? 'Add a date of birth and sex to your profile to see height '
                      'percentiles from the WHO and CDC growth charts.'
                  : 'Log a height to see where it sits on the WHO and CDC '
                      'growth charts.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const GrowthChartScreen(),
              ),
            ),
            icon: const Icon(Icons.stacked_line_chart),
            label: const Text('Open growth charts'),
          ),
        ],
      ),
    );
  }
}

class _GrowthTile extends StatelessWidget {
  const _GrowthTile({
    required this.dateLabel,
    required this.heightCm,
    required this.weightKg,
    required this.units,
    required this.velocity,
    required this.notes,
    required this.onEdit,
    required this.onDelete,
  });

  final String dateLabel;
  final double? heightCm;
  final double? weightKg;
  final UnitSystem units;
  final GrowthVelocity? velocity;
  final String? notes;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bmi = GrowthMath.bmi(heightCm: heightCm, weightKg: weightKg);
    final parts = <String>[
      if (heightCm != null) UnitConverter.formatHeight(heightCm!, units),
      if (weightKg != null) UnitConverter.formatWeight(weightKg!, units),
    ];

    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(dateLabel,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  Text(parts.join('   ·   '), style: theme.textTheme.bodyMedium),
                  Wrap(
                    spacing: 10,
                    children: [
                      if (bmi != null)
                        Text('BMI ${bmi.toStringAsFixed(1)}',
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: theme.colorScheme.outline)),
                      if (velocity != null)
                        Text('${velocity!.formatted(units)} growth',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: velocity!.isPositive
                                  ? context.clinical.good
                                  : theme.colorScheme.error,
                              fontWeight: FontWeight.w600,
                            )),
                    ],
                  ),
                  if ((notes ?? '').isNotEmpty)
                    Text(notes!,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.outline)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit measurement',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: onEdit,
            ),
            IconButton(
              tooltip: 'Delete measurement',
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
