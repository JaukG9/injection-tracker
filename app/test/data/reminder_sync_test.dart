import 'package:flutter_test/flutter_test.dart';
import 'package:injection_tracker/data/services/notification_service.dart';
import 'package:injection_tracker/data/services/reminder_sync.dart';
import 'package:injection_tracker/domain/services/weekly_plan.dart';

/// Stands in for the notification plugin and just records what it was asked to
/// do, so the scheduling decision can be checked without a platform channel.
class _FakeNotifications implements NotificationService {
  ({int hour, int minute, String body})? daily;
  List<WeeklyReminder>? weekly;
  int cancelAllCount = 0;

  @override
  Future<void> scheduleDailyReminder({
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    daily = (hour: hour, minute: minute, body: body);
  }

  @override
  Future<void> scheduleWeeklyReminders(List<WeeklyReminder> reminders) async {
    weekly = reminders;
  }

  @override
  Future<void> cancelAllReminders() async => cancelAllCount++;

  @override
  Future<void> cancelDailyReminder() async {}

  @override
  Future<void> init() async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeNotifications notifications;
  late ReminderSync sync;

  setUp(() {
    notifications = _FakeNotifications();
    sync = ReminderSync(notifications);
  });

  WeeklyPlan plan({
    bool personalized = false,
    List<DayOverride> overrides = const [],
    Set<int> scheduled = const {1, 2, 3, 4, 5, 6, 7},
    String? defaultReminder,
  }) {
    return WeeklyPlan.resolve(
      personalized: personalized,
      overrides: overrides,
      scheduledWeekdays: scheduled,
      defaultReminderTime: defaultReminder,
    );
  }

  test('one time on all seven days becomes a single daily reminder', () async {
    await sync.apply(plan(defaultReminder: '20:00'), profileName: 'Ada');

    expect(notifications.daily, isNotNull);
    expect(notifications.daily!.hour, 20);
    expect(notifications.daily!.minute, 0);
    expect(notifications.daily!.body, contains('Ada'));
    expect(notifications.weekly, isNull);
  });

  test('no reminder anywhere cancels everything', () async {
    await sync.apply(plan());

    expect(notifications.cancelAllCount, 1);
    expect(notifications.daily, isNull);
    expect(notifications.weekly, isNull);
  });

  test('fewer than seven injection days becomes one reminder per day',
      () async {
    await sync.apply(
      plan(scheduled: {1, 3, 5}, defaultReminder: '08:00'),
      profileName: 'Ada',
    );

    expect(notifications.daily, isNull);
    expect(notifications.weekly, hasLength(3));
    expect(notifications.weekly!.map((r) => r.weekday), [1, 3, 5]);
    for (final r in notifications.weekly!) {
      expect(r.hour, 8);
      expect(r.minute, 0);
    }
  });

  test('different times on different days becomes one reminder per day',
      () async {
    await sync.apply(plan(
      personalized: true,
      overrides: const [
        DayOverride(weekday: 1, reminderTime: '07:30'),
        DayOverride(weekday: 2, reminderTime: '19:45'),
        DayOverride(weekday: 3, isActive: false, reminderTime: '06:00'),
        DayOverride(weekday: 4, isActive: false),
        DayOverride(weekday: 5, isActive: false),
        DayOverride(weekday: 6, isActive: false),
        DayOverride(weekday: 7, isActive: false),
      ],
    ));

    expect(notifications.daily, isNull);
    expect(notifications.weekly, hasLength(2));
    final monday = notifications.weekly!.firstWhere((r) => r.weekday == 1);
    final tuesday = notifications.weekly!.firstWhere((r) => r.weekday == 2);
    expect(monday.hour, 7);
    expect(monday.minute, 30);
    expect(tuesday.hour, 19);
    expect(tuesday.minute, 45);
    // Wednesday is not an injection day, so it gets no reminder even though a
    // stale time is stored against it.
    expect(notifications.weekly!.any((r) => r.weekday == 3), isFalse);
  });

  test('a day with no time is skipped while the others still fire', () async {
    await sync.apply(plan(
      personalized: true,
      overrides: const [
        DayOverride(weekday: 1, reminderTime: '09:00'),
        DayOverride(weekday: 2),
        DayOverride(weekday: 3, isActive: false),
        DayOverride(weekday: 4, isActive: false),
        DayOverride(weekday: 5, isActive: false),
        DayOverride(weekday: 6, isActive: false),
        DayOverride(weekday: 7, isActive: false),
      ],
    ));

    expect(notifications.weekly, hasLength(1));
    expect(notifications.weekly!.single.weekday, 1);
  });

  test('an unparseable time is treated as no reminder, never as midnight',
      () async {
    await sync.apply(plan(
      personalized: true,
      scheduled: {1},
      overrides: const [DayOverride(weekday: 1, reminderTime: '99:99')],
    ));

    expect(notifications.cancelAllCount, 1);
    expect(notifications.daily, isNull);
    expect(notifications.weekly, isNull);
  });

  test('the body falls back to a neutral line without a profile name',
      () async {
    await sync.apply(plan(defaultReminder: '20:00'));
    expect(notifications.daily!.body, 'Time to log the injection.');

    notifications.daily = null;
    await sync.apply(plan(defaultReminder: '20:00'), profileName: '');
    expect(notifications.daily!.body, 'Time to log the injection.');
  });

  test('switching to a daily reminder clears any weekly ones first', () async {
    await sync.apply(plan(scheduled: {1, 3}, defaultReminder: '08:00'));
    expect(notifications.weekly, isNotNull);

    await sync.apply(plan(defaultReminder: '08:00'));
    expect(notifications.cancelAllCount, greaterThan(0));
    expect(notifications.daily, isNotNull);
  });

  test('cancelAll goes straight through', () async {
    await sync.cancelAll();
    expect(notifications.cancelAllCount, 1);
  });
}
