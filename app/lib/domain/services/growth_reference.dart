/// Percentile maths against the published WHO and CDC growth references.
///
/// Both bodies publish their charts as LMS parameters: for a given age and sex,
/// a Box-Cox power (L), a median (M) and a coefficient of variation (S) that
/// together describe the distribution of the measurement. From those, a
/// measurement converts to a z-score and then to a percentile, and vice versa
/// for drawing the reference curves.
///
/// This file is pure maths on data loaded elsewhere, so it is fully unit
/// tested. It makes no clinical judgement: a percentile is a comparison with a
/// reference population and nothing more.
library;

import 'dart:math' as math;

import '../../core/constants/app_constants.dart';
import '../models/enums.dart';

/// Days in an average month, the conversion CDC and WHO both use when turning a
/// date of birth and a measurement date into an age in months.
const double daysPerMonth = 30.4375;

/// Which measurement a chart describes.
enum GrowthChartType {
  heightForAge('Height', 'Height for age'),
  weightForAge('Weight', 'Weight for age'),
  bmiForAge('BMI', 'BMI for age');

  const GrowthChartType(this.shortLabel, this.label);

  final String shortLabel;
  final String label;

  /// The key used in the bundled reference JSON.
  String get key => name;
}

/// One published (age, L, M, S) row.
class LmsPoint {
  const LmsPoint(this.ageMonths, this.l, this.m, this.s);

  final double ageMonths;
  final double l;
  final double m;
  final double s;
}

/// The LMS curve for one chart, one reference and one sex.
class LmsTable {
  LmsTable({
    required this.ageMonths,
    required this.l,
    required this.m,
    required this.s,
  }) : assert(ageMonths.length == l.length &&
            l.length == m.length &&
            m.length == s.length);

  /// Ages in months, strictly ascending.
  final List<double> ageMonths;
  final List<double> l;
  final List<double> m;
  final List<double> s;

  double get minAgeMonths => ageMonths.first;
  double get maxAgeMonths => ageMonths.last;

  bool covers(double age) => age >= minAgeMonths && age <= maxAgeMonths;

  /// The LMS parameters at [age], linearly interpolated between the two
  /// published rows around it. Returns null when [age] falls outside the
  /// reference, because extrapolating a growth chart is not meaningful.
  LmsPoint? at(double age) {
    if (ageMonths.isEmpty || !covers(age)) return null;

    // Exact hit or the last row.
    var lo = 0;
    var hi = ageMonths.length - 1;
    if (age == ageMonths[hi]) {
      return LmsPoint(age, l[hi], m[hi], s[hi]);
    }
    while (hi - lo > 1) {
      final mid = (lo + hi) ~/ 2;
      if (ageMonths[mid] <= age) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = ageMonths[hi] - ageMonths[lo];
    if (span <= 0) return LmsPoint(age, l[lo], m[lo], s[lo]);
    final f = (age - ageMonths[lo]) / span;
    double mix(List<double> v) => v[lo] + (v[hi] - v[lo]) * f;
    return LmsPoint(age, mix(l), mix(m), mix(s));
  }

  /// The z-score of [value] at [age], or null outside the reference range.
  double? zScore(double age, double value) {
    if (value <= 0) return null;
    final p = at(age);
    if (p == null) return null;
    return zFromLms(value, p);
  }

  /// The measurement sitting exactly on z-score [z] at [age]; used to draw the
  /// reference curves. Null outside the reference range.
  double? valueAtZ(double age, double z) {
    final p = at(age);
    if (p == null) return null;
    return valueFromLms(z, p);
  }

  /// The measurement on the [percentile]th curve (0 < percentile < 100).
  double? valueAtPercentile(double age, double percentile) =>
      valueAtZ(age, zForPercentile(percentile));
}

/// z-score of [value] under the LMS parameters [p].
double zFromLms(double value, LmsPoint p) {
  if (p.l.abs() < 1e-7) return math.log(value / p.m) / p.s;
  return (math.pow(value / p.m, p.l) - 1) / (p.l * p.s);
}

/// The measurement matching z-score [z] under the LMS parameters [p].
double valueFromLms(double z, LmsPoint p) {
  if (p.l.abs() < 1e-7) return p.m * math.exp(p.s * z);
  final base = 1 + p.l * p.s * z;
  if (base <= 0) return double.nan;
  return p.m * math.pow(base, 1 / p.l).toDouble();
}

/// Standard normal cumulative distribution, via the error function. Accurate to
/// about 1e-7, far tighter than the precision a percentile is displayed at.
double normalCdf(double z) => 0.5 * (1 + _erf(z / math.sqrt2));

/// Inverse standard normal (Acklam's rational approximation), used to turn a
/// wanted percentile into the z-score that draws its curve.
double zForPercentile(double percentile) {
  final p = (percentile / 100).clamp(1e-9, 1 - 1e-9);
  const a = [
    -3.969683028665376e+01, 2.209460984245205e+02, -2.759285104469687e+02,
    1.383577518672690e+02, -3.066479806614716e+01, 2.506628277459239e+00,
  ];
  const b = [
    -5.447609879822406e+01, 1.615858368580409e+02, -1.556989798598866e+02,
    6.680131188771972e+01, -1.328068155288572e+01,
  ];
  const c = [
    -7.784894002430293e-03, -3.223964580411365e-01, -2.400758277161838e+00,
    -2.549732539343734e+00, 4.374664141464968e+00, 2.938163982698783e+00,
  ];
  const d = [
    7.784695709041462e-03, 3.224671290700398e-01, 2.445134137142996e+00,
    3.754408661907416e+00,
  ];
  const pLow = 0.02425;
  const pHigh = 1 - pLow;

  if (p < pLow) {
    final q = math.sqrt(-2 * math.log(p));
    return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  if (p > pHigh) {
    final q = math.sqrt(-2 * math.log(1 - p));
    return -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q +
            c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  final q = p - 0.5;
  final r = q * q;
  return (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) *
      q /
      (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
}

/// Abramowitz and Stegun 7.1.26 error function.
double _erf(double x) {
  final sign = x < 0 ? -1.0 : 1.0;
  final ax = x.abs();
  const p = 0.3275911;
  const a1 = 0.254829592;
  const a2 = -0.284496736;
  const a3 = 1.421413741;
  const a4 = -1.453152027;
  const a5 = 1.061405429;
  final t = 1 / (1 + p * ax);
  final y =
      1 - (((((a5 * t + a4) * t) + a3) * t + a2) * t + a1) * t * math.exp(-ax * ax);
  return sign * y;
}

/// Age in months between a date of birth and a measurement date, using the
/// same average-month convention the reference tables are indexed by.
double ageInMonths(DateTime dateOfBirth, DateTime measuredAt) {
  final days = DateTime.utc(measuredAt.year, measuredAt.month, measuredAt.day)
      .difference(
        DateTime.utc(dateOfBirth.year, dateOfBirth.month, dateOfBirth.day),
      )
      .inDays;
  return days / daysPerMonth;
}

/// A measurement placed against a reference: its z-score, its percentile, and
/// neutral wording for both.
///
/// Deliberately descriptive. A percentile says where a measurement sits among
/// children of the same age and sex in the reference population; it is not a
/// diagnosis and this class never implies one.
class PercentileResult {
  const PercentileResult({
    required this.value,
    required this.ageMonths,
    required this.zScore,
    required this.percentile,
    required this.median,
  });

  /// The measurement, in canonical units (cm, kg, or kg/m2).
  final double value;
  final double ageMonths;
  final double zScore;

  /// 0 to 100.
  final double percentile;

  /// The reference median (50th percentile) at this age, same units as [value].
  final double median;

  /// Percentile rounded for display, kept inside 0.1 to 99.9 so the extremes
  /// never read as an exact "0th" or "100th".
  double get displayPercentile => percentile.clamp(0.1, 99.9);

  /// True when the measurement sits far enough out that the exact percentile
  /// stops being meaningful and should be shown as "below"/"above" instead.
  bool get isBeyondChart => zScore.abs() > 3;

  /// "42nd percentile", or "below the 1st percentile" past the chart edge.
  String get percentileLabel {
    if (isBeyondChart) {
      return zScore < 0 ? 'Below the 1st percentile' : 'Above the 99th percentile';
    }
    return '${ordinal(displayPercentile.round())} percentile';
  }

  /// Neutral placement wording. Says where the measurement sits, and nothing
  /// about whether that is good, bad, or expected for this particular child.
  String get bandLabel {
    final p = percentile;
    if (p < 3) return 'Below the 3rd percentile for age';
    if (p < 15) return 'In the lower part of the range';
    if (p <= 85) return 'In the middle of the range';
    if (p <= 97) return 'In the upper part of the range';
    return 'Above the 97th percentile for age';
  }
}

/// English ordinal for a whole number, e.g. 1 -> "1st", 42 -> "42nd".
String ordinal(int n) {
  final mod100 = n % 100;
  if (mod100 >= 11 && mod100 <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// Why a percentile could not be worked out, so the UI can say something
/// specific rather than showing a blank chart.
enum PercentileUnavailable {
  /// The profile has no date of birth, so there is no age to look up.
  missingDateOfBirth,

  /// The profile's sex is unspecified; the references are sex specific.
  missingSex,

  /// There is no height/weight measurement to place.
  noMeasurement,

  /// The child's age falls outside what this reference covers.
  ageOutOfRange,
}

/// The loaded LMS tables for one reference, indexed by chart and sex.
class GrowthReferenceTables {
  const GrowthReferenceTables(this.reference, this._tables);

  final GrowthReference reference;
  final Map<GrowthChartType, Map<Sex, LmsTable>> _tables;

  /// The table for [chart] and [sex], or null when this reference does not
  /// publish that combination (for example WHO weight-for-age past age 10).
  LmsTable? table(GrowthChartType chart, Sex sex) => _tables[chart]?[sex];

  bool supports(GrowthChartType chart, Sex sex) => table(chart, sex) != null;

  /// Every chart this reference has data for, in display order.
  List<GrowthChartType> chartsFor(Sex sex) =>
      [for (final c in GrowthChartType.values) if (supports(c, sex)) c];

  /// Places [value] on the [chart] curve for a child of [sex] aged
  /// [ageMonths]. Null when the chart is unavailable or the age is off it.
  PercentileResult? evaluate({
    required GrowthChartType chart,
    required Sex sex,
    required double ageMonths,
    required double value,
  }) {
    final t = table(chart, sex);
    if (t == null) return null;
    final point = t.at(ageMonths);
    if (point == null) return null;
    final z = zFromLms(value, point);
    if (z.isNaN || z.isInfinite) return null;
    return PercentileResult(
      value: value,
      ageMonths: ageMonths,
      zScore: z,
      percentile: normalCdf(z) * 100,
      median: point.m,
    );
  }

  /// The age range this reference covers for [chart] and [sex], in years.
  ({double fromYears, double toYears})? ageRangeYears(
    GrowthChartType chart,
    Sex sex,
  ) {
    final t = table(chart, sex);
    if (t == null) return null;
    return (
      fromYears: t.minAgeMonths / 12,
      toYears: t.maxAgeMonths / 12,
    );
  }

  /// The percentile curves each body actually prints on its own charts, so the
  /// app's chart looks like the one a clinic would hand over.
  List<double> get displayPercentiles => switch (reference) {
        GrowthReference.who => const [3, 15, 50, 85, 97],
        GrowthReference.cdc => const [5, 10, 25, 50, 75, 90, 95],
      };

  /// Parses the bundled JSON produced by tool/growth_reference.
  static GrowthReferenceTables fromJson(
    GrowthReference reference,
    Map<String, dynamic> json,
  ) {
    List<double> nums(dynamic v) =>
        (v as List).map((e) => (e as num).toDouble()).toList(growable: false);

    final charts = <GrowthChartType, Map<Sex, LmsTable>>{};
    final raw = json['charts'] as Map<String, dynamic>? ?? const {};
    for (final chart in GrowthChartType.values) {
      final entry = raw[chart.key] as Map<String, dynamic>?;
      if (entry == null) continue;
      final bySex = <Sex, LmsTable>{};
      for (final sex in const [Sex.male, Sex.female]) {
        final table = entry[sex.name] as Map<String, dynamic>?;
        if (table == null) continue;
        bySex[sex] = LmsTable(
          ageMonths: nums(table['t']),
          l: nums(table['l']),
          m: nums(table['m']),
          s: nums(table['s']),
        );
      }
      if (bySex.isNotEmpty) charts[chart] = bySex;
    }
    return GrowthReferenceTables(reference, charts);
  }
}

/// The disclaimer shown wherever percentiles appear. Kept in one place so the
/// wording cannot drift between screens or the PDF report.
const String growthPercentileDisclaimer =
    'Percentiles compare a measurement with children of the same age and sex in '
    'the reference population. They describe where a measurement sits, not '
    'whether anything is wrong. A single reading, an off day, or a slightly '
    'different measuring technique can move the number. Talk to your care team '
    'about what these figures mean for your child. ${AppConstants.appShortName} '
    'does not give medical advice.';
