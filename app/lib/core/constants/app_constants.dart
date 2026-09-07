/// App-wide constants ported from the original HTML prototype and extended.
///
/// Measurements are stored canonically in centimetres and kilograms; these
/// factors convert to/from the imperial units shown in the UI.
class AppConstants {
  const AppConstants._();

  /// Full display name shown inside the app (titles, footers, about).
  static const String appName = 'SiteCycle: Injection Tracker';

  /// Short name for tight spots (welcome line, system unlock prompt) and to
  /// match the home-screen launcher label.
  static const String appShortName = 'SiteCycle';
  static const String appVersion = '1.1.0';

  // Unit conversion (matches the original: IN_TO_CM = 2.54, LB_TO_KG = 0.453592).
  static const double inToCm = 2.54;
  static const double lbToKg = 0.453592;

  // Site-rotation recency thresholds, in days.
  // These are the *upper caps*; the live thresholds scale down with how many
  // sites are in the rotation so there is always at least one green site (see
  // SiteRotationService.greenDaysFor / amberDaysFor):
  //   never used or >= green threshold -> good (green)
  //   >= amber threshold               -> used recently (amber)
  //   otherwise                        -> used very recently (red)
  // A spot never has to rest more than [rotationGreenDays] days before it is
  // "good to use" again.
  static const int rotationGreenDays = 4;
  static const int rotationAmberDays = 2;

  // Sentinel used when ranking never-used sites first in the suggestion logic.
  static const int neverUsedRank = 9999;

  static const double daysPerYear = 365.25;

  // Backup format.
  static const String backupApp = 'Injection Tracker Backup';
  /// Backups are written at version 3 (adds the per-weekday plan and the
  /// growth-reference choice). Version 2 files still import cleanly; the new
  /// keys are simply absent.
  static const int backupVersion = 3;

  static const String supportDisclaimer =
      'This app is just a memory aid. Always follow the injection, rotation, '
      'and growth advice your care team gives you.';
}
