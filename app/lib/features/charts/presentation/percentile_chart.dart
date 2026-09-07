import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../domain/services/growth_reference.dart';

/// One published percentile curve, sampled across the visible age window.
class PercentileCurve {
  const PercentileCurve(this.percentile, this.spots);

  /// The percentile this line represents, e.g. 50 for the median.
  final double percentile;

  /// x is age in months, y is the measurement in display units.
  final List<FlSpot> spots;

  bool get isMedian => percentile == 50;
}

/// A growth chart in the shape people recognise from a clinic: a fan of
/// reference percentile curves with the child's own measurements drawn on top.
///
/// The curves are labelled in the right-hand gutter rather than in a separate
/// legend, because reading "where am I between the 25th and the 50th" is the
/// whole point of the chart and a legend makes you look away to do it.
class PercentileChart extends StatelessWidget {
  const PercentileChart({
    super.key,
    required this.curves,
    required this.childSpots,
    required this.unitLabel,
    required this.childColor,
    this.height = 280,
  });

  final List<PercentileCurve> curves;

  /// The child's measurements: x is age in months, y is in display units.
  final List<FlSpot> childSpots;
  final String unitLabel;
  final Color childColor;
  final double height;

  static const double _leftReserved = 38;
  static const double _bottomReserved = 26;
  static const double _rightGutter = 34;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final curveColor = theme.colorScheme.outline;
    final labelStyle = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.outline, fontSize: 10);

    final allSpots = [
      for (final c in curves) ...c.spots,
      ...childSpots,
    ];
    if (allSpots.isEmpty) {
      return SizedBox(height: height);
    }

    var minX = allSpots.map((s) => s.x).reduce((a, b) => a < b ? a : b);
    var maxX = allSpots.map((s) => s.x).reduce((a, b) => a > b ? a : b);
    var minY = allSpots.map((s) => s.y).reduce((a, b) => a < b ? a : b);
    var maxY = allSpots.map((s) => s.y).reduce((a, b) => a > b ? a : b);
    if (maxX - minX < 0.5) maxX = minX + 0.5;
    final padY = (maxY - minY) * 0.06;
    minY -= padY == 0 ? 1 : padY;
    maxY += padY == 0 ? 1 : padY;

    // Where each curve ends, so its label can sit beside it in the gutter.
    final endLabels = <({double y, String text})>[
      for (final c in curves)
        if (c.spots.isNotEmpty)
          (y: c.spots.last.y, text: c.percentile.round().toString()),
    ];

    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          const plotTop = 0.0;
          final plotHeight = height - _bottomReserved;

          double yToPixels(double y) =>
              plotTop + (1 - (y - minY) / (maxY - minY)) * plotHeight;

          return Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: _rightGutter),
                child: LineChart(
                  LineChartData(
                    minX: minX,
                    maxX: maxX,
                    minY: minY,
                    maxY: maxY,
                    clipData: const FlClipData.all(),
                    gridData: FlGridData(
                      drawVerticalLine: true,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: theme.colorScheme.outlineVariant
                            .withValues(alpha: 0.35),
                        strokeWidth: 1,
                      ),
                      getDrawingVerticalLine: (_) => FlLine(
                        color: theme.colorScheme.outlineVariant
                            .withValues(alpha: 0.25),
                        strokeWidth: 1,
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(),
                      rightTitles: const AxisTitles(),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: _leftReserved,
                          getTitlesWidget: (value, meta) {
                            if (value == meta.min || value == meta.max) {
                              return const SizedBox.shrink();
                            }
                            return Text(value.toStringAsFixed(0),
                                style: labelStyle);
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: _bottomReserved,
                          interval: _ageInterval(maxX - minX),
                          getTitlesWidget: (value, meta) {
                            // The axis draws a label at its own edge as well as
                            // at each interval tick, which puts two labels a few
                            // pixels apart at the left. Drop the edge one.
                            if (value == meta.min) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                _ageLabel(value, _ageInterval(maxX - minX)),
                                style: labelStyle,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      // Only the child's own line is worth inspecting; the
                      // reference curves are context, not data points.
                      getTouchedSpotIndicator: (bar, indexes) => [
                        for (final _ in indexes)
                          TouchedSpotIndicatorData(
                            FlLine(color: childColor, strokeWidth: 1),
                            FlDotData(
                              getDotPainter: (s, p, b, i) =>
                                  FlDotCirclePainter(radius: 4, color: childColor),
                            ),
                          ),
                      ],
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipItems: (spots) => [
                          for (final s in spots)
                            if (s.barIndex == curves.length)
                              LineTooltipItem(
                                '${s.y.toStringAsFixed(1)} $unitLabel\n'
                                '${_ageLabelLong(s.x)}',
                                TextStyle(
                                  color: theme.colorScheme.onInverseSurface,
                                  fontSize: 11,
                                ),
                              )
                            else
                              null,
                        ],
                      ),
                    ),
                    lineBarsData: [
                      for (final c in curves)
                        LineChartBarData(
                          spots: c.spots,
                          color: curveColor.withValues(
                              alpha: c.isMedian ? 0.75 : 0.4),
                          barWidth: c.isMedian ? 1.6 : 1,
                          isCurved: true,
                          curveSmoothness: 0.15,
                          preventCurveOverShooting: true,
                          dotData: const FlDotData(show: false),
                          dashArray: c.isMedian ? null : const [4, 4],
                        ),
                      LineChartBarData(
                        spots: childSpots,
                        color: childColor,
                        barWidth: 3,
                        isCurved: false,
                        dotData: FlDotData(
                          getDotPainter: (spot, percent, bar, index) =>
                              FlDotCirclePainter(
                            radius: 4,
                            color: childColor,
                            strokeWidth: 1.5,
                            strokeColor: theme.colorScheme.surface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Percentile labels, sitting level with where each curve ends.
              for (final label in endLabels)
                Positioned(
                  right: 0,
                  width: _rightGutter,
                  top: (yToPixels(label.y) - 7).clamp(0.0, plotHeight - 12),
                  child: Text(
                    label.text,
                    textAlign: TextAlign.center,
                    style: labelStyle?.copyWith(
                      fontWeight: label.text == '50'
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// A sensible gap between age ticks for the width of window on screen.
  static double _ageInterval(double spanMonths) {
    if (spanMonths <= 6) return 1;
    if (spanMonths <= 18) return 3;
    if (spanMonths <= 60) return 12;
    if (spanMonths <= 132) return 24;
    return 36;
  }

  /// Ages read better in months while a child is tiny and in years after that.
  ///
  /// The label has to carry enough precision for the tick spacing in use, or
  /// consecutive ticks round to the same year and the axis reads "8y 8y 9y 9y".
  static String _ageLabel(double months, double interval) {
    if (months < 24) return '${months.round()}m';
    if (interval >= 12) return '${(months / 12).round()}y';
    return '${(months / 12).toStringAsFixed(1)}y';
  }

  static String _ageLabelLong(double months) {
    final years = months ~/ 12;
    final rest = (months - years * 12).round();
    if (years == 0) return 'age $rest months';
    if (rest == 0) return 'age $years years';
    return 'age $years years $rest months';
  }
}

/// Builds the reference curves for a chart across a visible age window.
///
/// Returns an empty list when the window falls outside the reference, which is
/// how the caller knows to show an explanation instead of a blank chart.
List<PercentileCurve> buildPercentileCurves({
  required LmsTable table,
  required List<double> percentiles,
  required double fromMonths,
  required double toMonths,
  required double Function(double canonical) toDisplay,
  int samples = 60,
}) {
  final from = fromMonths.clamp(table.minAgeMonths, table.maxAgeMonths);
  final to = toMonths.clamp(table.minAgeMonths, table.maxAgeMonths);
  if (to <= from) return const [];

  final step = (to - from) / samples;
  return [
    for (final p in percentiles)
      PercentileCurve(p, [
        for (var i = 0; i <= samples; i++)
          if (table.valueAtPercentile(from + step * i, p) case final v?)
            if (v.isFinite) FlSpot(from + step * i, toDisplay(v)),
      ]),
  ];
}
