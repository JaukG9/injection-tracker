import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/models/enums.dart';
import '../../domain/services/weekly_plan.dart';
import '../local/database/app_database.dart';

/// Reads and writes a medication's per-weekday plan.
///
/// The plan is stored in two places on purpose. [DaySchedules] holds the
/// per-day dose and reminder overrides, while the medication's own
/// `scheduleType`/`scheduleConfig` keeps holding which days are expected. That
/// way adherence, the calendar and the PDF report carry on reading the single
/// schedule they always read, and turning personalization off leaves a
/// perfectly ordinary medication behind.
class ScheduleRepository {
  ScheduleRepository(this._db);

  final AppDatabase _db;

  /// Deterministic row id, so saving a plan twice can never duplicate a day.
  static String rowId(String medicationId, int weekday) =>
      '${medicationId}_$weekday';

  Stream<List<DayScheduleRow>> watchForMedication(String medicationId) {
    return (_db.select(_db.daySchedules)
          ..where((t) => t.medicationId.equals(medicationId))
          ..orderBy([(t) => OrderingTerm(expression: t.weekday)]))
        .watch();
  }

  Future<List<DayScheduleRow>> forMedication(String medicationId) {
    return (_db.select(_db.daySchedules)
          ..where((t) => t.medicationId.equals(medicationId))
          ..orderBy([(t) => OrderingTerm(expression: t.weekday)]))
        .get();
  }

  /// Saves a whole schedule atomically.
  ///
  /// Writes the day rows, flips the medication's personalization flag, and
  /// rewrites the base schedule so the rest of the app (adherence, calendar,
  /// PDF report) keeps reading the single schedule it always has. The
  /// medication's own reminder time is kept in step too, so a non-personalized
  /// reading of the data still makes sense.
  Future<void> savePlan({
    required String profileId,
    required String medicationId,
    required ScheduleType scheduleType,
    int everyNDays = 2,
    required bool personalized,
    required Set<int> activeWeekdays,
    required List<DayOverride> days,
    required String? reminderTime,
  }) async {
    // Guard against a schedule where nothing is ever due.
    final active = activeWeekdays.where((d) => d >= 1 && d <= 7).toSet();
    final activeDays = active.isEmpty ? Weekdays.all.toSet() : active;
    final interval = everyNDays < 1 ? 1 : everyNDays;
    final byWeekday = scheduleType != ScheduleType.everyNDays;
    final effectiveType = !byWeekday
        ? ScheduleType.everyNDays
        : (activeDays.length == 7
            ? ScheduleType.daily
            : ScheduleType.specificWeekdays);

    await _db.transaction(() async {
      await (_db.delete(_db.daySchedules)
            ..where((t) => t.medicationId.equals(medicationId)))
          .go();

      if (personalized && byWeekday) {
        for (final weekday in Weekdays.all) {
          final d = days.firstWhere(
            (o) => o.weekday == weekday,
            orElse: () => DayOverride(weekday: weekday),
          );
          await _db.into(_db.daySchedules).insert(
                DaySchedulesCompanion.insert(
                  id: rowId(medicationId, weekday),
                  profileId: profileId,
                  medicationId: medicationId,
                  weekday: weekday,
                  isActive: Value(activeDays.contains(weekday)),
                  doseValue: Value(d.doseValue),
                  doseUnit: Value(d.doseUnit?.name),
                  reminderTime: Value(HhMm.normalize(d.reminderTime)),
                ),
              );
        }
      }

      await (_db.update(_db.medications)
            ..where((t) => t.id.equals(medicationId)))
          .write(MedicationsCompanion(
        perDayEnabled: Value(personalized && byWeekday),
        scheduleType: Value(effectiveType.name),
        scheduleConfig: Value(switch (effectiveType) {
          ScheduleType.daily => '{}',
          ScheduleType.everyNDays => jsonEncode({'n': interval}),
          ScheduleType.specificWeekdays =>
            jsonEncode({'weekdays': activeDays.toList()..sort()}),
        }),
        reminderTime: Value(HhMm.normalize(reminderTime)),
      ));
    });
  }

  /// Sets the reminder time every day inherits when it has no time of its own.
  /// This is what the simple on/off switch in Settings uses.
  Future<void> setBaseReminder(String medicationId, String? hhmm) {
    return (_db.update(_db.medications)..where((t) => t.id.equals(medicationId)))
        .write(MedicationsCompanion(reminderTime: Value(HhMm.normalize(hhmm))));
  }

  /// Turns every reminder off: the inherited time and any per-day times.
  ///
  /// Clearing both matters, because a per-day time would otherwise survive the
  /// switch being turned off and keep firing.
  Future<void> clearReminders(String medicationId) async {
    await _db.transaction(() async {
      await (_db.update(_db.medications)
            ..where((t) => t.id.equals(medicationId)))
          .write(const MedicationsCompanion(reminderTime: Value(null)));
      await (_db.update(_db.daySchedules)
            ..where((t) => t.medicationId.equals(medicationId)))
          .write(const DaySchedulesCompanion(reminderTime: Value(null)));
    });
  }

  /// Turns personalization off and drops the day rows, leaving the medication's
  /// single dose and reminder in charge again. The active days are preserved,
  /// so the user does not silently lose which days they inject on.
  Future<void> clearPlan(String medicationId) async {
    await _db.transaction(() async {
      await (_db.delete(_db.daySchedules)
            ..where((t) => t.medicationId.equals(medicationId)))
          .go();
      await (_db.update(_db.medications)
            ..where((t) => t.id.equals(medicationId)))
          .write(const MedicationsCompanion(perDayEnabled: Value(false)));
    });
  }
}

/// Reads a medication's stored schedule config into the set of weekdays it
/// expects a dose on. Tolerates a missing or malformed config by falling back
/// to every day, which is what an unconfigured medication has always meant.
Set<int> scheduledWeekdaysFor(MedicationRow? med) {
  if (med == null) return Weekdays.all.toSet();
  final type = ScheduleType.fromName(med.scheduleType);
  if (type != ScheduleType.specificWeekdays) return Weekdays.all.toSet();
  try {
    final cfg = jsonDecode(med.scheduleConfig) as Map<String, dynamic>;
    final days = (cfg['weekdays'] as List?)
            ?.map((e) => (e as num).toInt())
            .where((d) => d >= 1 && d <= 7)
            .toSet() ??
        const <int>{};
    return days.isEmpty ? Weekdays.all.toSet() : days;
  } catch (_) {
    return Weekdays.all.toSet();
  }
}

/// The interval stored on an every-N-days medication, defaulting to 2 when the
/// config is missing or unreadable.
int everyNDaysFor(MedicationRow? med) {
  if (med == null) return 2;
  try {
    final cfg = jsonDecode(med.scheduleConfig) as Map<String, dynamic>;
    final n = (cfg['n'] as num?)?.toInt();
    return n == null || n < 1 ? 2 : n;
  } catch (_) {
    return 2;
  }
}

/// Builds the resolved weekly plan for a medication from its row and day rows.
WeeklyPlan weeklyPlanFor(MedicationRow? med, List<DayScheduleRow> rows) {
  return WeeklyPlan.resolve(
    personalized: med?.perDayEnabled ?? false,
    overrides: [
      for (final r in rows)
        DayOverride(
          weekday: r.weekday,
          isActive: r.isActive,
          doseValue: r.doseValue,
          doseUnit: r.doseUnit == null ? null : DoseUnit.fromName(r.doseUnit),
          reminderTime: r.reminderTime,
        ),
    ],
    scheduledWeekdays: scheduledWeekdaysFor(med),
    defaultDoseValue: med?.defaultDoseValue,
    defaultDoseUnit: DoseUnit.fromName(med?.defaultDoseUnit),
    defaultReminderTime: med?.reminderTime,
  );
}
