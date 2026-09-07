import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/data/local/database/app_database.dart';
import 'package:injection_tracker/data/repositories/profile_repository.dart';
import 'package:injection_tracker/data/repositories/schedule_repository.dart';
import 'package:injection_tracker/domain/models/enums.dart';
import 'package:injection_tracker/domain/services/weekly_plan.dart';

void main() {
  late AppDatabase db;
  late ProfileRepository profiles;
  late ScheduleRepository schedules;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    profiles = ProfileRepository(db);
    schedules = ScheduleRepository(db);
  });

  tearDown(() => db.close());

  Future<({String profileId, MedicationRow medication})> seed({
    ScheduleType scheduleType = ScheduleType.daily,
    double? dose = 0.6,
    String? reminder,
  }) async {
    final profileId = await profiles.createFromDraft(ProfileDraft(
      name: 'Test',
      medicationName: 'Growth hormone',
      doseValue: dose,
      scheduleType: scheduleType,
      reminderTime: reminder,
    ));
    final medication = await (db.select(db.medications)
          ..where((t) => t.profileId.equals(profileId)))
        .getSingle();
    return (profileId: profileId, medication: medication);
  }

  Future<WeeklyPlan> planFor(String medicationId) async {
    final medication = await (db.select(db.medications)
          ..where((t) => t.id.equals(medicationId)))
        .getSingle();
    return weeklyPlanFor(medication, await schedules.forMedication(medicationId));
  }

  group('an untouched medication', () {
    test('resolves to the plain single-dose plan it always had', () async {
      final s = await seed(reminder: '20:00');
      final plan = await planFor(s.medication.id);

      expect(plan.personalized, isFalse);
      expect(plan.activeWeekdays, {1, 2, 3, 4, 5, 6, 7});
      expect(plan.defaultDoseValue, 0.6);
      expect(plan.defaultReminderTime, '20:00');
      expect(plan.dosesVary, isFalse);
      expect(plan.remindersVary, isFalse);
      expect(await schedules.forMedication(s.medication.id), isEmpty);
    });

    test('an every-N-days medication keeps its interval', () async {
      final profileId = await profiles.createFromDraft(ProfileDraft(
        name: 'Interval',
        medicationName: 'Med',
        scheduleType: ScheduleType.everyNDays,
        everyNDays: 3,
      ));
      final medication = await (db.select(db.medications)
            ..where((t) => t.profileId.equals(profileId)))
          .getSingle();
      expect(everyNDaysFor(medication), 3);
      // Weekday-based helpers fall back to every day, which is what the rest of
      // the app has always assumed for an interval schedule.
      expect(scheduledWeekdaysFor(medication), {1, 2, 3, 4, 5, 6, 7});
    });
  });

  group('savePlan', () {
    test('stores per-day doses and keeps the base schedule in step', () async {
      final s = await seed();
      await schedules.savePlan(
        profileId: s.profileId,
        medicationId: s.medication.id,
        scheduleType: ScheduleType.specificWeekdays,
        personalized: true,
        activeWeekdays: {1, 3, 5},
        days: const [
          DayOverride(weekday: 1, doseValue: 0.4),
          DayOverride(weekday: 2, isActive: false),
          DayOverride(weekday: 3, doseValue: 0.8),
          DayOverride(weekday: 4, isActive: false),
          DayOverride(weekday: 5, doseValue: 0.4),
          DayOverride(weekday: 6, isActive: false),
          DayOverride(weekday: 7, isActive: false),
        ],
        reminderTime: null,
      );

      final medication = await (db.select(db.medications)
            ..where((t) => t.id.equals(s.medication.id)))
          .getSingle();
      expect(medication.perDayEnabled, isTrue);
      expect(medication.scheduleType, ScheduleType.specificWeekdays.name);
      expect(
        (jsonDecode(medication.scheduleConfig) as Map)['weekdays'],
        [1, 3, 5],
      );

      final plan = await planFor(s.medication.id);
      expect(plan.forWeekday(1).doseValue, 0.4);
      expect(plan.forWeekday(3).doseValue, 0.8);
      expect(plan.activeWeekdays, {1, 3, 5});
      expect(plan.dosesVary, isTrue);
    });

    test('collapses to a plain daily schedule when all seven days are on',
        () async {
      final s = await seed();
      await schedules.savePlan(
        profileId: s.profileId,
        medicationId: s.medication.id,
        scheduleType: ScheduleType.specificWeekdays,
        personalized: false,
        activeWeekdays: {1, 2, 3, 4, 5, 6, 7},
        days: const [],
        reminderTime: '08:00',
      );
      final medication = await (db.select(db.medications)
            ..where((t) => t.id.equals(s.medication.id)))
          .getSingle();
      expect(medication.scheduleType, ScheduleType.daily.name);
      expect(medication.scheduleConfig, '{}');
      expect(medication.reminderTime, '08:00');
    });

    test('is idempotent: saving twice leaves exactly seven rows', () async {
      final s = await seed();
      for (var i = 0; i < 3; i++) {
        await schedules.savePlan(
          profileId: s.profileId,
          medicationId: s.medication.id,
          scheduleType: ScheduleType.specificWeekdays,
          personalized: true,
          activeWeekdays: {2, 4},
          days: const [
            DayOverride(weekday: 2, doseValue: 1),
            DayOverride(weekday: 4, doseValue: 2),
          ],
          reminderTime: null,
        );
      }
      expect(await schedules.forMedication(s.medication.id), hasLength(7));
    });

    test('refuses to save a week with no active day', () async {
      final s = await seed();
      await schedules.savePlan(
        profileId: s.profileId,
        medicationId: s.medication.id,
        scheduleType: ScheduleType.specificWeekdays,
        personalized: true,
        activeWeekdays: const {},
        days: const [],
        reminderTime: null,
      );
      // Falls back to every day rather than leaving a schedule nothing is due on.
      final plan = await planFor(s.medication.id);
      expect(plan.activeWeekdays, {1, 2, 3, 4, 5, 6, 7});
    });

    test('drops out-of-range weekdays', () async {
      final s = await seed();
      await schedules.savePlan(
        profileId: s.profileId,
        medicationId: s.medication.id,
        scheduleType: ScheduleType.specificWeekdays,
        personalized: true,
        activeWeekdays: const {0, 3, 9},
        days: const [DayOverride(weekday: 3, doseValue: 1)],
        reminderTime: null,
      );
      final plan = await planFor(s.medication.id);
      expect(plan.activeWeekdays, {3});
    });

    test('an interval schedule stores no day rows and is not personalized',
        () async {
      final s = await seed();
      await schedules.savePlan(
        profileId: s.profileId,
        medicationId: s.medication.id,
        scheduleType: ScheduleType.everyNDays,
        everyNDays: 3,
        // Even if the caller asks, per-day settings cannot apply to an interval.
        personalized: true,
        activeWeekdays: {1, 2, 3, 4, 5, 6, 7},
        days: const [DayOverride(weekday: 1, doseValue: 5)],
        reminderTime: '07:30',
      );
      final medication = await (db.select(db.medications)
            ..where((t) => t.id.equals(s.medication.id)))
          .getSingle();
      expect(medication.scheduleType, ScheduleType.everyNDays.name);
      expect(everyNDaysFor(medication), 3);
      expect(medication.perDayEnabled, isFalse);
      expect(await schedules.forMedication(s.medication.id), isEmpty);
    });

    test('normalizes reminder times and discards unparseable ones', () async {
      final s = await seed();
      await schedules.savePlan(
        profileId: s.profileId,
        medicationId: s.medication.id,
        scheduleType: ScheduleType.daily,
        personalized: true,
        activeWeekdays: {1, 2},
        days: const [
          DayOverride(weekday: 1, reminderTime: '7:5'),
          DayOverride(weekday: 2, reminderTime: '99:99'),
        ],
        reminderTime: 'garbage',
      );
      final rows = await schedules.forMedication(s.medication.id);
      expect(rows.firstWhere((r) => r.weekday == 1).reminderTime, '07:05');
      expect(rows.firstWhere((r) => r.weekday == 2).reminderTime, isNull);
      final medication = await (db.select(db.medications)
            ..where((t) => t.id.equals(s.medication.id)))
          .getSingle();
      expect(medication.reminderTime, isNull);
    });
  });

  group('clearPlan', () {
    test('drops the day rows but keeps which days are injection days',
        () async {
      final s = await seed();
      await schedules.savePlan(
        profileId: s.profileId,
        medicationId: s.medication.id,
        scheduleType: ScheduleType.specificWeekdays,
        personalized: true,
        activeWeekdays: {1, 4},
        days: const [
          DayOverride(weekday: 1, doseValue: 0.4),
          DayOverride(weekday: 4, doseValue: 0.9),
        ],
        reminderTime: null,
      );

      await schedules.clearPlan(s.medication.id);

      expect(await schedules.forMedication(s.medication.id), isEmpty);
      final plan = await planFor(s.medication.id);
      expect(plan.personalized, isFalse);
      expect(plan.activeWeekdays, {1, 4});
      // Back to the medication's single dose on every injection day.
      expect(plan.forWeekday(1).doseValue, 0.6);
      expect(plan.forWeekday(4).doseValue, 0.6);
    });
  });

  group('reminder helpers', () {
    test('setBaseReminder becomes the time every day inherits', () async {
      final s = await seed();
      await schedules.setBaseReminder(s.medication.id, '9:5');
      final plan = await planFor(s.medication.id);
      expect(plan.defaultReminderTime, '09:05');
      expect(plan.forWeekday(3).reminderTime, '09:05');
      expect(plan.hasAnyReminder, isTrue);
    });

    test('clearReminders turns off per-day times too, not just the default',
        () async {
      final s = await seed(reminder: '20:00');
      await schedules.savePlan(
        profileId: s.profileId,
        medicationId: s.medication.id,
        scheduleType: ScheduleType.daily,
        personalized: true,
        activeWeekdays: {1, 2, 3, 4, 5, 6, 7},
        days: const [
          DayOverride(weekday: 1, reminderTime: '07:00'),
          DayOverride(weekday: 2, reminderTime: '19:00'),
        ],
        reminderTime: '20:00',
      );
      expect((await planFor(s.medication.id)).remindersVary, isTrue);

      await schedules.clearReminders(s.medication.id);

      final plan = await planFor(s.medication.id);
      expect(plan.hasAnyReminder, isFalse);
      expect(plan.forWeekday(1).reminderTime, isNull);
      expect(plan.defaultReminderTime, isNull);
    });
  });

  group('profile creation with a plan', () {
    test('onboarding can seed a personalized week straight away', () async {
      final profileId = await profiles.createFromDraft(ProfileDraft(
        name: 'Planned',
        medicationName: 'Med',
        doseValue: 1.0,
        scheduleType: ScheduleType.specificWeekdays,
        weekdays: const {1, 3, 5},
        reminderTime: '20:00',
        perDayEnabled: true,
        dayOverrides: const [
          DayOverride(weekday: 1, doseValue: 0.5, reminderTime: '07:00'),
          DayOverride(weekday: 2, isActive: false),
          DayOverride(weekday: 3, doseValue: 1.5),
          DayOverride(weekday: 4, isActive: false),
          DayOverride(weekday: 5, doseValue: 0.5),
          DayOverride(weekday: 6, isActive: false),
          DayOverride(weekday: 7, isActive: false),
        ],
      ));
      final medication = await (db.select(db.medications)
            ..where((t) => t.profileId.equals(profileId)))
          .getSingle();
      expect(medication.perDayEnabled, isTrue);

      final plan = await planFor(medication.id);
      expect(plan.activeWeekdays, {1, 3, 5});
      expect(plan.forWeekday(1).doseValue, 0.5);
      expect(plan.forWeekday(3).doseValue, 1.5);
      expect(plan.forWeekday(1).reminderTime, '07:00');
      // Wednesday has no time of its own, so it inherits.
      expect(plan.forWeekday(3).reminderTime, '20:00');
    });

    test('day rows are scoped to the profile and go when it does', () async {
      final a = await seed();
      await schedules.savePlan(
        profileId: a.profileId,
        medicationId: a.medication.id,
        scheduleType: ScheduleType.daily,
        personalized: true,
        activeWeekdays: {1, 2, 3, 4, 5, 6, 7},
        days: const [DayOverride(weekday: 1, doseValue: 3)],
        reminderTime: null,
      );
      final b = await seed();
      expect(await schedules.forMedication(b.medication.id), isEmpty);
      expect(await schedules.forMedication(a.medication.id), hasLength(7));

      await (db.delete(db.profiles)..where((t) => t.id.equals(a.profileId))).go();
      expect(await schedules.forMedication(a.medication.id), isEmpty);
    });
  });
}
