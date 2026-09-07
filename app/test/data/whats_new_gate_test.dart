import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/core/constants/app_constants.dart';
import 'package:injection_tracker/data/local/database/app_database.dart';
import 'package:injection_tracker/data/repositories/settings_repository.dart';

/// When the "What's new" notes are due, and when they are not.
///
/// The rule is one line, but the ordering behind it matters: finishing
/// onboarding is what sends the router to the dashboard, and the dashboard
/// checks immediately whether the notes are due. If the version stamp lands a
/// moment later than the onboarding flag, a brand new profile is shown notes
/// about the very features it was just set up with.
bool notesAreDue(AppMetaRow meta) =>
    meta.onboardingComplete && meta.lastSeenVersion != AppConstants.appVersion;

void main() {
  late AppDatabase db;
  late SettingsRepository settings;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = SettingsRepository(db);
    await db.customSelect('SELECT 1').get();
  });

  tearDown(() => db.close());

  test('a fresh install has not finished onboarding, so nothing is due',
      () async {
    final meta = await settings.get();
    expect(meta.onboardingComplete, isFalse);
    expect(meta.lastSeenVersion, isNull);
    expect(notesAreDue(meta), isFalse);
  });

  test('completing onboarding stamps the version in the same write', () async {
    await settings.completeOnboarding(AppConstants.appVersion);

    final meta = await settings.get();
    expect(meta.onboardingComplete, isTrue);
    expect(meta.lastSeenVersion, AppConstants.appVersion);
    // A brand new user never sees notes about features they just set up.
    expect(notesAreDue(meta), isFalse);
  });

  test('an existing user upgrading is due the notes exactly once', () async {
    // What an install from before this version looks like: onboarding done,
    // no version stamp.
    await settings.setOnboardingComplete(true);

    var meta = await settings.get();
    expect(notesAreDue(meta), isTrue);

    // Showing them stamps the version.
    await settings.setLastSeenVersion(AppConstants.appVersion);
    meta = await settings.get();
    expect(notesAreDue(meta), isFalse);
  });

  test('a user who saw an older version is due the new notes', () async {
    await settings.setOnboardingComplete(true);
    await settings.setLastSeenVersion('1.0.0');

    final meta = await settings.get();
    expect(meta.lastSeenVersion, isNot(AppConstants.appVersion));
    expect(notesAreDue(meta), isTrue);
  });

  test('the stamp survives other settings changes', () async {
    await settings.completeOnboarding(AppConstants.appVersion);
    await settings.setActiveProfile('p1');
    await settings.setAppLockEnabled(true);
    await settings.setLastBackupAt(DateTime(2026, 9, 1));

    final meta = await settings.get();
    expect(meta.lastSeenVersion, AppConstants.appVersion);
    expect(notesAreDue(meta), isFalse);
  });
}
