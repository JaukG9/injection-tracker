import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/repositories/schedule_repository.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/services/weekly_plan.dart';
import '../../about/presentation/about_screen.dart';
import '../../backup/presentation/backup_screen.dart';
import '../../growth/presentation/growth_chart_screen.dart';
import '../../medication/presentation/medication_edit_screen.dart';
import '../../reports/presentation/reports_screen.dart';
import '../../schedule/schedule_actions.dart';
import '../../whats_new/presentation/whats_new_sheet.dart';
import 'edit_profile_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final profile = ref.watch(activeProfileProvider);
    final themeMode = ref.watch(themeModeProvider);
    final units = ref.watch(activeUnitSystemProvider);
    final settings = ref.read(settingsRepositoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            title: 'Profile',
            leading: const Icon(Icons.person_outline),
            trailing: TextButton.icon(
              onPressed: profile == null
                  ? null
                  : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              EditProfileScreen(profileId: profile.id),
                        ),
                      ),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(profile?.name ?? 'Not set',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                if (profile?.dateOfBirth != null)
                  Text('Born ${DateFormat.yMMMMd().format(profile!.dateOfBirth!)}',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline)),
                if (profile?.healthcareProvider != null &&
                    profile!.healthcareProvider!.isNotEmpty)
                  Text('Provider: ${profile.healthcareProvider}',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _MedicationCard(),
          const SizedBox(height: 16),
          const _ScheduleCard(),
          const SizedBox(height: 16),
          const _GrowthCard(),
          const SizedBox(height: 16),
          AppCard(
            title: 'Appearance',
            leading: const Icon(Icons.palette_outlined),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Theme', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('System')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                  ],
                  selected: {themeMode},
                  onSelectionChanged: (s) => settings.setThemeMode(s.first),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            title: 'Units',
            leading: const Icon(Icons.straighten_outlined),
            child: SegmentedButton<UnitSystem>(
              segments: const [
                ButtonSegment(value: UnitSystem.imperial, label: Text('in / lb')),
                ButtonSegment(value: UnitSystem.metric, label: Text('cm / kg')),
              ],
              selected: {units},
              onSelectionChanged: (s) {
                final id = ref.read(activeProfileIdProvider);
                if (id != null) {
                  ref
                      .read(profileRepositoryProvider)
                      .updateProfile(id, unitSystem: s.first);
                }
              },
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            title: 'Doctor Report',
            leading: const Icon(Icons.summarize_outlined),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Generate a PDF summary to print or share with your care team.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ReportsScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Create report'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _SecurityCard(),
          const SizedBox(height: 16),
          AppCard(
            title: 'Data & Backup',
            leading: const Icon(Icons.backup_outlined),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Export a backup, or import data from the original web app.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const BackupScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.backup_outlined),
                  label: const Text('Open Backup & Restore'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            title: 'Help & About',
            leading: const Icon(Icons.info_outline),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppConstants.supportDisclaimer,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AboutScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.help_outline),
                  label: const Text('How it works & privacy'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => showWhatsNew(context),
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: const Text('What is new in v${AppConstants.appVersion}'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              '${AppConstants.appName} · v${AppConstants.appVersion}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// Shows the active medication with its route and a link to edit it.
class _MedicationCard extends ConsumerWidget {
  const _MedicationCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final med = ref.watch(activeMedicationProvider).value;
    final route = InjectionRoute.fromName(med?.route);
    return AppCard(
      title: 'Medication',
      leading: const Icon(Icons.vaccines_outlined),
      trailing: TextButton.icon(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const MedicationEditScreen(),
          ),
        ),
        icon: const Icon(Icons.edit_outlined, size: 18),
        label: const Text('Edit'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(med?.name ?? 'Not set',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          Text(route.label,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline)),
        ],
      ),
    );
  }
}

/// Schedule and reminders in one place: which days an injection is expected,
/// the dose, and when to be nudged.
///
/// The switch is the fast path most people want, reminders on or off at a
/// single time. Anything more, such as different days, different doses or
/// different times, lives behind Edit, so the common case stays one tap.
class _ScheduleCard extends ConsumerWidget {
  const _ScheduleCard();

  static const String _defaultTime = '20:00';

  Future<void> _toggleReminders(
    BuildContext context,
    WidgetRef ref,
    bool on,
  ) async {
    final med = ref.read(activeMedicationProvider).value;
    if (med == null) return;
    final schedules = ref.read(scheduleRepositoryProvider);

    if (!on) {
      await schedules.clearReminders(med.id);
      await syncRemindersFor(ref, med.id);
      return;
    }

    final granted =
        await ref.read(notificationServiceProvider).requestPermission();
    if (!granted) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Notifications are turned off. You can turn them back on in '
                'your phone settings.'),
          ),
        );
      }
      return;
    }
    await schedules.setBaseReminder(med.id, _defaultTime);
    await syncRemindersFor(ref, med.id);
  }

  Future<void> _changeTime(
    BuildContext context,
    WidgetRef ref,
    String? current,
  ) async {
    final med = ref.read(activeMedicationProvider).value;
    if (med == null) return;
    final minutes = HhMm.toMinutes(current) ?? 20 * 60;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
    );
    if (picked == null) return;
    await ref
        .read(scheduleRepositoryProvider)
        .setBaseReminder(med.id, HhMm.format(picked.hour, picked.minute));
    await syncRemindersFor(ref, med.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final med = ref.watch(activeMedicationProvider).value;
    final plan = ref.watch(weeklyPlanProvider);
    final scheduleType = ScheduleType.fromName(med?.scheduleType);
    final interval = everyNDaysFor(med);

    final daysLabel = scheduleType == ScheduleType.everyNDays
        ? 'Every $interval days'
        : Weekdays.describe(plan.activeWeekdays);
    final doseLabel = plan.dosesVary
        ? 'Varies by day'
        : (plan.defaultDoseValue == null
            ? 'Not set'
            : '${_fmtDose(plan.defaultDoseValue!)} ${plan.defaultDoseUnit.label}');
    final remindersOn = plan.hasAnyReminder;
    final singleTime = plan.remindersVary ? null : plan.defaultReminderTime;

    return AppCard(
      title: 'Schedule & Reminders',
      leading: const Icon(Icons.event_repeat_outlined),
      trailing: TextButton.icon(
        onPressed:
            med == null ? null : () => editAndSaveWeeklySchedule(context, ref),
        icon: const Icon(Icons.edit_outlined, size: 18),
        label: const Text('Edit'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SummaryRow(icon: Icons.calendar_today_outlined, label: daysLabel),
          _SummaryRow(
              icon: Icons.medication_outlined, label: 'Dose: $doseLabel'),
          if (plan.personalized)
            const _SummaryRow(icon: Icons.tune, label: 'Personalized by day'),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reminders'),
            subtitle: Text(
              !remindersOn
                  ? 'Off'
                  : plan.remindersVary
                      ? 'Different times on different days'
                      : 'At ${_formatTime(context, singleTime)}',
            ),
            value: remindersOn,
            onChanged:
                med == null ? null : (v) => _toggleReminders(context, ref, v),
          ),
          if (remindersOn && !plan.remindersVary)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.schedule, size: 18),
                label: Text('Change time (${_formatTime(context, singleTime)})'),
                onPressed: () => _changeTime(context, ref, singleTime),
              ),
            ),
          Text(
            'A reminder is a gentle nudge, so it can arrive a little late '
            'depending on your phone battery settings.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }

  static String _fmtDose(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  static String _formatTime(BuildContext context, String? hhmm) {
    final minutes = HhMm.toMinutes(hhmm);
    if (minutes == null) return 'no time set';
    return TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context);
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.outline),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

/// Growth reference preference, with a shortcut into the charts.
class _GrowthCard extends ConsumerWidget {
  const _GrowthCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final reference = ref.watch(activeGrowthReferenceProvider);

    return AppCard(
      title: 'Growth charts',
      leading: const Icon(Icons.insights_outlined),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Percentile reference', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<GrowthReference>(
              segments: [
                for (final r in GrowthReference.values)
                  ButtonSegment(value: r, label: Text(r.label)),
              ],
              selected: {reference},
              onSelectionChanged: (s) {
                final id = ref.read(activeProfileIdProvider);
                if (id != null) {
                  ref
                      .read(profileRepositoryProvider)
                      .updateProfile(id, growthReference: s.first);
                }
              },
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Charts are read against the ${reference.fullName} reference.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const GrowthChartScreen(),
              ),
            ),
            icon: const Icon(Icons.stacked_line_chart),
            label: const Text('Open growth charts'),
          ),
        ],
      ),
    );
  }
}

/// App lock: enable/disable a PIN and optional biometric unlock.
class _SecurityCard extends ConsumerStatefulWidget {
  const _SecurityCard();

  @override
  ConsumerState<_SecurityCard> createState() => _SecurityCardState();
}

class _SecurityCardState extends ConsumerState<_SecurityCard> {
  bool _canBiometric = false;
  bool _biometricOn = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = ref.read(authServiceProvider);
    final can = await auth.canUseBiometrics();
    final on = await auth.biometricEnabled();
    if (mounted) {
      setState(() {
        _canBiometric = can;
        _biometricOn = on;
      });
    }
  }

  Future<String?> _promptForPin({required String title}) async {
    final pin = TextEditingController();
    final confirm = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pin,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                    labelText: 'PIN (4-8 digits)', counterText: ''),
              ),
              TextField(
                controller: confirm,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                    labelText: 'Confirm PIN',
                    counterText: '',
                    errorText: error),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final p = pin.text.trim();
                if (p.length < 4) {
                  setLocal(() => error = 'At least 4 digits');
                } else if (p != confirm.text.trim()) {
                  setLocal(() => error = "PINs don't match");
                } else {
                  Navigator.pop(ctx, p);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  Future<void> _enableLock() async {
    final pin = await _promptForPin(title: 'Set a PIN');
    if (pin == null) return;
    final auth = ref.read(authServiceProvider);
    await auth.setPin(pin);
    await ref.read(settingsRepositoryProvider).setAppLockEnabled(true);
    // Keep the current session unlocked.
    ref.read(authenticatedProvider.notifier).unlock();
  }

  Future<void> _disableLock() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Turn off app lock?'),
        content: const Text('Your PIN will be removed.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Turn off')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(authServiceProvider).clearPin();
    await ref.read(settingsRepositoryProvider).setAppLockEnabled(false);
    if (mounted) setState(() => _biometricOn = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lockEnabled = ref.watch(appLockEnabledProvider);

    return AppCard(
      title: 'Security',
      leading: const Icon(Icons.lock_outline),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('App lock (PIN)'),
            subtitle: Text(lockEnabled
                ? 'Require a PIN to open the app'
                : 'Off'),
            value: lockEnabled,
            onChanged: (v) => v ? _enableLock() : _disableLock(),
          ),
          if (lockEnabled) ...[
            if (_canBiometric)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Unlock with biometrics'),
                secondary: const Icon(Icons.fingerprint),
                value: _biometricOn,
                onChanged: (v) async {
                  await ref.read(authServiceProvider).setBiometricEnabled(v);
                  setState(() => _biometricOn = v);
                },
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.pin_outlined, size: 18),
                label: const Text('Change PIN'),
                onPressed: () async {
                  final pin = await _promptForPin(title: 'Change PIN');
                  if (pin != null) {
                    await ref.read(authServiceProvider).setPin(pin);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('PIN updated')),
                      );
                    }
                  }
                },
              ),
            ),
          ],
          Text(
            'Your data always stays safely on this device.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}
