import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../data/local/database/app_database.dart';
import '../../../data/local/database/seed_sites.dart';
import '../../../data/repositories/schedule_repository.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/medication_preset.dart';
import '../../rotation/presentation/site_selection_screen.dart';
import '../../schedule/schedule_actions.dart';
import 'medication_picker.dart';

/// Edits the active profile's medication: type/preset, name, unit, route and
/// allowed sites. The schedule lives on its own screen (one place for days,
/// doses and reminders) and the dose amount is changed on the dashboard, which
/// records it in the dose history.
class MedicationEditScreen extends ConsumerStatefulWidget {
  const MedicationEditScreen({super.key});

  @override
  ConsumerState<MedicationEditScreen> createState() =>
      _MedicationEditScreenState();
}

class _MedicationEditScreenState extends ConsumerState<MedicationEditScreen> {
  final _name = TextEditingController();
  String? _presetId;
  DoseUnit _unit = DoseUnit.mg;
  InjectionRoute _route = InjectionRoute.subcutaneous;
  bool _loaded = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _hydrate(MedicationRow med) {
    if (_loaded) return;
    _name.text = med.name;
    _presetId = med.presetId;
    _unit = DoseUnit.fromName(med.defaultDoseUnit);
    _route = InjectionRoute.fromName(med.route);
    _loaded = true;
  }

  Future<void> _pickPreset() async {
    final preset = await showMedicationPicker(context);
    if (preset == null) return;
    setState(() {
      _presetId = preset.id;
      _unit = preset.defaultUnit;
      _route = preset.route;
      if (!preset.isOther) _name.text = preset.name;
    });
  }

  Future<void> _chooseSites() async {
    final profileId = ref.read(activeProfileIdProvider);
    if (profileId == null) return;
    final siteList = ref.read(sitesProvider).value;
    final current = <String>{
      if (siteList != null)
        for (final s in siteList)
          if (s.isEnabled) s.siteKey,
    };
    final result = await chooseInjectionSites(context, current);
    if (result != null) {
      await ref.read(siteRepositoryProvider).setEnabledByKeys(profileId, result);
    }
  }

  Future<void> _save(MedicationRow med) async {
    // The schedule is owned by the weekly schedule screen, so it is passed
    // through untouched here rather than being rebuilt from stale local state.
    await ref.read(medicationRepositoryProvider).updateMedication(
          med.id,
          name: _name.text.trim().isEmpty ? 'Medication' : _name.text.trim(),
          presetId: _presetId,
          defaultUnit: _unit,
          route: _route,
          scheduleType: ScheduleType.fromName(med.scheduleType),
          scheduleConfigJson: med.scheduleConfig,
        );
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Medication updated')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final med = ref.watch(activeMedicationProvider).value;
    if (med == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    _hydrate(med);
    final preset = presetById(_presetId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Medication'),
        actions: [
          TextButton(onPressed: () => _save(med), child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _pickPreset,
            child: InputDecorator(
              decoration: const InputDecoration(labelText: 'Type'),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      preset?.name ?? 'Custom',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
          if (preset != null && preset.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(preset.note,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline)),
            ),
          const SizedBox(height: 14),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Medication name'),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<DoseUnit>(
                  initialValue: _unit,
                  decoration: const InputDecoration(labelText: 'Dose unit'),
                  items: [
                    for (final u in DoseUnit.values)
                      DropdownMenuItem(value: u, child: Text(u.label)),
                  ],
                  onChanged: (v) => setState(() => _unit = v ?? _unit),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Route', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          SegmentedButton<InjectionRoute>(
            segments: const [
              ButtonSegment(
                  value: InjectionRoute.subcutaneous,
                  label: Text('Subcutaneous')),
              ButtonSegment(
                  value: InjectionRoute.intramuscular,
                  label: Text('Intramuscular')),
            ],
            selected: {_route},
            onSelectionChanged: (s) => setState(() => _route = s.first),
          ),
          const SizedBox(height: 20),
          Text('Injection sites', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Builder(builder: (context) {
            final enabled = (ref.watch(sitesProvider).value ?? const [])
                .where((s) => s.isEnabled)
                .length;
            return Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.my_location_outlined),
                title: Text(enabled == allSiteKeys.length
                    ? 'All areas'
                    : '$enabled of ${allSiteKeys.length} spots'),
                subtitle: const Text('Only these can be chosen when logging'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _chooseSites,
              ),
            );
          }),
          const SizedBox(height: 20),
          Text('Schedule', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Builder(builder: (context) {
            final plan = ref.watch(weeklyPlanProvider);
            final type = ScheduleType.fromName(med.scheduleType);
            final subtitle = type == ScheduleType.everyNDays
                ? 'Every ${everyNDaysFor(med)} days'
                : plan.summary;
            return Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.event_repeat_outlined),
                title: Text(subtitle),
                subtitle: const Text('Days, doses and reminder times'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => editAndSaveWeeklySchedule(context, ref),
              ),
            );
          }),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => _save(med),
            child: const Text('Save changes'),
          ),
        ],
      ),
    );
  }

}
