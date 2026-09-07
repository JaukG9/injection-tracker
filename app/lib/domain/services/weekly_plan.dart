import '../models/enums.dart';

/// ISO weekday constants and labels (Mon = 1 .. Sun = 7), matching
/// [DateTime.weekday] so plan lookups never need a conversion.
class Weekdays {
  const Weekdays._();

  static const List<int> all = [1, 2, 3, 4, 5, 6, 7];

  static const List<String> _short = [
    '',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static const List<String> _long = [
    '',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static String short(int weekday) => _short[_clamp(weekday)];

  static String long(int weekday) => _long[_clamp(weekday)];

  static int _clamp(int weekday) => weekday < 1 || weekday > 7 ? 1 : weekday;

  /// A compact human label for a set of weekdays, e.g. "Every day",
  /// "Weekdays", "Mon, Wed, Fri".
  static String describe(Set<int> weekdays) {
    final days = weekdays.where((d) => d >= 1 && d <= 7).toList()..sort();
    if (days.isEmpty) return 'No days';
    if (days.length == 7) return 'Every day';
    if (days.length == 5 && days.every((d) => d <= 5)) return 'Weekdays';
    if (days.length == 2 && days.first == 6 && days.last == 7) return 'Weekends';
    return days.map(short).join(', ');
  }
}

/// A time of day stored as "HH:mm". Parsing is deliberately forgiving because
/// the value can come from an older backup or a partly written row.
class HhMm {
  const HhMm._();

  /// Minutes from midnight for "HH:mm", or null when the value is missing or
  /// malformed.
  static int? toMinutes(String? hhmm) {
    if (hhmm == null) return null;
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    if (h < 0 || h > 23 || m < 0 || m > 59) return null;
    return h * 60 + m;
  }

  static String format(int hour, int minute) =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// Round-trips a stored value, returning null when it cannot be parsed so
  /// callers fall back to the default rather than scheduling a bogus time.
  static String? normalize(String? hhmm) {
    final minutes = toMinutes(hhmm);
    if (minutes == null) return null;
    return format(minutes ~/ 60, minutes % 60);
  }
}

/// What one weekday looks like once the plan and the medication defaults have
/// been combined. Every field is resolved, so callers never fall back again.
class DayPlan {
  const DayPlan({
    required this.weekday,
    required this.isActive,
    required this.doseValue,
    required this.doseUnit,
    required this.reminderTime,
    this.hasDoseOverride = false,
    this.hasReminderOverride = false,
  });

  final int weekday;

  /// Whether an injection is expected on this weekday.
  final bool isActive;

  /// The dose to use, or null when no dose has been set anywhere.
  final double? doseValue;
  final DoseUnit doseUnit;

  /// The reminder time as "HH:mm", or null for no reminder on this day.
  final String? reminderTime;

  /// True when the dose came from this day rather than the medication default.
  final bool hasDoseOverride;

  /// True when the reminder time came from this day rather than the default.
  final bool hasReminderOverride;

  int? get reminderMinutes => HhMm.toMinutes(reminderTime);
}

/// One weekday's stored overrides. Fields left null are inherited, which is how
/// a partially configured plan stays valid.
class DayOverride {
  const DayOverride({
    required this.weekday,
    this.isActive = true,
    this.doseValue,
    this.doseUnit,
    this.reminderTime,
  });

  final int weekday;
  final bool isActive;
  final double? doseValue;
  final DoseUnit? doseUnit;
  final String? reminderTime;

  DayOverride copyWith({
    bool? isActive,
    Object? doseValue = _unset,
    Object? doseUnit = _unset,
    Object? reminderTime = _unset,
  }) {
    return DayOverride(
      weekday: weekday,
      isActive: isActive ?? this.isActive,
      doseValue:
          identical(doseValue, _unset) ? this.doseValue : doseValue as double?,
      doseUnit:
          identical(doseUnit, _unset) ? this.doseUnit : doseUnit as DoseUnit?,
      reminderTime: identical(reminderTime, _unset)
          ? this.reminderTime
          : reminderTime as String?,
    );
  }
}

const Object _unset = Object();

/// A medication's week: which days it is taken, and the dose and reminder time
/// for each of them.
///
/// When [personalized] is false the plan simply mirrors the medication's single
/// dose and reminder on every scheduled day, which is exactly how the app
/// behaved before per-day schedules existed. Nothing else in the app needs to
/// know which mode it is in.
class WeeklyPlan {
  const WeeklyPlan._({
    required this.personalized,
    required Map<int, DayPlan> days,
    required Map<int, DayOverride> overrides,
    required this.defaultDoseValue,
    required this.defaultDoseUnit,
    required this.defaultReminderTime,
    // Named parameters cannot start with an underscore, so these two private
    // fields have to be assigned rather than declared as initializing formals.
    // ignore: prefer_initializing_formals
  })  : _days = days,
        // ignore: prefer_initializing_formals
        _overrides = overrides;

  /// Builds a complete seven-day plan from whatever has been stored.
  ///
  /// [overrides] may be empty, partial, or contain junk weekdays; anything
  /// missing falls back to [scheduledWeekdays] and the medication defaults. A
  /// plan is therefore always well formed, even mid-edit or after a restore
  /// from an older backup.
  factory WeeklyPlan.resolve({
    required bool personalized,
    required Iterable<DayOverride> overrides,
    required Set<int> scheduledWeekdays,
    double? defaultDoseValue,
    DoseUnit defaultDoseUnit = DoseUnit.mg,
    String? defaultReminderTime,
  }) {
    final byDay = <int, DayOverride>{
      for (final o in overrides)
        if (o.weekday >= 1 && o.weekday <= 7) o.weekday: o,
    };
    final baseReminder = HhMm.normalize(defaultReminderTime);

    final days = <int, DayPlan>{};
    for (final weekday in Weekdays.all) {
      final o = personalized ? byDay[weekday] : null;
      final dayReminder =
          o == null ? null : HhMm.normalize(o.reminderTime);
      days[weekday] = DayPlan(
        weekday: weekday,
        isActive: o?.isActive ?? scheduledWeekdays.contains(weekday),
        doseValue: o?.doseValue ?? defaultDoseValue,
        doseUnit: o?.doseUnit ?? defaultDoseUnit,
        reminderTime: dayReminder ?? baseReminder,
        hasDoseOverride: o?.doseValue != null,
        hasReminderOverride: dayReminder != null,
      );
    }

    return WeeklyPlan._(
      personalized: personalized,
      days: days,
      overrides: byDay,
      defaultDoseValue: defaultDoseValue,
      defaultDoseUnit: defaultDoseUnit,
      defaultReminderTime: baseReminder,
    );
  }

  /// Whether per-weekday personalization is switched on.
  final bool personalized;

  final Map<int, DayPlan> _days;
  final Map<int, DayOverride> _overrides;

  final double? defaultDoseValue;
  final DoseUnit defaultDoseUnit;
  final String? defaultReminderTime;

  /// The fully resolved plan for [weekday] (Mon = 1 .. Sun = 7).
  DayPlan forWeekday(int weekday) =>
      _days[weekday] ?? _days[Weekdays._clamp(weekday)]!;

  /// The fully resolved plan for the weekday [date] falls on.
  DayPlan forDate(DateTime date) => forWeekday(date.weekday);

  /// The stored override for [weekday], if the user set one.
  DayOverride? overrideFor(int weekday) => _overrides[weekday];

  List<DayPlan> get all => [for (final d in Weekdays.all) forWeekday(d)];

  Set<int> get activeWeekdays =>
      {for (final d in Weekdays.all) if (forWeekday(d).isActive) d};

  /// True when at least two active days expect different dose amounts.
  bool get dosesVary {
    final values = <double?>{
      for (final d in all)
        if (d.isActive) d.doseValue,
    };
    return values.length > 1;
  }

  /// True when at least two active days have different reminder times (a day
  /// with no reminder counts as different from one that has a time).
  bool get remindersVary {
    final values = <String?>{
      for (final d in all)
        if (d.isActive) d.reminderTime,
    };
    return values.length > 1;
  }

  /// Whether any reminder is set at all.
  bool get hasAnyReminder => all.any((d) => d.isActive && d.reminderTime != null);

  /// The next date on or after [from] that an injection is expected, or null
  /// when no day is active. Only meaningful for weekday-based schedules.
  DateTime? nextActiveDate(DateTime from) {
    final start = DateTime(from.year, from.month, from.day);
    for (var i = 0; i < 7; i++) {
      final day = start.add(Duration(days: i));
      if (forDate(day).isActive) return day;
    }
    return null;
  }

  /// A one-line summary for settings rows, e.g.
  /// "Mon, Wed, Fri - doses and times vary by day".
  String get summary {
    final days = Weekdays.describe(activeWeekdays);
    if (!personalized) return days;
    final varying = <String>[
      if (dosesVary) 'doses',
      if (remindersVary) 'times',
    ];
    if (varying.isEmpty) return days;
    return '$days, ${varying.join(' and ')} vary by day';
  }
}
