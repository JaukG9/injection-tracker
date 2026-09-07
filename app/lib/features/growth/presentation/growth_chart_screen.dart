import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../../app/theme/clinical_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/local/database/app_database.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/services/growth_math.dart';
import '../../../domain/services/growth_reference.dart';
import '../../../domain/services/unit_converter.dart';
import '../../charts/presentation/percentile_chart.dart';
import '../../settings/presentation/edit_profile_screen.dart';

/// One measurement placed on a reference chart.
class _Plotted {
  const _Plotted(this.entry, this.ageMonths, this.canonicalValue, this.result);

  final GrowthEntryRow entry;
  final double ageMonths;

  /// cm, kg or kg/m2 depending on the chart.
  final double canonicalValue;

  /// Null when this measurement falls outside the reference's age range.
  final PercentileResult? result;
}

/// Percentile tracking against the WHO and CDC growth references.
///
/// Everything here is descriptive. The screen says where a measurement sits
/// among children of the same age and sex, names the reference it used, and
/// says plainly that this is not a medical assessment.
class GrowthChartScreen extends ConsumerStatefulWidget {
  const GrowthChartScreen({super.key});

  @override
  ConsumerState<GrowthChartScreen> createState() => _GrowthChartScreenState();
}

class _GrowthChartScreenState extends ConsumerState<GrowthChartScreen> {
  GrowthChartType _chart = GrowthChartType.heightForAge;

  Future<void> _setReference(GrowthReference reference) async {
    final id = ref.read(activeProfileIdProvider);
    if (id == null) return;
    await ref
        .read(profileRepositoryProvider)
        .updateProfile(id, growthReference: reference);
  }

  void _showReferenceInfo(GrowthReference current) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Which reference should I use?',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                for (final r in GrowthReference.values) ...[
                  Row(
                    children: [
                      Icon(
                        r == current
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('${r.label} (${r.fullName})',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(left: 26, bottom: 14),
                    child: Text(r.blurb, style: theme.textTheme.bodySmall),
                  ),
                ],
                Text(
                  'Both are widely used and neither is "more correct". If your '
                  'clinic uses one of them, pick the same one so the numbers '
                  'you see here match the ones you are given.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = ref.watch(activeProfileProvider);
    final reference = ref.watch(activeGrowthReferenceProvider);
    final tables = ref.watch(growthReferenceTablesProvider(reference));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Growth charts'),
        actions: [
          IconButton(
            tooltip: 'About these references',
            icon: const Icon(Icons.info_outline),
            onPressed: () => _showReferenceInfo(reference),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _ReferencePicker(
            reference: reference,
            onChanged: _setReference,
          ),
          const SizedBox(height: 16),
          tables.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => AppCard(
              title: 'Charts unavailable',
              leading: const Icon(Icons.error_outline),
              child: Text(
                'The growth reference data could not be loaded. Reinstalling '
                'the app will restore it. Your measurements are safe either way.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            data: (data) => _Body(
              tables: data,
              profile: profile,
              chart: _chart,
              onChartChanged: (c) => setState(() => _chart = c),
              onSwitchReference: _setReference,
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            title: 'About these numbers',
            leading: const Icon(Icons.health_and_safety_outlined),
            child: Text(
              growthPercentileDisclaimer,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReferencePicker extends StatelessWidget {
  const _ReferencePicker({required this.reference, required this.onChanged});

  final GrowthReference reference;
  final ValueChanged<GrowthReference> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      title: 'Reference',
      leading: const Icon(Icons.rule_outlined),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<GrowthReference>(
              segments: [
                for (final r in GrowthReference.values)
                  ButtonSegment(value: r, label: Text(r.label)),
              ],
              selected: {reference},
              onSelectionChanged: (s) => onChanged(s.first),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            reference.fullName,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.tables,
    required this.profile,
    required this.chart,
    required this.onChartChanged,
    required this.onSwitchReference,
  });

  final GrowthReferenceTables tables;
  final ProfileRow? profile;
  final GrowthChartType chart;
  final ValueChanged<GrowthChartType> onChartChanged;
  final ValueChanged<GrowthReference> onSwitchReference;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(activeUnitSystemProvider);
    final entries = ref.watch(growthEntriesProvider).value ?? const [];
    final dob = profile?.dateOfBirth;
    final sex = Sex.fromName(profile?.sex);

    if (dob == null) {
      return _Missing(
        icon: Icons.cake_outlined,
        title: 'Add a date of birth',
        message:
            'Percentiles compare a measurement against others of the same age, '
            'so the charts need a date of birth first.',
        actionLabel: 'Edit profile',
        onAction: profile == null ? null : () => _editProfile(context),
      );
    }
    if (sex == Sex.unspecified) {
      return _Missing(
        icon: Icons.person_outline,
        title: 'Set sex in the profile',
        message:
            'WHO and CDC publish separate charts for girls and boys, so the '
            'profile needs one to look a measurement up.',
        actionLabel: 'Edit profile',
        onAction: profile == null ? null : () => _editProfile(context),
      );
    }

    final available = tables.chartsFor(sex);
    final activeChart = available.contains(chart)
        ? chart
        : (available.isEmpty ? chart : available.first);

    final plotted = _plot(entries, dob, sex, activeChart);
    final withData = plotted.where((p) => p.result != null).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (available.length > 1)
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<GrowthChartType>(
              segments: [
                for (final c in available)
                  ButtonSegment(value: c, label: Text(c.shortLabel)),
              ],
              selected: {activeChart},
              onSelectionChanged: (s) => onChartChanged(s.first),
            ),
          ),
        const SizedBox(height: 16),
        if (plotted.isEmpty)
          _Missing(
            icon: Icons.straighten_outlined,
            title: 'No measurements yet',
            message: activeChart == GrowthChartType.bmiForAge
                ? 'A BMI needs a height and a weight recorded on the same day.'
                : 'Log a ${activeChart.shortLabel.toLowerCase()} on the Growth '
                    'screen and it will appear here.',
          )
        else if (withData.isEmpty)
          _OutOfRange(
            tables: tables,
            chart: activeChart,
            sex: sex,
            ageMonths: plotted.last.ageMonths,
            onSwitchReference: onSwitchReference,
          )
        else ...[
          _SummaryCard(
            latest: withData.last,
            previous: withData.length > 1 ? withData[withData.length - 2] : null,
            chart: activeChart,
            reference: tables.reference,
            units: units,
          ),
          const SizedBox(height: 16),
          _ChartCard(
            tables: tables,
            chart: activeChart,
            sex: sex,
            plotted: withData,
            units: units,
          ),
          if (withData.length != plotted.length) ...[
            const SizedBox(height: 10),
            _Note(
              '${plotted.length - withData.length} measurement'
              '${plotted.length - withData.length == 1 ? '' : 's'} fall outside '
              'what ${tables.reference.label} covers for this chart and are not '
              'shown.',
            ),
          ],
          const SizedBox(height: 16),
          _PercentileHistory(plotted: withData, reference: tables.reference),
        ],
      ],
    );
  }

  void _editProfile(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EditProfileScreen(profileId: profile!.id),
      ),
    );
  }

  /// Turns the stored measurements into chart points, oldest first.
  ///
  /// Entries dated before the date of birth are dropped rather than plotted at
  /// a negative age; the same goes for anything the chart cannot use (a weight
  /// with no height, on the BMI chart).
  List<_Plotted> _plot(
    List<GrowthEntryRow> entries,
    DateTime dob,
    Sex sex,
    GrowthChartType chart,
  ) {
    final out = <_Plotted>[];
    for (final e in entries.reversed) {
      final value = switch (chart) {
        GrowthChartType.heightForAge => e.heightCm,
        GrowthChartType.weightForAge => e.weightKg,
        GrowthChartType.bmiForAge =>
          GrowthMath.bmi(heightCm: e.heightCm, weightKg: e.weightKg),
      };
      if (value == null || value <= 0) continue;
      final age = ageInMonths(dob, e.measuredAt);
      if (age < 0) continue;
      out.add(_Plotted(
        e,
        age,
        value,
        tables.evaluate(
          chart: chart,
          sex: sex,
          ageMonths: age,
          value: value,
        ),
      ));
    }
    return out;
  }
}

/// Converts a canonical value for a chart into the user's display units.
double _toDisplay(double canonical, GrowthChartType chart, UnitSystem units) =>
    switch (chart) {
      GrowthChartType.heightForAge =>
        UnitConverter.heightFromCm(canonical, units),
      GrowthChartType.weightForAge =>
        UnitConverter.weightFromKg(canonical, units),
      GrowthChartType.bmiForAge => canonical,
    };

String _unitLabel(GrowthChartType chart, UnitSystem units) => switch (chart) {
      GrowthChartType.heightForAge => UnitConverter.heightUnitLabel(units),
      GrowthChartType.weightForAge => UnitConverter.weightUnitLabel(units),
      GrowthChartType.bmiForAge => 'kg/m2',
    };

String _formatValue(double canonical, GrowthChartType chart, UnitSystem units) =>
    switch (chart) {
      GrowthChartType.heightForAge => UnitConverter.formatHeight(canonical, units),
      GrowthChartType.weightForAge => UnitConverter.formatWeight(canonical, units),
      GrowthChartType.bmiForAge => canonical.toStringAsFixed(1),
    };

/// The headline: what was measured, where it sits, and which way it is moving.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.latest,
    required this.previous,
    required this.chart,
    required this.reference,
    required this.units,
  });

  final _Plotted latest;
  final _Plotted? previous;
  final GrowthChartType chart;
  final GrowthReference reference;
  final UnitSystem units;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = latest.result!;
    final previousResult = previous?.result;

    final delta = previousResult == null
        ? null
        : result.percentile - previousResult.percentile;

    return AppCard(
      title: '${chart.label} (${reference.label})',
      leading: const Icon(Icons.insights_outlined),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _formatValue(latest.canonicalValue, chart, units),
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  DateFormat('MMM d, yyyy').format(latest.entry.measuredAt),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.percentileLabel,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(result.bandLabel, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              _Metric(
                label: 'Age',
                value: _ageText(latest.ageMonths),
              ),
              _Metric(
                label: 'Reference median',
                value: _formatValue(result.median, chart, units),
              ),
              _Metric(
                label: 'Z-score',
                value: result.zScore.toStringAsFixed(2),
              ),
            ],
          ),
          if (delta != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  delta.abs() < 1
                      ? Icons.trending_flat
                      : (delta > 0 ? Icons.trending_up : Icons.trending_down),
                  size: 18,
                  color: theme.colorScheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _trendText(delta, previous!),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _ageText(double months) {
    final years = months ~/ 12;
    final rest = (months - years * 12).round();
    if (years == 0) return '$rest mo';
    if (rest == 0) return '$years yr';
    return '$years yr $rest mo';
  }

  /// Neutral wording. A percentile drifting is common and is not, on its own,
  /// a problem, so the copy describes the movement and stops there.
  String _trendText(double delta, _Plotted previous) {
    final since = DateFormat('MMM yyyy').format(previous.entry.measuredAt);
    if (delta.abs() < 1) {
      return 'Tracking along about the same percentile as $since.';
    }
    final direction = delta > 0 ? 'higher' : 'lower';
    return '${delta.abs().round()} percentile points $direction than $since. '
        'Percentiles move around between measurements.';
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline)),
        Text(value,
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.tables,
    required this.chart,
    required this.sex,
    required this.plotted,
    required this.units,
  });

  final GrowthReferenceTables tables;
  final GrowthChartType chart;
  final Sex sex;
  final List<_Plotted> plotted;
  final UnitSystem units;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final table = tables.table(chart, sex)!;

    // Show a window around the measurements so the child's line has context on
    // both sides rather than starting hard against the axis.
    final ages = plotted.map((p) => p.ageMonths).toList();
    final youngest = ages.reduce((a, b) => a < b ? a : b);
    final oldest = ages.reduce((a, b) => a > b ? a : b);
    final pad = ((oldest - youngest) * 0.25).clamp(6.0, 24.0);

    final curves = buildPercentileCurves(
      table: table,
      percentiles: tables.displayPercentiles,
      fromMonths: youngest - pad,
      toMonths: oldest + pad,
      toDisplay: (v) => _toDisplay(v, chart, units),
    );

    return AppCard(
      title: '${chart.label} chart',
      leading: const Icon(Icons.show_chart),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${sex == Sex.female ? 'Girls' : 'Boys'} '
            '${tables.reference.label} reference, '
            '${_unitLabel(chart, units)} by age',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 12),
          PercentileChart(
            curves: curves,
            childSpots: [
              for (final p in plotted)
                FlSpot(p.ageMonths, _toDisplay(p.canonicalValue, chart, units)),
            ],
            unitLabel: _unitLabel(chart, units),
            childColor: context.clinical.chartLine,
          ),
          const SizedBox(height: 10),
          Text(
            'The thin lines are the '
            '${tables.displayPercentiles.map((p) => ordinal(p.round())).join(', ')} '
            'percentiles. The solid line is your measurements.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}

/// Percentile at each measurement, so the shape of the trend is visible even
/// when the raw numbers keep climbing.
class _PercentileHistory extends StatelessWidget {
  const _PercentileHistory({required this.plotted, required this.reference});

  final List<_Plotted> plotted;
  final GrowthReference reference;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final df = DateFormat('MMM d, yyyy');
    return AppCard(
      title: 'Percentile history',
      leading: const Icon(Icons.timeline_outlined),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in plotted.reversed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(df.format(p.entry.measuredAt),
                        style: theme.textTheme.bodyMedium),
                  ),
                  Text(
                    p.result!.percentileLabel,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Text(
            'Read against the ${reference.fullName} reference.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}

/// Shown when a child's age sits outside what the chosen reference covers.
class _OutOfRange extends StatelessWidget {
  const _OutOfRange({
    required this.tables,
    required this.chart,
    required this.sex,
    required this.ageMonths,
    required this.onSwitchReference,
  });

  final GrowthReferenceTables tables;
  final GrowthChartType chart;
  final Sex sex;
  final double ageMonths;
  final ValueChanged<GrowthReference> onSwitchReference;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final range = tables.ageRangeYears(chart, sex);
    final other = tables.reference == GrowthReference.who
        ? GrowthReference.cdc
        : GrowthReference.who;
    // CDC charts start at 2; below that both bodies point to the WHO standards.
    final suggestOther = tables.reference == GrowthReference.cdc &&
        ageMonths < 24;

    return AppCard(
      title: 'Outside this chart',
      leading: const Icon(Icons.info_outline),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            range == null
                ? '${tables.reference.label} does not publish a '
                    '${chart.label.toLowerCase()} chart for this profile.'
                : 'The ${tables.reference.label} '
                    '${chart.label.toLowerCase()} chart covers ages '
                    '${range.fromYears.toStringAsFixed(0)} to '
                    '${range.toYears.toStringAsFixed(0)}. Your measurements '
                    'fall outside that.',
            style: theme.textTheme.bodyMedium,
          ),
          if (suggestOther) ...[
            const SizedBox(height: 8),
            Text(
              'For children under 2, health authorities point to the WHO '
              'standards instead.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => onSwitchReference(other),
              icon: const Icon(Icons.swap_horiz),
              label: Text('Switch to ${other.label}'),
            ),
          ],
        ],
      ),
    );
  }
}

/// A friendly stand-in when something the charts need is not set up yet.
class _Missing extends StatelessWidget {
  const _Missing({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      title: title,
      leading: Icon(icon),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: theme.textTheme.bodyMedium),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, size: 16, color: theme.colorScheme.outline),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline)),
        ),
      ],
    );
  }
}
