import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../domain/models/enums.dart';
import 'presentation/weekly_schedule_screen.dart';

/// Opens the schedule editor for the active medication and saves what comes
/// back. Shared by Settings and the medication editor so there is one code path
/// for changing a schedule, however you got there.
///
/// Returns true when a change was saved.
Future<bool> editAndSaveWeeklySchedule(
  BuildContext context,
  WidgetRef ref,
) async {
  final med = ref.read(activeMedicationProvider).value;
  final profileId = ref.read(activeProfileIdProvider);
  if (med == null || profileId == null) return false;

  final plan = ref.read(weeklyPlanProvider);
  final result = await editWeeklySchedule(
    context,
    plan: plan,
    doseUnit: DoseUnit.fromName(med.defaultDoseUnit),
    scheduleType: ScheduleType.fromName(med.scheduleType),
    everyNDays: everyNDaysFor(med),
    medicationName: med.name,
  );
  if (result == null || !context.mounted) return false;

  // Ask for notification permission only when the plan actually wants one.
  final wantsReminder = result.defaultReminderTime != null ||
      result.days.any((d) => d.isActive && d.reminderTime != null);
  var reminderAllowed = true;
  if (wantsReminder) {
    reminderAllowed =
        await ref.read(notificationServiceProvider).requestPermission();
  }

  await ref.read(scheduleRepositoryProvider).savePlan(
        profileId: profileId,
        medicationId: med.id,
        scheduleType: result.scheduleType,
        everyNDays: result.everyNDays,
        personalized: result.personalized,
        activeWeekdays: result.activeWeekdays,
        days: result.days,
        reminderTime: result.defaultReminderTime,
      );

  // A changed default dose goes through the normal dose-change path so the
  // dose history stays the single record of what was taken when.
  final newDose = result.defaultDoseValue;
  if (newDose != null && newDose != med.defaultDoseValue) {
    await ref.read(medicationRepositoryProvider).changeDose(
          profileId: profileId,
          medicationId: med.id,
          value: newDose,
          unit: DoseUnit.fromName(med.defaultDoseUnit),
          reason: 'Changed in weekly schedule',
        );
  }

  await syncRemindersFor(ref, med.id);

  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(
          reminderAllowed
              ? 'Schedule saved'
              : 'Schedule saved. Notifications are off, so reminders will not '
                  "arrive until you turn them on in your phone's settings.",
        ),
      ));
  }
  return true;
}

/// Re-reads a medication and its day rows, then reschedules its notifications.
///
/// Reading back rather than trusting the in-memory copy matters because the
/// database is the thing the reminders have to agree with, and the Riverpod
/// streams may not have caught up yet at this point.
Future<void> syncRemindersFor(WidgetRef ref, String medicationId) async {
  final medication =
      await ref.read(medicationRepositoryProvider).getById(medicationId);
  final rows =
      await ref.read(scheduleRepositoryProvider).forMedication(medicationId);
  final plan = weeklyPlanFor(medication, rows);
  await ref.read(reminderSyncProvider).apply(
        plan,
        profileName: ref.read(activeProfileProvider)?.name,
      );
}
