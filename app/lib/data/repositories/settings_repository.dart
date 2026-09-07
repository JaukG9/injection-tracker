import 'package:drift/drift.dart';
import 'package:flutter/material.dart' show ThemeMode;

import '../local/database/app_database.dart';

/// Reads and writes the single app-settings row (id = 'app').
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  Stream<AppMetaRow> watch() {
    return (_db.select(_db.appMetas)..where((t) => t.id.equals('app')))
        .watchSingle();
  }

  Future<AppMetaRow> get() {
    return (_db.select(_db.appMetas)..where((t) => t.id.equals('app')))
        .getSingle();
  }

  Future<void> setActiveProfile(String? profileId) {
    return (_db.update(_db.appMetas)..where((t) => t.id.equals('app')))
        .write(AppMetasCompanion(activeProfileId: Value(profileId)));
  }

  Future<void> setOnboardingComplete(bool complete) {
    return (_db.update(_db.appMetas)..where((t) => t.id.equals('app')))
        .write(AppMetasCompanion(onboardingComplete: Value(complete)));
  }

  /// Finishes onboarding and marks this version's notes as already seen, in one
  /// write.
  ///
  /// These have to land together: flipping [onboardingComplete] is what sends
  /// the router to the dashboard, and the dashboard shell checks straight away
  /// whether the update notes are due. Two separate writes leave a window where
  /// a brand new profile is shown notes about features it was just set up with.
  Future<void> completeOnboarding(String version) {
    return (_db.update(_db.appMetas)..where((t) => t.id.equals('app'))).write(
      AppMetasCompanion(
        onboardingComplete: const Value(true),
        lastSeenVersion: Value(version),
      ),
    );
  }

  Future<void> setThemeMode(ThemeMode mode) {
    return (_db.update(_db.appMetas)..where((t) => t.id.equals('app')))
        .write(AppMetasCompanion(themeMode: Value(mode.name)));
  }

  Future<void> setAppLockEnabled(bool enabled) {
    return (_db.update(_db.appMetas)..where((t) => t.id.equals('app')))
        .write(AppMetasCompanion(appLockEnabled: Value(enabled)));
  }

  /// Records the app version whose "What's new" notes have been shown, so the
  /// update sheet appears once per version and never again.
  Future<void> setLastSeenVersion(String version) {
    return (_db.update(_db.appMetas)..where((t) => t.id.equals('app')))
        .write(AppMetasCompanion(lastSeenVersion: Value(version)));
  }

  Future<void> setLastBackupAt(DateTime when) {
    return (_db.update(_db.appMetas)..where((t) => t.id.equals('app')))
        .write(AppMetasCompanion(lastBackupAt: Value(when)));
  }
}
