import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/core/constants/app_constants.dart';
import 'package:injection_tracker/data/local/database/app_database.dart';
import 'package:injection_tracker/data/repositories/schedule_repository.dart';
import 'package:injection_tracker/domain/models/enums.dart';
import 'package:injection_tracker/domain/services/weekly_plan.dart';
import 'package:sqlite3/sqlite3.dart';

/// The upgrade path for someone who already has the app installed.
///
/// A version 2 database is built by hand (the schema exactly as it shipped),
/// filled with a realistic profile, then opened with the current code. Nothing
/// they had may change, and everything new has to arrive with a sane default.
const List<String> _v2Schema = [
  'CREATE TABLE "profiles" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, '
      '"date_of_birth" INTEGER NULL, "sex" TEXT NOT NULL DEFAULT \'unspecified\', '
      '"avatar_path" TEXT NULL, "unit_system" TEXT NOT NULL DEFAULT \'imperial\', '
      '"color_seed" INTEGER NULL, "healthcare_provider" TEXT NULL, '
      '"is_archived" INTEGER NOT NULL DEFAULT 0 CHECK ("is_archived" IN (0, 1)), '
      '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
      'PRIMARY KEY ("id"));',
  'CREATE TABLE "medications" ("id" TEXT NOT NULL, "profile_id" TEXT NOT NULL '
      'REFERENCES profiles (id) ON DELETE CASCADE, "name" TEXT NOT NULL, '
      '"concentration" TEXT NULL, "default_dose_value" REAL NULL, '
      '"default_dose_unit" TEXT NOT NULL DEFAULT \'mg\', '
      '"schedule_type" TEXT NOT NULL DEFAULT \'daily\', '
      '"schedule_config" TEXT NOT NULL DEFAULT \'{}\', "reminder_time" TEXT NULL, '
      '"started_at" INTEGER NULL, "notes" TEXT NULL, '
      '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
      '"route" TEXT NOT NULL DEFAULT \'subcutaneous\', "preset_id" TEXT NULL, '
      'PRIMARY KEY ("id"));',
  'CREATE TABLE "dose_changes" ("id" TEXT NOT NULL, "profile_id" TEXT NOT NULL '
      'REFERENCES profiles (id) ON DELETE CASCADE, "medication_id" TEXT NOT NULL '
      'REFERENCES medications (id) ON DELETE CASCADE, "value" REAL NOT NULL, '
      '"unit" TEXT NOT NULL, "effective_from" INTEGER NOT NULL, '
      '"reason" TEXT NULL, "notes" TEXT NULL, PRIMARY KEY ("id"));',
  'CREATE TABLE "injection_sites" ("id" TEXT NOT NULL, "profile_id" TEXT NOT NULL '
      'REFERENCES profiles (id) ON DELETE CASCADE, "site_key" TEXT NOT NULL, '
      '"name" TEXT NOT NULL, "region" TEXT NOT NULL, "body_view" TEXT NOT NULL, '
      '"cx" REAL NOT NULL, "cy" REAL NOT NULL, "rx" REAL NOT NULL, '
      '"ry" REAL NOT NULL, '
      '"is_enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("is_enabled" IN (0, 1)), '
      '"sort_order" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"));',
  'CREATE TABLE "injections" ("id" TEXT NOT NULL, "profile_id" TEXT NOT NULL '
      'REFERENCES profiles (id) ON DELETE CASCADE, "site_id" TEXT NOT NULL '
      'REFERENCES injection_sites (id) ON DELETE CASCADE, '
      '"medication_id" TEXT NULL REFERENCES medications (id) ON DELETE SET NULL, '
      '"injected_at" INTEGER NOT NULL, "dose_value" REAL NULL, '
      '"dose_unit" TEXT NULL, "notes" TEXT NULL, '
      '"tags" TEXT NOT NULL DEFAULT \'[]\', '
      '"skipped" INTEGER NOT NULL DEFAULT 0 CHECK ("skipped" IN (0, 1)), '
      '"skipped_reason" TEXT NULL, "created_at" INTEGER NOT NULL, '
      'PRIMARY KEY ("id"));',
  'CREATE TABLE "growth_entries" ("id" TEXT NOT NULL, "profile_id" TEXT NOT NULL '
      'REFERENCES profiles (id) ON DELETE CASCADE, "measured_at" INTEGER NOT NULL, '
      '"height_cm" REAL NULL, "weight_kg" REAL NULL, "notes" TEXT NULL, '
      '"source" TEXT NOT NULL DEFAULT \'manual\', '
      '"tags" TEXT NOT NULL DEFAULT \'[]\', PRIMARY KEY ("id"));',
  'CREATE TABLE "app_metas" ("id" TEXT NOT NULL DEFAULT \'app\', '
      '"active_profile_id" TEXT NULL, '
      '"app_lock_enabled" INTEGER NOT NULL DEFAULT 0 '
      'CHECK ("app_lock_enabled" IN (0, 1)), "last_backup_at" INTEGER NULL, '
      '"theme_mode" TEXT NOT NULL DEFAULT \'system\', '
      '"onboarding_complete" INTEGER NOT NULL DEFAULT 0 '
      'CHECK ("onboarding_complete" IN (0, 1)), PRIMARY KEY ("id"));',
];

/// Seconds since the epoch, which is how drift stores a DateTime by default.
int ms(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

Database buildV2Database() {
  final raw = sqlite3.openInMemory();
  for (final statement in _v2Schema) {
    raw.execute(statement);
  }
  raw.execute('PRAGMA user_version = 2');

  // A user mid-treatment: a profile, a medication on Mon/Wed/Fri with an
  // evening reminder, a dose history, logged injections and growth entries.
  raw.execute(
    'INSERT INTO profiles (id, name, date_of_birth, sex, unit_system, '
    'healthcare_provider, is_archived, created_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?)',
    [
      'p1',
      'Existing User',
      ms(DateTime(2016, 4, 12)),
      'female',
      'metric',
      'Dr. Rivera',
      ms(DateTime(2026, 1, 1)),
      ms(DateTime(2026, 1, 1)),
    ],
  );
  raw.execute(
    'INSERT INTO medications (id, profile_id, name, default_dose_value, '
    'default_dose_unit, schedule_type, schedule_config, reminder_time, '
    'started_at, is_active, route, preset_id) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)',
    [
      'm1',
      'p1',
      'Growth hormone',
      0.7,
      'mg',
      'specificWeekdays',
      '{"weekdays":[1,3,5]}',
      '20:00',
      ms(DateTime(2026, 1, 1)),
      'subcutaneous',
      'gh_daily',
    ],
  );
  raw.execute(
    'INSERT INTO dose_changes (id, profile_id, medication_id, value, unit, '
    'effective_from, reason) VALUES (?, ?, ?, ?, ?, ?, ?)',
    ['d1', 'p1', 'm1', 0.7, 'mg', ms(DateTime(2026, 1, 1)), 'Initial dose'],
  );
  raw.execute(
    'INSERT INTO injection_sites (id, profile_id, site_key, name, region, '
    'body_view, cx, cy, rx, ry, is_enabled, sort_order) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    ['s1', 'p1', 'leftThigh', 'Left Thigh', 'thigh', 'front', 60, 150, 14, 20, 1, 0],
  );
  raw.execute(
    'INSERT INTO injection_sites (id, profile_id, site_key, name, region, '
    'body_view, cx, cy, rx, ry, is_enabled, sort_order) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    ['s2', 'p1', 'rightArm', 'Right Arm', 'arm', 'front', 110, 80, 10, 14, 0, 1],
  );
  raw.execute(
    'INSERT INTO injections (id, profile_id, site_id, medication_id, '
    'injected_at, dose_value, dose_unit, notes, tags, skipped, created_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, \'[]\', 0, ?)',
    [
      'i1',
      'p1',
      's1',
      'm1',
      ms(DateTime(2026, 8, 3, 20, 5)),
      0.7,
      'mg',
      'fine',
      ms(DateTime(2026, 8, 3, 20, 5)),
    ],
  );
  raw.execute(
    'INSERT INTO growth_entries (id, profile_id, measured_at, height_cm, '
    'weight_kg, notes, source, tags) VALUES (?, ?, ?, ?, ?, ?, ?, \'[]\')',
    ['g1', 'p1', ms(DateTime(2026, 6, 1)), 122.5, 24.0, 'clinic', 'manual'],
  );
  raw.execute(
    'INSERT INTO app_metas (id, active_profile_id, app_lock_enabled, '
    'theme_mode, onboarding_complete) VALUES (?, ?, ?, ?, ?)',
    ['app', 'p1', 1, 'dark', 1],
  );
  return raw;
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.opened(buildV2Database()));
    // Force the migration to run.
    await db.customSelect('SELECT 1').get();
  });

  tearDown(() => db.close());

  test('upgrades the schema version', () async {
    final row =
        await db.customSelect('PRAGMA user_version').getSingle();
    expect(row.data.values.first, 3);
  });

  test('keeps the profile exactly as it was', () async {
    final profile = await (db.select(db.profiles)
          ..where((t) => t.id.equals('p1')))
        .getSingle();
    expect(profile.name, 'Existing User');
    expect(profile.sex, 'female');
    expect(profile.unitSystem, 'metric');
    expect(profile.healthcareProvider, 'Dr. Rivera');
    expect(profile.dateOfBirth, DateTime(2016, 4, 12));
  });

  test('keeps the medication and its schedule untouched', () async {
    final med = await (db.select(db.medications)..where((t) => t.id.equals('m1')))
        .getSingle();
    expect(med.name, 'Growth hormone');
    expect(med.defaultDoseValue, 0.7);
    expect(med.defaultDoseUnit, 'mg');
    expect(med.scheduleType, 'specificWeekdays');
    expect(med.scheduleConfig, '{"weekdays":[1,3,5]}');
    expect(med.reminderTime, '20:00');
    expect(med.route, 'subcutaneous');
    expect(med.presetId, 'gh_daily');
  });

  test('keeps injections, doses, sites and growth entries', () async {
    expect(await db.select(db.injections).get(), hasLength(1));
    expect(await db.select(db.doseChanges).get(), hasLength(1));
    expect(await db.select(db.growthEntries).get(), hasLength(1));

    final growth = await db.select(db.growthEntries).getSingle();
    expect(growth.heightCm, 122.5);
    expect(growth.weightKg, 24.0);
    expect(growth.notes, 'clinic');

    // A site the user had switched off stays switched off.
    final sites = await db.select(db.injectionSites).get();
    final rightArm = sites.firstWhere((s) => s.siteKey == 'rightArm');
    expect(rightArm.isEnabled, isFalse);
  });

  test('keeps app settings, including theme and app lock', () async {
    final meta = await (db.select(db.appMetas)..where((t) => t.id.equals('app')))
        .getSingle();
    expect(meta.activeProfileId, 'p1');
    expect(meta.themeMode, 'dark');
    expect(meta.appLockEnabled, isTrue);
    expect(meta.onboardingComplete, isTrue);
  });

  test('new columns arrive with sensible defaults', () async {
    final profile = await (db.select(db.profiles)
          ..where((t) => t.id.equals('p1')))
        .getSingle();
    expect(profile.growthReference, 'who');

    final med = await (db.select(db.medications)..where((t) => t.id.equals('m1')))
        .getSingle();
    expect(med.perDayEnabled, isFalse);
  });

  test('the update notes are still due for an upgrading user', () async {
    final meta = await (db.select(db.appMetas)..where((t) => t.id.equals('app')))
        .getSingle();
    // Null means this install predates the notes, so they get shown once.
    expect(meta.lastSeenVersion, isNull);
    expect(meta.lastSeenVersion, isNot(AppConstants.appVersion));
  });

  test('the day-schedules table exists and starts empty', () async {
    expect(await db.select(db.daySchedules).get(), isEmpty);
  });

  test('an upgraded medication resolves to the plan it always behaved like',
      () async {
    final med = await (db.select(db.medications)..where((t) => t.id.equals('m1')))
        .getSingle();
    final plan = weeklyPlanFor(med, const []);

    expect(plan.personalized, isFalse);
    expect(plan.activeWeekdays, {1, 3, 5});
    expect(plan.defaultDoseValue, 0.7);
    expect(plan.defaultReminderTime, '20:00');
    expect(plan.dosesVary, isFalse);
    expect(plan.remindersVary, isFalse);
    // Every injection day gets the same dose and time, as before the update.
    for (final weekday in [1, 3, 5]) {
      expect(plan.forWeekday(weekday).doseValue, 0.7);
      expect(plan.forWeekday(weekday).reminderTime, '20:00');
    }
  });

  test('an upgraded profile can then take a personalized plan', () async {
    final schedules = ScheduleRepository(db);
    await schedules.savePlan(
      profileId: 'p1',
      medicationId: 'm1',
      scheduleType: ScheduleType.specificWeekdays,
      personalized: true,
      activeWeekdays: {1, 3, 5},
      days: const [
        DayOverride(weekday: 1, doseValue: 0.5, reminderTime: '07:30'),
        DayOverride(weekday: 3, doseValue: 0.9),
        DayOverride(weekday: 5, doseValue: 0.5),
      ],
      reminderTime: '20:00',
    );

    final med = await (db.select(db.medications)..where((t) => t.id.equals('m1')))
        .getSingle();
    final plan =
        weeklyPlanFor(med, await schedules.forMedication('m1'));
    expect(plan.personalized, isTrue);
    expect(plan.forWeekday(1).doseValue, 0.5);
    expect(plan.forWeekday(3).doseValue, 0.9);
    expect(plan.forWeekday(1).reminderTime, '07:30');
    // Wednesday inherits the medication reminder rather than losing it.
    expect(plan.forWeekday(3).reminderTime, '20:00');

    // The pre-existing injection history is untouched by the schedule change.
    expect(await db.select(db.injections).get(), hasLength(1));
  });

  test('growth entries can be edited after the upgrade', () async {
    await (db.update(db.growthEntries)..where((t) => t.id.equals('g1'))).write(
      GrowthEntriesCompanion(
        heightCm: const Value(123.4),
        measuredAt: Value(DateTime(2026, 6, 2)),
      ),
    );
    final row = await db.select(db.growthEntries).getSingle();
    expect(row.heightCm, 123.4);
    expect(row.measuredAt, DateTime(2026, 6, 2));
    expect(row.weightKg, 24.0);
  });

  test('cascade deletes still fire after the upgrade', () async {
    await (db.delete(db.profiles)..where((t) => t.id.equals('p1'))).go();
    expect(await db.select(db.injections).get(), isEmpty);
    expect(await db.select(db.growthEntries).get(), isEmpty);
    expect(await db.select(db.medications).get(), isEmpty);
    expect(await db.select(db.daySchedules).get(), isEmpty);
  });
}
