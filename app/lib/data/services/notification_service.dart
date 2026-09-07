import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// One weekday's reminder in a personalized plan.
class WeeklyReminder {
  const WeeklyReminder({
    required this.weekday,
    required this.hour,
    required this.minute,
    required this.title,
    required this.body,
  });

  /// ISO weekday, Mon = 1 .. Sun = 7.
  final int weekday;
  final int hour;
  final int minute;
  final String title;
  final String body;
}

/// Wraps flutter_local_notifications for scheduling injection reminders, either
/// one repeating daily reminder or one per weekday when the user has a
/// personalized plan. Uses inexact scheduling so no exact-alarm permission is
/// needed.
class NotificationService {
  NotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const int dailyReminderId = 1001;

  /// Weekly reminders occupy [weeklyReminderBase] + ISO weekday (1011..1017),
  /// clear of [dailyReminderId] so the two modes can never collide.
  static const int weeklyReminderBase = 1010;
  static const String _channelId = 'daily_reminder';

  bool _ready = false;

  /// Initialises timezones and the plugin. Safe to call more than once.
  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (e) {
      // Fall back to UTC if the platform can't report a zone.
      debugPrint('Timezone lookup failed: $e');
    }

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(android: android, iOS: ios),
    );
    _ready = true;
  }

  /// Requests notification permission (Android 13+, iOS). Returns true if
  /// granted (or not required).
  Future<bool> requestPermission() async {
    await init();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    final androidGranted = await android?.requestNotificationsPermission();
    final iosGranted = await ios?.requestPermissions(
      alert: true,
      badge: true,
      sound: true,
    );
    return androidGranted ?? iosGranted ?? true;
  }

  /// Schedules a repeating daily reminder at [hour]:[minute].
  Future<void> scheduleDailyReminder({
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    await init();
    await _plugin.zonedSchedule(
      id: dailyReminderId,
      title: title,
      body: body,
      scheduledDate: _nextInstanceOf(hour, minute),
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'Injection reminders',
      channelDescription: 'Reminds you to log an injection',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  /// Replaces the weekly reminders with [reminders], one per weekday.
  ///
  /// Used when a medication has a personalized plan: each active weekday gets
  /// its own notification repeating once a week at that day's time. Days that
  /// are off, or have no time set, simply get no notification. The daily
  /// reminder is cancelled so the two schemes never both fire.
  Future<void> scheduleWeeklyReminders(List<WeeklyReminder> reminders) async {
    await init();
    await _plugin.cancel(id: dailyReminderId);
    for (var weekday = 1; weekday <= 7; weekday++) {
      await _plugin.cancel(id: weeklyReminderBase + weekday);
    }
    for (final r in reminders) {
      if (r.weekday < 1 || r.weekday > 7) continue;
      await _plugin.zonedSchedule(
        id: weeklyReminderBase + r.weekday,
        title: r.title,
        body: r.body,
        scheduledDate: _nextInstanceOfWeekday(r.weekday, r.hour, r.minute),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
      );
    }
  }

  Future<void> cancelDailyReminder() async {
    await init();
    await _plugin.cancel(id: dailyReminderId);
  }

  /// Cancels every reminder this app schedules, in either mode.
  Future<void> cancelAllReminders() async {
    await init();
    await _plugin.cancel(id: dailyReminderId);
    for (var weekday = 1; weekday <= 7; weekday++) {
      await _plugin.cancel(id: weeklyReminderBase + weekday);
    }
  }

  /// The next occurrence of [weekday] (Mon = 1 .. Sun = 7) at [hour]:[minute].
  tz.TZDateTime _nextInstanceOfWeekday(int weekday, int hour, int minute) {
    var scheduled = _nextInstanceOf(hour, minute);
    while (scheduled.weekday != weekday) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  tz.TZDateTime _nextInstanceOf(int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled =
        tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }
}
