import '../../domain/services/weekly_plan.dart';
import 'notification_service.dart';

/// Turns a [WeeklyPlan] into whatever notifications it implies, so every screen
/// that changes a schedule can just hand over the new plan.
///
/// Keeping the decision in one place matters: the two scheduling modes use
/// different notification ids, and a half-applied change would leave a stale
/// reminder firing on a day the user no longer injects.
class ReminderSync {
  const ReminderSync(this._notifications);

  final NotificationService _notifications;

  /// Reschedules reminders to match [plan]. Safe to call after any edit.
  ///
  /// A plan whose active days all share one reminder time, every day of the
  /// week, becomes the single daily reminder the app has always used. Anything
  /// else becomes one weekly reminder per active day, so no notification
  /// arrives on a day with no injection.
  Future<void> apply(WeeklyPlan plan, {String? profileName}) async {
    const title = 'Injection reminder';
    final body = profileName == null || profileName.isEmpty
        ? 'Time to log the injection.'
        : "Time for $profileName's injection.";

    final due = [
      for (final day in plan.all)
        if (day.isActive && day.reminderMinutes != null) day,
    ];

    if (due.isEmpty) {
      await _notifications.cancelAllReminders();
      return;
    }

    final everyDay = due.length == 7;
    final oneTime =
        due.map((d) => d.reminderTime).toSet().length == 1;
    if (everyDay && oneTime) {
      final minutes = due.first.reminderMinutes!;
      await _notifications.cancelAllReminders();
      await _notifications.scheduleDailyReminder(
        hour: minutes ~/ 60,
        minute: minutes % 60,
        title: title,
        body: body,
      );
      return;
    }

    await _notifications.scheduleWeeklyReminders([
      for (final day in due)
        WeeklyReminder(
          weekday: day.weekday,
          hour: day.reminderMinutes! ~/ 60,
          minute: day.reminderMinutes! % 60,
          title: title,
          body: body,
        ),
    ]);
  }

  Future<void> cancelAll() => _notifications.cancelAllReminders();
}
