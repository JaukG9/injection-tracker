import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/domain/models/enums.dart';
import 'package:injection_tracker/domain/services/growth_math.dart';
import 'package:injection_tracker/features/growth/presentation/growth_entry_form.dart';

/// The checks that stand between a mistyped measurement and a wrong percentile.
void main() {
  group('GrowthLimits', () {
    test('accepts anything a real person could measure', () {
      expect(GrowthLimits.heightIsPlausible(50), isTrue); // a newborn
      expect(GrowthLimits.heightIsPlausible(122.5), isTrue);
      expect(GrowthLimits.heightIsPlausible(210), isTrue); // very tall adult
      expect(GrowthLimits.weightIsPlausible(3.4), isTrue); // a newborn
      expect(GrowthLimits.weightIsPlausible(75), isTrue);
    });

    test('rejects the values a slip of the finger produces', () {
      expect(GrowthLimits.heightIsPlausible(5), isFalse);
      expect(GrowthLimits.heightIsPlausible(1200), isFalse);
      expect(GrowthLimits.weightIsPlausible(0.01), isFalse);
      expect(GrowthLimits.weightIsPlausible(5000), isFalse);
    });
  });

  group('parseGrowthEntry in metric', () {
    ({dynamic values, dynamic errors}) parse(String h, String w) =>
        parseGrowthEntry(
          heightText: h,
          weightText: w,
          units: UnitSystem.metric,
        );

    test('accepts a height and a weight', () {
      final r = parse('122.5', '24');
      expect(r.errors.isEmpty, isTrue);
      expect(r.values!.heightCm, 122.5);
      expect(r.values!.weightKg, 24);
    });

    test('accepts height only, or weight only', () {
      final heightOnly = parse('122.5', '');
      expect(heightOnly.values!.heightCm, 122.5);
      expect(heightOnly.values!.weightKg, isNull);

      final weightOnly = parse('  ', '24');
      expect(weightOnly.values!.heightCm, isNull);
      expect(weightOnly.values!.weightKg, 24);
    });

    test('rejects an entry with nothing in it', () {
      final r = parse('', '  ');
      expect(r.values, isNull);
      expect(r.errors.form, 'Enter a height, a weight, or both.');
      expect(r.errors.height, isNull);
      expect(r.errors.weight, isNull);
    });

    test('rejects zero, negatives and non-numbers, per field', () {
      expect(parse('0', '').errors.height, isNotNull);
      expect(parse('-5', '').errors.height, isNotNull);
      expect(parse('abc', '').errors.height, isNotNull);
      expect(parse('', '0').errors.weight, isNotNull);
      expect(parse('', 'twenty').errors.weight, isNotNull);
    });

    test('flags an out-of-range value against the right field', () {
      final tooTall = parse('1200', '24');
      expect(tooTall.values, isNull);
      expect(tooTall.errors.height, contains('out of range'));
      expect(tooTall.errors.weight, isNull);

      final tooHeavy = parse('122', '5000');
      expect(tooHeavy.errors.weight, contains('out of range'));
      expect(tooHeavy.errors.height, isNull);
    });

    test('reports both fields at once when both are wrong', () {
      final r = parse('-1', 'abc');
      expect(r.errors.height, isNotNull);
      expect(r.errors.weight, isNotNull);
      expect(r.values, isNull);
    });
  });

  group('parseGrowthEntry in imperial', () {
    ({dynamic values, dynamic errors}) parse(String h, String w) =>
        parseGrowthEntry(
          heightText: h,
          weightText: w,
          units: UnitSystem.imperial,
        );

    test('converts inches and pounds to canonical units', () {
      final r = parse('48', '53');
      expect(r.values!.heightCm, closeTo(48 * 2.54, 1e-9));
      expect(r.values!.weightKg, closeTo(53 * 0.453592, 1e-9));
    });

    test('range checks run against the converted value, not the typed one', () {
      // 120 inches is over 3 metres: implausible even though 120 cm is fine.
      final r = parse('120', '');
      expect(r.values, isNull);
      expect(r.errors.height, contains('in'));
    });

    test('a plausible imperial height is accepted', () {
      expect(parse('20', '').values!.heightCm, closeTo(50.8, 1e-9));
    });

    test('the error names the unit the user is actually typing in', () {
      expect(parse('1200', '').errors.height, contains('in'));
      expect(parse('', '9000').errors.weight, contains('lb'));
    });
  });

  test('a value on the exact limit is accepted', () {
    final r = parseGrowthEntry(
      heightText: '${GrowthLimits.minHeightCm}',
      weightText: '${GrowthLimits.maxWeightKg}',
      units: UnitSystem.metric,
    );
    expect(r.errors.isEmpty, isTrue);
    expect(r.values!.heightCm, GrowthLimits.minHeightCm);
    expect(r.values!.weightKg, GrowthLimits.maxWeightKg);
  });
}
