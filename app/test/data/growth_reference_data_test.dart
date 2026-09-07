import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/domain/models/enums.dart';
import 'package:injection_tracker/domain/services/growth_reference.dart';

/// Checks the reference tables the app actually ships.
///
/// The numbers asserted here are read straight off the published WHO and CDC
/// tables (see tool/growth_reference/README.md for the source URLs). If a
/// regeneration ever silently mangles the data, these fail. The files are read
/// from disk rather than through rootBundle so this stays a plain unit test.
GrowthReferenceTables load(GrowthReference reference) {
  final file = File('assets/growth/${reference.name}.json');
  expect(file.existsSync(), isTrue,
      reason: 'missing bundled asset ${file.path}');
  return GrowthReferenceTables.fromJson(
    reference,
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
  );
}

void main() {
  late GrowthReferenceTables who;
  late GrowthReferenceTables cdc;

  setUpAll(() {
    who = load(GrowthReference.who);
    cdc = load(GrowthReference.cdc);
  });

  group('coverage', () {
    test('WHO publishes every chart for both sexes', () {
      for (final chart in GrowthChartType.values) {
        for (final sex in [Sex.male, Sex.female]) {
          expect(who.supports(chart, sex), isTrue,
              reason: 'WHO $chart/$sex missing');
        }
      }
    });

    test('CDC publishes every chart for both sexes', () {
      for (final chart in GrowthChartType.values) {
        for (final sex in [Sex.male, Sex.female]) {
          expect(cdc.supports(chart, sex), isTrue,
              reason: 'CDC $chart/$sex missing');
        }
      }
    });

    test('the age ranges match what each body publishes', () {
      // WHO: birth to 19 for height and BMI, birth to 10 for weight (WHO does
      // not publish weight-for-age past 10).
      final whoHeight =
          who.ageRangeYears(GrowthChartType.heightForAge, Sex.male)!;
      expect(whoHeight.fromYears, closeTo(0, 0.01));
      expect(whoHeight.toYears, closeTo(19, 0.01));

      final whoWeight =
          who.ageRangeYears(GrowthChartType.weightForAge, Sex.female)!;
      expect(whoWeight.fromYears, closeTo(0, 0.01));
      expect(whoWeight.toYears, closeTo(10, 0.01));

      // CDC growth charts run from age 2 to 20.
      final cdcHeight =
          cdc.ageRangeYears(GrowthChartType.heightForAge, Sex.male)!;
      expect(cdcHeight.fromYears, closeTo(2, 0.01));
      expect(cdcHeight.toYears, closeTo(20, 0.01));
    });

    test('every table is strictly ascending in age and physically sane', () {
      for (final tables in [who, cdc]) {
        for (final chart in GrowthChartType.values) {
          for (final sex in [Sex.male, Sex.female]) {
            final t = tables.table(chart, sex);
            if (t == null) continue;
            final label = '${tables.reference.label} $chart $sex';
            expect(t.ageMonths.length, greaterThan(20), reason: label);
            for (var i = 1; i < t.ageMonths.length; i++) {
              expect(t.ageMonths[i], greaterThan(t.ageMonths[i - 1]),
                  reason: '$label not ascending at $i');
            }
            for (var i = 0; i < t.m.length; i++) {
              expect(t.m[i], greaterThan(0), reason: '$label median at $i');
              expect(t.s[i], greaterThan(0), reason: '$label S at $i');
            }
          }
        }
      }
    });
  });

  group('CDC values match the published table', () {
    test('boys stature-for-age at 24 months', () {
      // Published row: L 0.941523967, M 86.45220101, S 0.040321528,
      // P3 79.91084447, P50 86.45220101, P95 92.19687928.
      final t = cdc.table(GrowthChartType.heightForAge, Sex.male)!;
      expect(t.at(24)!.m, closeTo(86.4522, 0.001));
      expect(t.valueAtPercentile(24, 50), closeTo(86.4522, 0.002));
      expect(t.valueAtPercentile(24, 3), closeTo(79.9108, 0.01));
      expect(t.valueAtPercentile(24, 95), closeTo(92.1969, 0.01));
    });

    test('girls stature-for-age at 120.5 months', () {
      // Published row: M 138.2111552, P3 125.9599043, P95 149.6043767.
      final t = cdc.table(GrowthChartType.heightForAge, Sex.female)!;
      expect(t.at(120.5)!.m, closeTo(138.2112, 0.001));
      expect(t.valueAtPercentile(120.5, 3), closeTo(125.9599, 0.01));
      expect(t.valueAtPercentile(120.5, 95), closeTo(149.6044, 0.01));
    });

    test('a measurement on the published median reads as the 50th percentile',
        () {
      final r = cdc.evaluate(
        chart: GrowthChartType.heightForAge,
        sex: Sex.male,
        ageMonths: 24,
        value: 86.4522,
      )!;
      expect(r.percentile, closeTo(50, 0.05));
      expect(r.percentileLabel, '50th percentile');
    });
  });

  group('WHO values match the published table', () {
    test('boys length-for-age at birth', () {
      // Published day 0: M 49.8842, SD2neg 46.098.
      final t = who.table(GrowthChartType.heightForAge, Sex.male)!;
      expect(t.at(0)!.m, closeTo(49.8842, 0.001));
      expect(t.valueAtZ(0, -2), closeTo(46.098, 0.01));
      expect(t.valueAtZ(0, 0), closeTo(49.884, 0.01));
    });

    test('boys height-for-age at 61 months, from the 5 to 19 year table', () {
      // Published month 61: M 110.2647.
      final t = who.table(GrowthChartType.heightForAge, Sex.male)!;
      expect(t.at(61)!.m, closeTo(110.2647, 0.001));
    });

    test('boys height-for-age at 180 months', () {
      // Published month 180: M 168.958.
      final t = who.table(GrowthChartType.heightForAge, Sex.male)!;
      expect(t.at(180)!.m, closeTo(168.958, 0.001));
    });

    test('the length to height step at age two is preserved', () {
      // WHO measures recumbent length up to day 730 and standing height from
      // day 731, which is a real drop of about 0.7 cm in the median. Thinning
      // the table must not smooth that away.
      final t = who.table(GrowthChartType.heightForAge, Sex.male)!;
      const day = 1 / daysPerMonth;
      final before = t.at(730 * day)!.m; // published 87.8018
      final after = t.at(731 * day)!.m; // published 87.1303
      expect(before, closeTo(87.8018, 0.01));
      expect(after, closeTo(87.1303, 0.01));
      expect(before - after, closeTo(0.6715, 0.02));
    });
  });

  group('thinning stayed within tolerance', () {
    test('WHO percentiles move smoothly, with no interpolation spikes', () {
      // Walk each WHO chart month by month and confirm the median never jumps
      // implausibly between neighbouring ages. The one legitimate jump is the
      // length/height switch at age two, which is asserted above.
      for (final chart in GrowthChartType.values) {
        for (final sex in [Sex.male, Sex.female]) {
          final t = who.table(chart, sex)!;
          double? previous;
          for (var age = t.minAgeMonths; age <= t.maxAgeMonths; age += 0.5) {
            final m = t.at(age)!.m;
            if (previous != null && (age < 23.9 || age > 24.1)) {
              // Real growth is fastest in the first weeks (a newborn can gain
              // well over 10% of its birth weight in a fortnight), so the bar
              // only tightens once growth settles down. At older ages a jump
              // this size could only come from a broken table.
              final limit = age < 3
                  ? 0.20
                  : age < 12
                      ? 0.08
                      : 0.03;
              final change = (m - previous).abs() / previous;
              expect(change, lessThan(limit),
                  reason: '${chart.name}/$sex jumped ${change * 100}% '
                      'at $age months');
            }
            previous = m;
          }
        }
      }
    });
  });

  group('sanity against real-world expectations', () {
    test('a typical newborn boy is near the middle of the WHO chart', () {
      final r = who.evaluate(
        chart: GrowthChartType.heightForAge,
        sex: Sex.male,
        ageMonths: 0,
        value: 50,
      )!;
      expect(r.percentile, greaterThan(40));
      expect(r.percentile, lessThan(60));
    });

    test('a very short 10 year old lands low, a very tall one lands high', () {
      final short = cdc.evaluate(
        chart: GrowthChartType.heightForAge,
        sex: Sex.female,
        ageMonths: 120.5,
        value: 126,
      )!;
      final tall = cdc.evaluate(
        chart: GrowthChartType.heightForAge,
        sex: Sex.female,
        ageMonths: 120.5,
        value: 150,
      )!;
      expect(short.percentile, closeTo(3, 0.5));
      expect(tall.percentile, greaterThan(95));
      expect(short.zScore, lessThan(tall.zScore));
    });

    test('BMI for an average school-age child sits mid-chart', () {
      final r = cdc.evaluate(
        chart: GrowthChartType.bmiForAge,
        sex: Sex.male,
        ageMonths: 96,
        value: 16,
      )!;
      expect(r.percentile, greaterThan(20));
      expect(r.percentile, lessThan(80));
    });

    test('the two references broadly agree where they overlap', () {
      // Different populations, so they are not identical, but a measurement
      // should not land in wildly different places on the two charts.
      for (final age in [36.0, 60.0, 120.0, 180.0]) {
        final height =
            who.table(GrowthChartType.heightForAge, Sex.male)!.at(age)!.m;
        final onCdc = cdc.evaluate(
          chart: GrowthChartType.heightForAge,
          sex: Sex.male,
          ageMonths: age,
          value: height,
        )!;
        expect(onCdc.percentile, greaterThan(25),
            reason: 'WHO median at $age months read as ${onCdc.percentile} '
                'on CDC');
        expect(onCdc.percentile, lessThan(75));
      }
    });
  });
}
