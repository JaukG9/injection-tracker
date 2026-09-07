import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/app/theme/app_theme.dart';
import 'package:injection_tracker/domain/models/enums.dart';
import 'package:injection_tracker/domain/services/weekly_plan.dart';
import 'package:injection_tracker/features/schedule/presentation/weekly_schedule_screen.dart';

/// Captures what the editor pops, so a test can push it, drive the UI, and then
/// assert on the result.
class _Captured {
  WeeklyScheduleResult? value;
  bool closed = false;
}

void main() {
  WeeklyPlan simplePlan({
    Set<int> scheduled = const {1, 2, 3, 4, 5, 6, 7},
    double? dose = 0.6,
    String? reminder = '20:00',
  }) {
    return WeeklyPlan.resolve(
      personalized: false,
      overrides: const [],
      scheduledWeekdays: scheduled,
      defaultDoseValue: dose,
      defaultReminderTime: reminder,
    );
  }

  Future<_Captured> openEditor(
    WidgetTester tester, {
    required WeeklyPlan plan,
    ScheduleType scheduleType = ScheduleType.daily,
    int everyNDays = 2,
  }) async {
    final captured = _Captured();

    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                captured.value = await editWeeklySchedule(
                  context,
                  plan: plan,
                  doseUnit: DoseUnit.mg,
                  scheduleType: scheduleType,
                  everyNDays: everyNDays,
                  medicationName: 'Growth hormone',
                );
                captured.closed = true;
              },
              child: const Text('open editor'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open editor'));
    await tester.pumpAndSettle();
    return captured;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save schedule'));
    await tester.pumpAndSettle();
  }

  testWidgets('opens in its simple form, with nothing varying by day',
      (tester) async {
    final captured = await openEditor(tester, plan: simplePlan());

    expect(find.text('Weekly schedule'), findsOneWidget);
    expect(find.text('Growth hormone'), findsOneWidget);
    expect(find.text('How often'), findsOneWidget);
    expect(find.text('Dose changes by day'), findsOneWidget);
    expect(find.text('Reminder time changes by day'), findsOneWidget);

    // Both switches start off, so the single-dose form is what is shown.
    expect(find.text('Dose on every injection day'), findsOneWidget);
    expect(find.text('Monday'), findsNothing);

    await save(tester);

    expect(captured.closed, isTrue);
    final saved = captured.value!;
    expect(saved.personalized, isFalse);
    expect(saved.scheduleType, ScheduleType.daily);
    expect(saved.activeWeekdays, {1, 2, 3, 4, 5, 6, 7});
    expect(saved.days, isEmpty);
    expect(saved.defaultDoseValue, 0.6);
    expect(saved.defaultReminderTime, '20:00');
  });

  testWidgets('backing out returns nothing and changes nothing', (tester) async {
    final captured = await openEditor(tester, plan: simplePlan());
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(captured.closed, isTrue);
    expect(captured.value, isNull);
  });

  testWidgets('turning on per-day doses reveals a card for each injection day',
      (tester) async {
    final captured =
        await openEditor(tester, plan: simplePlan(scheduled: {1, 3, 5}));

    await tester.tap(find.text('Dose changes by day'));
    await tester.pumpAndSettle();

    expect(find.text('Monday'), findsOneWidget);
    expect(find.text('Wednesday'), findsOneWidget);
    expect(find.text('Friday'), findsOneWidget);
    // Days that are off get no card.
    expect(find.text('Tuesday'), findsNothing);
    expect(find.text('Sunday'), findsNothing);

    await save(tester);

    final saved = captured.value!;
    expect(saved.personalized, isTrue);
    expect(saved.scheduleType, ScheduleType.specificWeekdays);
    expect(saved.activeWeekdays, {1, 3, 5});
    expect(saved.days, hasLength(7));
    // A day that is off carries no dose, so it keeps inheriting.
    expect(saved.days.firstWhere((d) => d.weekday == 2).isActive, isFalse);
    expect(saved.days.firstWhere((d) => d.weekday == 2).doseValue, isNull);
    expect(saved.days.firstWhere((d) => d.weekday == 1).doseValue, 0.6);
  });

  testWidgets('a per-day dose typed in is what comes back', (tester) async {
    final captured =
        await openEditor(tester, plan: simplePlan(scheduled: {1, 2}));

    await tester.tap(find.text('Dose changes by day'));
    await tester.pumpAndSettle();

    final doseFields = find.widgetWithText(TextField, '0.6');
    expect(doseFields, findsNWidgets(2));
    await tester.enterText(doseFields.first, '0.9');
    await tester.pumpAndSettle();

    await save(tester);

    final saved = captured.value!;
    expect(saved.days.firstWhere((d) => d.weekday == 1).doseValue, 0.9);
    expect(saved.days.firstWhere((d) => d.weekday == 2).doseValue, 0.6);
  });

  testWidgets('will not save with no injection day selected', (tester) async {
    final captured = await openEditor(tester, plan: simplePlan(scheduled: {1}));

    // Turn the one selected day off.
    await tester.tap(find.widgetWithText(FilterChip, 'Mon'));
    await tester.pumpAndSettle();

    await save(tester);

    // Still on the screen, with the error showing.
    expect(captured.closed, isFalse);
    expect(find.text('Weekly schedule'), findsOneWidget);
    expect(find.text('Pick at least one day'), findsOneWidget);

    // Pick a day again and it saves.
    await tester.tap(find.widgetWithText(FilterChip, 'Thu'));
    await tester.pumpAndSettle();
    await save(tester);

    expect(captured.value!.activeWeekdays, {4});
  });

  testWidgets('rejects a dose that is not a number', (tester) async {
    final captured = await openEditor(tester, plan: simplePlan());

    await tester.enterText(
        find.widgetWithText(TextField, '0.6'), 'not a number');
    await tester.pumpAndSettle();
    await save(tester);

    expect(captured.closed, isFalse);
    expect(find.text('Enter a number greater than zero'), findsOneWidget);

    // Fix it and it saves.
    await tester.enterText(
        find.widgetWithText(TextField, 'not a number'), '1.25');
    await tester.pumpAndSettle();
    await save(tester);

    expect(captured.value!.defaultDoseValue, 1.25);
  });

  testWidgets('a blank dose is allowed and comes back as no dose',
      (tester) async {
    final captured = await openEditor(tester, plan: simplePlan());

    await tester.enterText(find.widgetWithText(TextField, '0.6'), '');
    await tester.pumpAndSettle();
    await save(tester);

    expect(captured.value!.defaultDoseValue, isNull);
  });

  testWidgets('the every-few-days mode hides the weekday controls',
      (tester) async {
    final captured = await openEditor(
      tester,
      plan: simplePlan(),
      scheduleType: ScheduleType.everyNDays,
      everyNDays: 3,
    );

    expect(find.text('Every how many days?'), findsOneWidget);
    expect(find.text('Injection days'), findsNothing);

    await save(tester);

    final saved = captured.value!;
    expect(saved.scheduleType, ScheduleType.everyNDays);
    expect(saved.everyNDays, 3);
    // Per-day settings cannot apply to an interval schedule.
    expect(saved.personalized, isFalse);
  });

  testWidgets('switching to every-few-days from weekdays works', (tester) async {
    final captured = await openEditor(tester, plan: simplePlan());

    await tester.tap(find.text('Every few days'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '2'), '4');
    await tester.pumpAndSettle();
    await save(tester);

    final saved = captured.value!;
    expect(saved.scheduleType, ScheduleType.everyNDays);
    expect(saved.everyNDays, 4);
  });

  testWidgets('an absurd interval is clamped rather than saved', (tester) async {
    final captured = await openEditor(
      tester,
      plan: simplePlan(),
      scheduleType: ScheduleType.everyNDays,
    );

    await tester.enterText(find.widgetWithText(TextField, '2'), '0');
    await tester.pumpAndSettle();
    await save(tester);

    expect(captured.value!.everyNDays, 2);
  });

  testWidgets('the Weekdays shortcut selects Monday to Friday', (tester) async {
    final captured = await openEditor(tester, plan: simplePlan());

    await tester.tap(find.widgetWithText(TextButton, 'Weekdays'));
    await tester.pumpAndSettle();
    await save(tester);

    expect(captured.value!.activeWeekdays, {1, 2, 3, 4, 5});
  });

  testWidgets('an existing personalized plan opens with its own values',
      (tester) async {
    final plan = WeeklyPlan.resolve(
      personalized: true,
      overrides: const [
        DayOverride(weekday: 1, doseValue: 0.4, reminderTime: '07:00'),
        DayOverride(weekday: 2, isActive: false),
        DayOverride(weekday: 3, doseValue: 0.8, reminderTime: '21:00'),
        DayOverride(weekday: 4, isActive: false),
        DayOverride(weekday: 5, isActive: false),
        DayOverride(weekday: 6, isActive: false),
        DayOverride(weekday: 7, isActive: false),
      ],
      scheduledWeekdays: const {1, 3},
      defaultDoseValue: 0.6,
      defaultReminderTime: '20:00',
    );
    final captured = await openEditor(
      tester,
      plan: plan,
      scheduleType: ScheduleType.specificWeekdays,
    );

    // Comes back showing the plan that was saved, not a blank form.
    expect(find.text('Monday'), findsOneWidget);
    expect(find.text('Wednesday'), findsOneWidget);
    expect(find.widgetWithText(TextField, '0.4'), findsOneWidget);
    expect(find.widgetWithText(TextField, '0.8'), findsOneWidget);

    await save(tester);

    final saved = captured.value!;
    expect(saved.personalized, isTrue);
    expect(saved.days.firstWhere((d) => d.weekday == 1).doseValue, 0.4);
    expect(saved.days.firstWhere((d) => d.weekday == 3).doseValue, 0.8);
    expect(saved.days.firstWhere((d) => d.weekday == 1).reminderTime, '07:00');
  });

  testWidgets('copying one day to the rest fills them in', (tester) async {
    final captured =
        await openEditor(tester, plan: simplePlan(scheduled: {1, 2, 3}));

    await tester.tap(find.text('Dose changes by day'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, '0.6').first, '1.1');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Copy Mon to all'));
    await tester.pumpAndSettle();
    await save(tester);

    final saved = captured.value!;
    for (final weekday in [1, 2, 3]) {
      expect(saved.days.firstWhere((d) => d.weekday == weekday).doseValue, 1.1);
    }
  });
}
