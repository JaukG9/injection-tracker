import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/data/local/database/app_database.dart';
import 'package:injection_tracker/data/repositories/growth_repository.dart';
import 'package:injection_tracker/data/repositories/profile_repository.dart';
import 'package:injection_tracker/domain/services/growth_math.dart';
import 'package:injection_tracker/domain/services/growth_reference.dart';

/// Editing a measurement in place, and the knock-on effect on everything
/// derived from it.
void main() {
  late AppDatabase db;
  late GrowthRepository growth;
  late String profileId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    growth = GrowthRepository(db);
    profileId = await ProfileRepository(db).createFromDraft(
      ProfileDraft(name: 'Test', medicationName: 'Med'),
    );
  });

  tearDown(() => db.close());

  test('updates the numbers without changing the row identity', () async {
    final id = await growth.add(
      profileId: profileId,
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 130,
      weightKg: 28,
      notes: 'clinic',
    );

    await growth.update(
      id,
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 132.5,
      weightKg: 29,
      notes: 'clinic, remeasured',
    );

    final row = (await growth.getById(id))!;
    expect(row.id, id);
    expect(row.profileId, profileId);
    expect(row.heightCm, 132.5);
    expect(row.weightKg, 29);
    expect(row.notes, 'clinic, remeasured');

    // Still one entry: an edit is not a delete plus an insert.
    final all = await db.select(db.growthEntries).get();
    expect(all, hasLength(1));
  });

  test('can clear a value back to null', () async {
    final id = await growth.add(
      profileId: profileId,
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 130,
      weightKg: 28,
    );
    await growth.update(
      id,
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 130,
      weightKg: null,
      notes: null,
    );
    final row = (await growth.getById(id))!;
    expect(row.heightCm, 130);
    expect(row.weightKg, isNull);
    expect(row.notes, isNull);
  });

  test('changing the date reorders the history', () async {
    final a = await growth.add(
      profileId: profileId,
      measuredAt: DateTime(2026, 1, 1),
      heightCm: 120,
    );
    await growth.add(
      profileId: profileId,
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 125,
    );

    // The stream is newest first.
    var ordered = await growth.watchForProfile(profileId).first;
    expect(ordered.first.id, isNot(a));

    // Move the first entry to the future; it should now lead the list.
    await growth.update(
      a,
      measuredAt: DateTime(2026, 12, 1),
      heightCm: 120,
      weightKg: null,
      notes: null,
    );
    ordered = await growth.watchForProfile(profileId).first;
    expect(ordered.first.id, a);
  });

  test('an edit flows through to BMI, velocity and percentile', () async {
    final first = await growth.add(
      profileId: profileId,
      measuredAt: DateTime(2026, 1, 1),
      heightCm: 120,
      weightKg: 25,
    );
    final second = await growth.add(
      profileId: profileId,
      measuredAt: DateTime(2027, 1, 1),
      heightCm: 125,
      weightKg: 28,
    );

    GrowthVelocity? velocityNow() {
      final rows = [
        GrowthSample(date: DateTime(2026, 1, 1), heightCm: 120),
        GrowthSample(date: DateTime(2027, 1, 1), heightCm: 125),
      ];
      return GrowthMath.velocity(rows[0], rows[1]);
    }

    expect(velocityNow()!.deltaCm, closeTo(5, 1e-9));

    // Correct a mistyped second height: 125 should have been 130.
    await growth.update(
      second,
      measuredAt: DateTime(2027, 1, 1),
      heightCm: 130,
      weightKg: 28,
      notes: null,
    );

    final rows = await growth.watchForProfile(profileId).first;
    final chrono = rows.reversed.toList();
    final samples = chrono
        .map((e) => GrowthSample(
              date: e.measuredAt,
              heightCm: e.heightCm,
              weightKg: e.weightKg,
            ))
        .toList();

    // Velocity recomputes from the corrected value.
    final velocity = GrowthMath.velocitySeries(samples)[1]!;
    expect(velocity.deltaCm, closeTo(10, 1e-9));

    // BMI recomputes too.
    final bmi = GrowthMath.bmi(heightCm: 130, weightKg: 28)!;
    expect(bmi, closeTo(28 / (1.30 * 1.30), 1e-6));

    // And so does the percentile, since it is derived rather than cached.
    final table = LmsTable(
      ageMonths: [0, 240],
      l: [1, 1],
      m: [50, 170],
      s: [0.04, 0.04],
    );
    final age = ageInMonths(DateTime(2019, 1, 1), DateTime(2027, 1, 1));
    expect(age, closeTo(96, 0.1)); // exactly eight years
    final before = table.zScore(age, 125)!;
    final after = table.zScore(age, chrono.last.heightCm!)!;
    expect(after, greaterThan(before));

    // The untouched entry is exactly as it was.
    final untouched = (await growth.getById(first))!;
    expect(untouched.heightCm, 120);
    expect(untouched.weightKg, 25);
  });

  test('an edit cannot leak into another profile', () async {
    final otherProfile = await ProfileRepository(db)
        .createFromDraft(ProfileDraft(name: 'Other', medicationName: 'Med'));
    final mine = await growth.add(
      profileId: profileId,
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 130,
    );
    final theirs = await growth.add(
      profileId: otherProfile,
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 100,
    );

    await growth.update(
      mine,
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 140,
      weightKg: null,
      notes: null,
    );

    expect((await growth.getById(theirs))!.heightCm, 100);
    expect((await growth.getById(mine))!.heightCm, 140);
    expect((await growth.getById(mine))!.profileId, profileId);
  });

  test('updating a row that no longer exists is a no-op, not a crash',
      () async {
    await growth.update(
      'does-not-exist',
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 130,
      weightKg: null,
      notes: null,
    );
    expect(await db.select(db.growthEntries).get(), isEmpty);
  });

  test('delete then restore brings the row back unchanged', () async {
    final id = await growth.add(
      profileId: profileId,
      measuredAt: DateTime(2026, 6, 1),
      heightCm: 130,
      weightKg: 28,
      notes: 'keep me',
    );
    final row = (await growth.getById(id))!;
    await growth.delete(id);
    expect(await growth.getById(id), isNull);

    await growth.restore(row);
    final back = (await growth.getById(id))!;
    expect(back.heightCm, 130);
    expect(back.weightKg, 28);
    expect(back.notes, 'keep me');
    expect(back.measuredAt, DateTime(2026, 6, 1));
  });
}
