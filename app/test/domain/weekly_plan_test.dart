import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/domain/models/enums.dart';
import 'package:injection_tracker/domain/services/weekly_plan.dart';

void main() {
  group('HhMm', () {
    test('parses a valid time to minutes from midnight', () {
      expect(HhMm.toMinutes('00:00'), 0);
      expect(HhMm.toMinutes('08:30'), 510);
      expect(HhMm.toMinutes('23:59'), 1439);
    });

    test('rejects anything malformed rather than guessing', () {
      expect(HhMm.toMinutes(null), isNull);
      expect(HhMm.toMinutes(''), isNull);
      expect(HhMm.toMinutes('8'), isNull);
      expect(HhMm.toMinutes('08'), isNull);
      expect(HhMm.toMinutes('08:30:00'), isNull);
      expect(HhMm.toMinutes('ab:cd'), isNull);
      expect(HhMm.toMinutes('24:00'), isNull);
      expect(HhMm.toMinutes('12:60'), isNull);
      expect(HhMm.toMinutes('-1:00'), isNull);
    });

    test('formats with leading zeros', () {
      expect(HhMm.format(8, 5), '08:05');
      expect(HhMm.format(20, 0), '20:00');
    });

    test('normalize round-trips valid values and drops junk', () {
      expect(HhMm.normalize('8:5'), '08:05');
      expect(HhMm.normalize('20:00'), '20:00');
      expect(HhMm.normalize('nonsense'), isNull);
      expect(HhMm.normalize(null), isNull);
    });
  });

  group('Weekdays', () {
    test('labels are Monday-first and clamp out-of-range input', () {
      expect(Weekdays.short(1), 'Mon');
      expect(Weekdays.long(7), 'Sunday');
      expect(Weekdays.short(0), 'Mon');
      expect(Weekdays.short(99), 'Mon');
    });

    test('describes a set of days the way a person would', () {
      expect(Weekdays.describe({}), 'No days');
      expect(Weekdays.describe({1, 2, 3, 4, 5, 6, 7}), 'Every day');
      expect(Weekdays.describe({1, 2, 3, 4, 5}), 'Weekdays');
      expect(Weekdays.describe({6, 7}), 'Weekends');
      expect(Weekdays.describe({1, 3, 5}), 'Mon, Wed, Fri');
      expect(Weekdays.describe({5, 1, 3}), 'Mon, Wed, Fri');
    });

    test('ignores days outside 1 to 7', () {
      expect(Weekdays.describe({0, 1, 3, 5, 9}), 'Mon, Wed, Fri');
    });
  });

  group('WeeklyPlan when personalization is off', () {
    final plan = WeeklyPlan.resolve(
      personalized: false,
      overrides: [
        // Stale rows from a plan that was switched off: they must be ignored.
        const DayOverride(weekday: 3, doseValue: 99, reminderTime: '06:00'),
      ],
      scheduledWeekdays: {1, 3, 5},
      defaultDoseValue: 0.6,
      defaultDoseUnit: DoseUnit.mg,
      defaultReminderTime: '20:00',
    );

    test('every day mirrors the medication defaults', () {
      for (final weekday in Weekdays.all) {
        final day = plan.forWeekday(weekday);
        expect(day.doseValue, 0.6);
        expect(day.doseUnit, DoseUnit.mg);
        expect(day.reminderTime, '20:00');
        expect(day.hasDoseOverride, isFalse);
        expect(day.hasReminderOverride, isFalse);
      }
    });

    test('active days come from the base schedule', () {
      expect(plan.activeWeekdays, {1, 3, 5});
      expect(plan.forWeekday(1).isActive, isTrue);
      expect(plan.forWeekday(2).isActive, isFalse);
    });

    test('nothing varies', () {
      expect(plan.dosesVary, isFalse);
      expect(plan.remindersVary, isFalse);
      expect(plan.hasAnyReminder, isTrue);
      expect(plan.summary, 'Mon, Wed, Fri');
    });
  });

  group('WeeklyPlan with a full personalized plan', () {
    final plan = WeeklyPlan.resolve(
      personalized: true,
      overrides: const [
        DayOverride(weekday: 1, doseValue: 0.4, reminderTime: '07:00'),
        DayOverride(weekday: 2, isActive: false),
        DayOverride(weekday: 3, doseValue: 0.8, reminderTime: '21:00'),
        DayOverride(weekday: 4, isActive: false),
        DayOverride(weekday: 5, doseValue: 0.4, reminderTime: '07:00'),
        DayOverride(weekday: 6, isActive: false),
        DayOverride(weekday: 7, isActive: false),
      ],
      scheduledWeekdays: {1, 2, 3, 4, 5, 6, 7},
      defaultDoseValue: 0.6,
      defaultReminderTime: '20:00',
    );

    test('each day resolves to its own dose and time', () {
      expect(plan.forWeekday(1).doseValue, 0.4);
      expect(plan.forWeekday(3).doseValue, 0.8);
      expect(plan.forWeekday(1).reminderTime, '07:00');
      expect(plan.forWeekday(3).reminderTime, '21:00');
      expect(plan.forWeekday(1).hasDoseOverride, isTrue);
      expect(plan.forWeekday(1).hasReminderOverride, isTrue);
    });

    test('the stored plan wins over the base schedule for which days are on',
        () {
      expect(plan.activeWeekdays, {1, 3, 5});
    });

    test('reports what varies', () {
      expect(plan.dosesVary, isTrue);
      expect(plan.remindersVary, isTrue);
      expect(plan.summary, 'Mon, Wed, Fri, doses and times vary by day');
    });

    test('forDate picks the plan for that weekday', () {
      // 2026-09-07 is a Monday.
      expect(plan.forDate(DateTime(2026, 9, 7)).doseValue, 0.4);
      expect(plan.forDate(DateTime(2026, 9, 9)).doseValue, 0.8); // Wednesday
    });

    test('reminderMinutes converts for the scheduler', () {
      expect(plan.forWeekday(1).reminderMinutes, 7 * 60);
      expect(plan.forWeekday(3).reminderMinutes, 21 * 60);
    });

    test('nextActiveDate finds the next injection day', () {
      // Tuesday 2026-09-08 is off, so the next one is Wednesday the 9th.
      expect(plan.nextActiveDate(DateTime(2026, 9, 8)), DateTime(2026, 9, 9));
      // Monday itself counts.
      expect(plan.nextActiveDate(DateTime(2026, 9, 7)), DateTime(2026, 9, 7));
      // From Saturday it wraps to the following Monday.
      expect(plan.nextActiveDate(DateTime(2026, 9, 12)), DateTime(2026, 9, 14));
    });
  });

  group('WeeklyPlan with a partial or broken plan', () {
    test('a weekday with no row inherits everything', () {
      final plan = WeeklyPlan.resolve(
        personalized: true,
        overrides: const [
          DayOverride(weekday: 1, doseValue: 0.4),
        ],
        scheduledWeekdays: {1, 2, 3},
        defaultDoseValue: 0.6,
        defaultReminderTime: '20:00',
      );
      expect(plan.forWeekday(1).doseValue, 0.4);
      // No row for Tuesday: dose, time and activity all come from the defaults.
      expect(plan.forWeekday(2).doseValue, 0.6);
      expect(plan.forWeekday(2).reminderTime, '20:00');
      expect(plan.forWeekday(2).isActive, isTrue);
      expect(plan.forWeekday(4).isActive, isFalse);
    });

    test('a row with only a time keeps inheriting the dose', () {
      final plan = WeeklyPlan.resolve(
        personalized: true,
        overrides: const [DayOverride(weekday: 6, reminderTime: '09:30')],
        scheduledWeekdays: const {1, 2, 3, 4, 5, 6, 7},
        defaultDoseValue: 1.2,
        defaultReminderTime: '20:00',
      );
      expect(plan.forWeekday(6).reminderTime, '09:30');
      expect(plan.forWeekday(6).doseValue, 1.2);
      expect(plan.forWeekday(6).hasDoseOverride, isFalse);
    });

    test('junk weekdays are dropped instead of corrupting the plan', () {
      final plan = WeeklyPlan.resolve(
        personalized: true,
        overrides: const [
          DayOverride(weekday: 0, doseValue: 9),
          DayOverride(weekday: 8, doseValue: 9),
          DayOverride(weekday: 2, doseValue: 0.5),
        ],
        scheduledWeekdays: {1, 2},
        defaultDoseValue: 0.6,
      );
      expect(plan.all, hasLength(7));
      expect(plan.forWeekday(2).doseValue, 0.5);
      expect(plan.forWeekday(1).doseValue, 0.6);
    });

    test('an unparseable time falls back rather than scheduling nonsense', () {
      final plan = WeeklyPlan.resolve(
        personalized: true,
        overrides: const [DayOverride(weekday: 1, reminderTime: '25:99')],
        scheduledWeekdays: {1},
        defaultReminderTime: '20:00',
      );
      expect(plan.forWeekday(1).reminderTime, '20:00');
      expect(plan.forWeekday(1).hasReminderOverride, isFalse);
    });

    test('no reminder anywhere reports as none', () {
      final plan = WeeklyPlan.resolve(
        personalized: false,
        overrides: const [],
        scheduledWeekdays: {1, 2, 3, 4, 5, 6, 7},
      );
      expect(plan.hasAnyReminder, isFalse);
      expect(plan.remindersVary, isFalse);
      expect(plan.defaultReminderTime, isNull);
      expect(plan.nextActiveDate(DateTime(2026, 9, 7)), DateTime(2026, 9, 7));
    });

    test('a plan with no active day at all returns no next date', () {
      final plan = WeeklyPlan.resolve(
        personalized: true,
        overrides: [
          for (final d in Weekdays.all) DayOverride(weekday: d, isActive: false),
        ],
        scheduledWeekdays: const {},
      );
      expect(plan.activeWeekdays, isEmpty);
      expect(plan.nextActiveDate(DateTime(2026, 9, 7)), isNull);
      expect(plan.summary, 'No days');
      // Nothing is active, so nothing can "vary".
      expect(plan.dosesVary, isFalse);
      expect(plan.remindersVary, isFalse);
    });

    test('a day with no dose set anywhere resolves to null, not zero', () {
      final plan = WeeklyPlan.resolve(
        personalized: false,
        overrides: const [],
        scheduledWeekdays: {1},
      );
      expect(plan.forWeekday(1).doseValue, isNull);
      expect(plan.forWeekday(1).doseUnit, DoseUnit.mg);
    });
  });

  group('varying detection only looks at active days', () {
    test('an inactive day with a different dose does not count as varying', () {
      final plan = WeeklyPlan.resolve(
        personalized: true,
        overrides: const [
          DayOverride(weekday: 1, doseValue: 0.5),
          DayOverride(weekday: 2, isActive: false, doseValue: 9.9),
          DayOverride(weekday: 3, doseValue: 0.5),
        ],
        scheduledWeekdays: {1, 2, 3},
        defaultDoseValue: 0.5,
      );
      expect(plan.activeWeekdays, {1, 3});
      expect(plan.dosesVary, isFalse);
      expect(plan.summary, 'Mon, Wed');
    });

    test('a day with no reminder counts as different from one that has a time',
        () {
      final plan = WeeklyPlan.resolve(
        personalized: true,
        overrides: const [
          DayOverride(weekday: 1, reminderTime: '08:00'),
          DayOverride(weekday: 2),
        ],
        scheduledWeekdays: {1, 2},
        defaultReminderTime: null,
      );
      expect(plan.remindersVary, isTrue);
      expect(plan.summary, 'Mon, Tue, times vary by day');
    });
  });

  group('DayOverride.copyWith', () {
    const base = DayOverride(
      weekday: 3,
      doseValue: 0.5,
      doseUnit: DoseUnit.mg,
      reminderTime: '20:00',
    );

    test('leaves untouched fields alone', () {
      final next = base.copyWith(isActive: false);
      expect(next.weekday, 3);
      expect(next.doseValue, 0.5);
      expect(next.reminderTime, '20:00');
      expect(next.isActive, isFalse);
    });

    test('can explicitly clear a field back to null', () {
      final next = base.copyWith(doseValue: null, reminderTime: null);
      expect(next.doseValue, isNull);
      expect(next.reminderTime, isNull);
      expect(next.doseUnit, DoseUnit.mg);
    });
  });
}
