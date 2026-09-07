import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import '../../../domain/models/enums.dart';
import '../../../domain/services/weekly_plan.dart';

/// What the editor hands back. Callers decide where to put it: onboarding keeps
/// it in the draft profile, Settings writes it straight to the database.
class WeeklyScheduleResult {
  const WeeklyScheduleResult({
    required this.scheduleType,
    required this.everyNDays,
    required this.personalized,
    required this.activeWeekdays,
    required this.days,
    required this.defaultReminderTime,
    required this.defaultDoseValue,
  });

  /// How often the medication repeats.
  final ScheduleType scheduleType;

  /// The interval, when [scheduleType] is [ScheduleType.everyNDays].
  final int everyNDays;

  /// True when at least one thing genuinely varies by day.
  final bool personalized;

  /// The weekdays an injection is expected on (never empty). Meaningful only
  /// for the days-of-the-week schedule.
  final Set<int> activeWeekdays;

  /// Per-weekday overrides. Empty when [personalized] is false.
  final List<DayOverride> days;

  /// The single reminder time used when times do not vary; null for none.
  final String? defaultReminderTime;

  /// The dose to use on days that have no override. Null clears it. Callers
  /// record this through the normal dose-change path so the dose history stays
  /// the single record of what was taken when.
  final double? defaultDoseValue;
}

/// Opens the weekly schedule editor and returns the new plan, or null if the
/// user backed out.
Future<WeeklyScheduleResult?> editWeeklySchedule(
  BuildContext context, {
  required WeeklyPlan plan,
  required DoseUnit doseUnit,
  ScheduleType scheduleType = ScheduleType.daily,
  int everyNDays = 2,
  String? medicationName,
}) {
  return Navigator.of(context).push<WeeklyScheduleResult>(
    MaterialPageRoute<WeeklyScheduleResult>(
      builder: (_) => WeeklyScheduleScreen(
        plan: plan,
        doseUnit: doseUnit,
        scheduleType: scheduleType,
        everyNDays: everyNDays,
        medicationName: medicationName,
      ),
    ),
  );
}

/// Picks the injection days and, optionally, a different dose and reminder time
/// for each of them.
///
/// The screen opens in its simplest form on purpose: choose the days, set one
/// dose and one time, done. The two "changes by day" switches are what turn it
/// into a full weekly plan, so a user who does not need one never meets it.
class WeeklyScheduleScreen extends StatefulWidget {
  const WeeklyScheduleScreen({
    super.key,
    required this.plan,
    required this.doseUnit,
    this.scheduleType = ScheduleType.daily,
    this.everyNDays = 2,
    this.medicationName,
  });

  final WeeklyPlan plan;
  final DoseUnit doseUnit;

  /// The medication's current repeat pattern, so the screen opens on it.
  final ScheduleType scheduleType;
  final int everyNDays;
  final String? medicationName;

  @override
  State<WeeklyScheduleScreen> createState() => _WeeklyScheduleScreenState();
}

class _WeeklyScheduleScreenState extends State<WeeklyScheduleScreen> {
  /// True for a days-of-the-week schedule, false for a fixed interval. Per-day
  /// personalization only makes sense in the first mode, since an interval
  /// schedule does not line up with weekdays at all.
  late bool _byWeekday;
  late TextEditingController _interval;

  late Set<int> _activeDays;
  late bool _dosesVary;
  late bool _timesVary;

  /// Per-day dose text, so a half-typed value survives a rebuild.
  final Map<int, TextEditingController> _doseControllers = {};

  /// Per-day reminder, "HH:mm" or null for none.
  final Map<int, String?> _times = {};

  /// The single dose and time used while nothing varies by day.
  late TextEditingController _defaultDose;
  String? _defaultTime;

  bool _showDayErrors = false;

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    _byWeekday = widget.scheduleType != ScheduleType.everyNDays;
    _interval = TextEditingController(
      text: '${widget.everyNDays < 2 ? 2 : widget.everyNDays}',
    );
    _activeDays = {...plan.activeWeekdays};
    if (_activeDays.isEmpty) _activeDays = {...Weekdays.all};
    _dosesVary = plan.personalized && plan.dosesVary;
    _timesVary = plan.personalized && plan.remindersVary;

    _defaultDose = TextEditingController(text: _fmt(plan.defaultDoseValue));
    _defaultTime = plan.defaultReminderTime ??
        (plan.hasAnyReminder
            ? plan.all.firstWhere((d) => d.reminderTime != null).reminderTime
            : null);

    for (final weekday in Weekdays.all) {
      final day = plan.forWeekday(weekday);
      _doseControllers[weekday] = TextEditingController(text: _fmt(day.doseValue));
      _times[weekday] = day.reminderTime;
    }
  }

  @override
  void dispose() {
    _interval.dispose();
    _defaultDose.dispose();
    for (final c in _doseControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  static String _fmt(double? v) {
    if (v == null) return '';
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
  }

  /// Reads a dose field, treating blank as "no dose set" rather than zero.
  double? _parseDose(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    final v = double.tryParse(t);
    if (v == null || v <= 0) return null;
    return v;
  }

  bool get _anyInvalidDose {
    if (!_dosesVary) {
      final t = _defaultDose.text.trim();
      return t.isNotEmpty && _parseDose(t) == null;
    }
    for (final weekday in _activeDays) {
      final t = _doseControllers[weekday]!.text.trim();
      if (t.isNotEmpty && _parseDose(t) == null) return true;
    }
    return false;
  }

  Future<void> _pickTime(int? weekday) async {
    final current = weekday == null ? _defaultTime : _times[weekday];
    final minutes = HhMm.toMinutes(current) ?? 20 * 60;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
    );
    if (picked == null) return;
    setState(() {
      final value = HhMm.format(picked.hour, picked.minute);
      if (weekday == null) {
        _defaultTime = value;
      } else {
        _times[weekday] = value;
      }
    });
  }

  /// Copies the first active day's dose and time onto every other active day,
  /// which is how most weekly plans start out.
  void _copyFirstDayToAll() {
    final source = _sortedActiveDays.firstOrNull;
    if (source == null) return;
    setState(() {
      final dose = _doseControllers[source]!.text;
      for (final weekday in _activeDays) {
        if (weekday == source) continue;
        _doseControllers[weekday]!.text = dose;
        _times[weekday] = _times[source];
      }
    });
  }

  List<int> get _sortedActiveDays =>
      Weekdays.all.where(_activeDays.contains).toList();

  int get _intervalDays {
    final n = int.tryParse(_interval.text.trim()) ?? 2;
    return n < 2 ? 2 : (n > 90 ? 90 : n);
  }

  void _save() {
    if ((_byWeekday && _activeDays.isEmpty) || _anyInvalidDose) {
      setState(() => _showDayErrors = true);
      return;
    }

    // A fixed interval does not repeat weekly, so per-day settings cannot
    // apply; the medication keeps its single dose and reminder.
    final personalized = _byWeekday && (_dosesVary || _timesVary);
    final days = <DayOverride>[];
    if (personalized) {
      for (final weekday in Weekdays.all) {
        final active = _activeDays.contains(weekday);
        days.add(DayOverride(
          weekday: weekday,
          isActive: active,
          // Only store what actually varies; the rest keeps inheriting, so
          // later changes to the medication default still flow through.
          doseValue: active && _dosesVary
              ? _parseDose(_doseControllers[weekday]!.text)
              : null,
          reminderTime: active && _timesVary ? _times[weekday] : null,
        ));
      }
    }

    Navigator.of(context).pop(WeeklyScheduleResult(
      scheduleType: !_byWeekday
          ? ScheduleType.everyNDays
          : (_activeDays.length == 7
              ? ScheduleType.daily
              : ScheduleType.specificWeekdays),
      everyNDays: _intervalDays,
      personalized: personalized,
      activeWeekdays: _byWeekday ? {..._activeDays} : {...Weekdays.all},
      days: days,
      defaultReminderTime: personalized && _timesVary ? null : _defaultTime,
      defaultDoseValue: personalized && _dosesVary
          ? widget.plan.defaultDoseValue
          : _parseDose(_defaultDose.text),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final personalized = _byWeekday && (_dosesVary || _timesVary);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Weekly schedule'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          if (widget.medicationName != null) ...[
            Text(
              widget.medicationName!,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
          ],
          Text('How often', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Days of the week')),
                ButtonSegment(value: false, label: Text('Every few days')),
              ],
              selected: {_byWeekday},
              onSelectionChanged: (s) => setState(() => _byWeekday = s.first),
            ),
          ),
          const SizedBox(height: 20),
          if (!_byWeekday) ...[
            TextField(
              controller: _interval,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Every how many days?',
                hintText: 'e.g. 2',
                helperText: 'Counted from the day the medication started',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'A fixed interval does not line up with the days of the week, so '
              'the dose and reminder stay the same each time.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const Divider(height: 32),
            _SimpleSettings(
              doseController: _defaultDose,
              doseUnit: widget.doseUnit,
              time: _defaultTime,
              onPickTime: () => _pickTime(null),
              onClearTime: () => setState(() => _defaultTime = null),
              showDoseError: _showDayErrors && _anyInvalidDose,
            ),
          ] else ...[
          Text('Injection days', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final weekday in Weekdays.all)
                FilterChip(
                  label: Text(Weekdays.short(weekday)),
                  selected: _activeDays.contains(weekday),
                  onSelected: (on) => setState(() {
                    if (on) {
                      _activeDays.add(weekday);
                    } else {
                      _activeDays.remove(weekday);
                    }
                    if (_activeDays.isNotEmpty) _showDayErrors = false;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _activeDays.isEmpty
                ? 'Pick at least one day'
                : Weekdays.describe(_activeDays),
            style: theme.textTheme.bodySmall?.copyWith(
              color: _activeDays.isEmpty && _showDayErrors
                  ? theme.colorScheme.error
                  : theme.colorScheme.outline,
              fontWeight: _activeDays.isEmpty ? FontWeight.w600 : null,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton(
                onPressed: () =>
                    setState(() => _activeDays = {...Weekdays.all}),
                child: const Text('Every day'),
              ),
              TextButton(
                onPressed: () => setState(() => _activeDays = {1, 2, 3, 4, 5}),
                child: const Text('Weekdays'),
              ),
            ],
          ),
          const Divider(height: 32),
          Text('Does anything change from day to day?',
              style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(
            'Leave both off if every injection day is the same. That is the '
            'usual setup.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Dose changes by day'),
            value: _dosesVary,
            onChanged: (v) => setState(() => _dosesVary = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reminder time changes by day'),
            value: _timesVary,
            onChanged: (v) => setState(() => _timesVary = v),
          ),
          const SizedBox(height: 8),
          if (!personalized)
            _SimpleSettings(
              doseController: _defaultDose,
              doseUnit: widget.doseUnit,
              time: _defaultTime,
              onPickTime: () => _pickTime(null),
              onClearTime: () => setState(() => _defaultTime = null),
              showDoseError: _showDayErrors && _anyInvalidDose,
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text('Your week', style: theme.textTheme.labelLarge),
                ),
                if (_sortedActiveDays.length > 1)
                  TextButton.icon(
                    onPressed: _copyFirstDayToAll,
                    icon: const Icon(Icons.copy_all_outlined, size: 18),
                    label: Text(
                      'Copy ${Weekdays.short(_sortedActiveDays.first)} to all',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            if (_sortedActiveDays.isEmpty)
              Text(
                'Choose at least one injection day above.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.error),
              )
            else
              for (final weekday in _sortedActiveDays)
                _DayRow(
                  weekday: weekday,
                  showDose: _dosesVary,
                  showTime: _timesVary,
                  doseController: _doseControllers[weekday]!,
                  doseUnit: widget.doseUnit,
                  time: _times[weekday],
                  onPickTime: () => _pickTime(weekday),
                  onClearTime: () => setState(() => _times[weekday] = null),
                  doseError: _showDayErrors &&
                      _doseControllers[weekday]!.text.trim().isNotEmpty &&
                      _parseDose(_doseControllers[weekday]!.text) == null,
                ),
            const SizedBox(height: 8),
            Text(
              'Leave a dose blank to use your usual dose on that day.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ],
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _save,
            child: const Text('Save schedule'),
          ),
          const SizedBox(height: 12),
          Text(
            'Reminders are a gentle nudge, so they can arrive a little late '
            "depending on your phone's battery settings. Always follow the "
            'dose your prescriber gave you.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}

/// The single dose and reminder used when nothing varies by day.
class _SimpleSettings extends StatelessWidget {
  const _SimpleSettings({
    required this.doseController,
    required this.doseUnit,
    required this.time,
    required this.onPickTime,
    required this.onClearTime,
    required this.showDoseError,
  });

  final TextEditingController doseController;
  final DoseUnit doseUnit;
  final String? time;
  final VoidCallback onPickTime;
  final VoidCallback onClearTime;
  final bool showDoseError;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: doseController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Dose on every injection day',
            suffixText: doseUnit.label,
            helperText: 'Leave blank if you would rather not record a dose',
            errorText: showDoseError ? 'Enter a number greater than zero' : null,
          ),
        ),
        const SizedBox(height: 8),
        _ReminderTile(
          label: 'Reminder',
          time: time,
          onPick: onPickTime,
          onClear: onClearTime,
        ),
      ],
    );
  }
}

/// One weekday in a personalized plan.
class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.weekday,
    required this.showDose,
    required this.showTime,
    required this.doseController,
    required this.doseUnit,
    required this.time,
    required this.onPickTime,
    required this.onClearTime,
    required this.doseError,
  });

  final int weekday;
  final bool showDose;
  final bool showTime;
  final TextEditingController doseController;
  final DoseUnit doseUnit;
  final String? time;
  final VoidCallback onPickTime;
  final VoidCallback onClearTime;
  final bool doseError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Weekdays.long(weekday),
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (showDose) ...[
              const SizedBox(height: 6),
              TextField(
                controller: doseController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Dose',
                  suffixText: doseUnit.label,
                  isDense: true,
                  errorText: doseError ? 'Enter a number above zero' : null,
                ),
              ),
            ],
            if (showTime)
              _ReminderTile(
                label: 'Reminder',
                time: time,
                onPick: onPickTime,
                onClear: onClearTime,
              ),
          ],
        ),
      ),
    );
  }
}

/// A reminder time row with a picker and a clear action.
class _ReminderTile extends StatelessWidget {
  const _ReminderTile({
    required this.label,
    required this.time,
    required this.onPick,
    required this.onClear,
  });

  final String label;
  final String? time;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final minutes = HhMm.toMinutes(time);
    final display = minutes == null
        ? 'No reminder'
        : TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
        minutes == null
            ? Icons.notifications_off_outlined
            : Icons.notifications_active_outlined,
        color: minutes == null
            ? theme.colorScheme.outline
            : theme.colorScheme.primary,
      ),
      title: Text(label),
      subtitle: Text(display),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (minutes != null)
            IconButton(
              tooltip: 'Turn off',
              icon: const Icon(Icons.clear, size: 18),
              onPressed: onClear,
            ),
          TextButton(
            onPressed: onPick,
            child: Text(minutes == null ? 'Set' : 'Change'),
          ),
        ],
      ),
    );
  }
}
