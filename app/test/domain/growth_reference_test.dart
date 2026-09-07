import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/domain/models/enums.dart';
import 'package:injection_tracker/domain/services/growth_reference.dart';

/// Pure percentile maths. The bundled reference tables themselves are checked
/// against their published values in test/data/growth_reference_data_test.dart.
void main() {
  group('normalCdf', () {
    test('matches the standard normal at known points', () {
      expect(normalCdf(0), closeTo(0.5, 1e-6));
      expect(normalCdf(-1), closeTo(0.158655, 1e-5));
      expect(normalCdf(1), closeTo(0.841345, 1e-5));
      expect(normalCdf(-1.881), closeTo(0.03, 1e-4)); // the 3rd percentile
      expect(normalCdf(1.645), closeTo(0.95, 1e-4)); // the 95th
      expect(normalCdf(-4), lessThan(0.0001));
      expect(normalCdf(4), greaterThan(0.9999));
    });
  });

  group('zForPercentile', () {
    test('inverts normalCdf', () {
      for (final p in [0.5, 3.0, 5.0, 15.0, 25.0, 50.0, 85.0, 95.0, 97.0, 99.5]) {
        expect(normalCdf(zForPercentile(p)) * 100, closeTo(p, 0.01));
      }
    });

    test('is symmetric about the median', () {
      expect(zForPercentile(50), closeTo(0, 1e-6));
      expect(zForPercentile(25), closeTo(-zForPercentile(75), 1e-5));
    });
  });

  group('LMS conversions', () {
    // A real row: CDC stature-for-age, boys, 24 months.
    const p = LmsPoint(24, 0.941523967, 86.45220101, 0.040321528);

    test('the median is z = 0', () {
      expect(zFromLms(p.m, p), closeTo(0, 1e-9));
      expect(valueFromLms(0, p), closeTo(p.m, 1e-9));
    });

    test('reproduces the published 3rd and 95th percentile heights', () {
      // Published: P3 = 79.91084447, P95 = 92.19687928.
      expect(valueFromLms(zForPercentile(3), p), closeTo(79.9108, 0.002));
      expect(valueFromLms(zForPercentile(95), p), closeTo(92.1969, 0.002));
    });

    test('round-trips a value through z and back', () {
      for (final value in [70.0, 80.0, 86.45, 95.0, 105.0]) {
        expect(valueFromLms(zFromLms(value, p), p), closeTo(value, 1e-6));
      }
    });

    test('handles the L = 0 case as a lognormal', () {
      const zero = LmsPoint(60, 0, 20.0, 0.1);
      expect(zFromLms(20.0, zero), closeTo(0, 1e-9));
      // One S above the median is exp(0.1) times it.
      expect(valueFromLms(1, zero), closeTo(20.0 * 1.10517, 1e-4));
    });
  });

  group('LmsTable', () {
    final table = LmsTable(
      ageMonths: [0, 12, 24],
      l: [1, 1, 1],
      m: [50, 75, 87],
      s: [0.04, 0.04, 0.04],
    );

    test('returns exact rows at the published ages', () {
      expect(table.at(0)!.m, 50);
      expect(table.at(12)!.m, 75);
      expect(table.at(24)!.m, 87);
    });

    test('interpolates linearly between rows', () {
      expect(table.at(6)!.m, closeTo(62.5, 1e-9));
      expect(table.at(18)!.m, closeTo(81, 1e-9));
    });

    test('refuses to extrapolate outside the published range', () {
      expect(table.covers(-1), isFalse);
      expect(table.covers(25), isFalse);
      expect(table.at(-1), isNull);
      expect(table.at(25), isNull);
      expect(table.zScore(25, 90), isNull);
      expect(table.valueAtZ(-0.5, 0), isNull);
    });

    test('rejects a non-positive measurement', () {
      expect(table.zScore(12, 0), isNull);
      expect(table.zScore(12, -5), isNull);
    });

    test('valueAtPercentile lands back on that percentile', () {
      final v = table.valueAtPercentile(12, 25)!;
      expect(normalCdf(table.zScore(12, v)!) * 100, closeTo(25, 0.01));
    });
  });

  group('ageInMonths', () {
    test('counts whole days over an average month', () {
      final dob = DateTime(2021, 1, 1);
      expect(ageInMonths(dob, DateTime(2021, 1, 1)), 0);
      // A common year is 365 days, a shade under 12 average months; a leap
      // year is a shade over. Both are correct, and the reference tables are
      // indexed the same way.
      expect(ageInMonths(dob, DateTime(2022, 1, 1)), closeTo(11.9918, 0.001));
      expect(ageInMonths(DateTime(2020, 1, 1), DateTime(2021, 1, 1)),
          closeTo(12.0246, 0.001));
      expect(ageInMonths(dob, DateTime(2031, 1, 1)), closeTo(120, 0.1));
    });

    test('ignores the time of day, so a measurement cannot drift a day', () {
      final dob = DateTime(2020, 1, 1, 23, 30);
      expect(ageInMonths(dob, DateTime(2020, 1, 2, 0, 15)),
          closeTo(1 / daysPerMonth, 1e-9));
    });

    test('goes negative for a date before birth, so callers can drop it', () {
      expect(ageInMonths(DateTime(2020, 6, 1), DateTime(2020, 5, 1)),
          lessThan(0));
    });
  });

  group('PercentileResult wording', () {
    PercentileResult resultFor(double z) => PercentileResult(
          value: 100,
          ageMonths: 60,
          zScore: z,
          percentile: normalCdf(z) * 100,
          median: 110,
        );

    test('names the percentile in plain English', () {
      expect(resultFor(0).percentileLabel, '50th percentile');
      expect(resultFor(-1.281).percentileLabel, '10th percentile');
    });

    test('says "below"/"above" past the edge of the chart instead of a number',
        () {
      expect(resultFor(-3.5).percentileLabel, 'Below the 1st percentile');
      expect(resultFor(3.5).percentileLabel, 'Above the 99th percentile');
      expect(resultFor(-3.5).isBeyondChart, isTrue);
      expect(resultFor(0).isBeyondChart, isFalse);
    });

    test('never displays a 0th or 100th percentile', () {
      expect(resultFor(-6).displayPercentile, greaterThanOrEqualTo(0.1));
      expect(resultFor(6).displayPercentile, lessThanOrEqualTo(99.9));
    });

    test('band wording is descriptive, never a judgement', () {
      expect(resultFor(0).bandLabel, 'In the middle of the range');
      expect(resultFor(-2.5).bandLabel, 'Below the 3rd percentile for age');
      expect(resultFor(2.5).bandLabel, 'Above the 97th percentile for age');
      // Nothing in the wording should read as a verdict.
      for (final z in [-3.0, -2.0, -1.0, 0.0, 1.0, 2.0, 3.0]) {
        final band = resultFor(z).bandLabel.toLowerCase();
        for (final word in ['normal', 'abnormal', 'healthy', 'concern', 'poor']) {
          expect(band.contains(word), isFalse, reason: 'z=$z said "$band"');
        }
      }
    });
  });

  group('ordinal', () {
    test('handles the teens and the usual suffixes', () {
      expect(ordinal(1), '1st');
      expect(ordinal(2), '2nd');
      expect(ordinal(3), '3rd');
      expect(ordinal(4), '4th');
      expect(ordinal(11), '11th');
      expect(ordinal(12), '12th');
      expect(ordinal(13), '13th');
      expect(ordinal(21), '21st');
      expect(ordinal(50), '50th');
      expect(ordinal(97), '97th');
    });
  });

  group('GrowthReferenceTables', () {
    final tables = GrowthReferenceTables(GrowthReference.who, {
      GrowthChartType.heightForAge: {
        Sex.male: LmsTable(
          ageMonths: [0, 24],
          l: [1, 1],
          m: [50, 87],
          s: [0.04, 0.04],
        ),
      },
    });

    test('reports what it does and does not publish', () {
      expect(tables.supports(GrowthChartType.heightForAge, Sex.male), isTrue);
      expect(tables.supports(GrowthChartType.heightForAge, Sex.female), isFalse);
      expect(tables.supports(GrowthChartType.bmiForAge, Sex.male), isFalse);
      expect(tables.chartsFor(Sex.male), [GrowthChartType.heightForAge]);
      expect(tables.chartsFor(Sex.female), isEmpty);
    });

    test('evaluate returns null rather than guessing off-chart', () {
      expect(
        tables.evaluate(
          chart: GrowthChartType.heightForAge,
          sex: Sex.female,
          ageMonths: 12,
          value: 75,
        ),
        isNull,
      );
      expect(
        tables.evaluate(
          chart: GrowthChartType.heightForAge,
          sex: Sex.male,
          ageMonths: 40,
          value: 95,
        ),
        isNull,
      );
    });

    test('evaluate places a measurement on the curve', () {
      final r = tables.evaluate(
        chart: GrowthChartType.heightForAge,
        sex: Sex.male,
        ageMonths: 24,
        value: 87,
      )!;
      expect(r.percentile, closeTo(50, 0.01));
      expect(r.median, 87);
      expect(r.zScore, closeTo(0, 1e-9));
    });

    test('each body gets the percentile curves it actually prints', () {
      expect(
        const GrowthReferenceTables(GrowthReference.who, {})
            .displayPercentiles,
        [3, 15, 50, 85, 97],
      );
      expect(
        const GrowthReferenceTables(GrowthReference.cdc, {})
            .displayPercentiles,
        [5, 10, 25, 50, 75, 90, 95],
      );
    });

    test('reports its age range in years', () {
      final range = tables.ageRangeYears(GrowthChartType.heightForAge, Sex.male)!;
      expect(range.fromYears, 0);
      expect(range.toYears, 2);
      expect(tables.ageRangeYears(GrowthChartType.bmiForAge, Sex.male), isNull);
    });
  });
}
