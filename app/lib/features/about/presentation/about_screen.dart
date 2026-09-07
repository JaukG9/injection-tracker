import 'package:flutter/material.dart';

import '../../../app/theme/clinical_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/widgets/app_card.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/services/growth_reference.dart';

/// Help / About: how the app works, the safety disclaimer, privacy, version.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clinical = context.clinical;

    return Scaffold(
      appBar: AppBar(title: const Text('Help & About')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            title: 'How site rotation works',
            leading: const Icon(Icons.help_outline),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Each spot is colored by how recently you used it, so you '
                  'can keep rotating and give the skin time to recover:',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                _legendRow(context, clinical.forStatus(SiteStatus.good),
                    'Good to use. Never used, or 6 or more days ago.'),
                _legendRow(context, clinical.forStatus(SiteStatus.recent),
                    'Used recently, about 3 to 5 days ago.'),
                _legendRow(context, clinical.forStatus(SiteStatus.veryRecent),
                    'Used very recently, within the last couple of days.'),
                const SizedBox(height: 8),
                Text(
                  'The home screen points you to whichever spot has rested the '
                  'longest. You can always tap a different one to log there.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            title: 'Growth charts and percentiles',
            leading: const Icon(Icons.insights_outlined),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The Growth tab can plot a height, weight or BMI on the '
                  'official growth charts published by the World Health '
                  'Organization or the US Centers for Disease Control. You '
                  'choose which one, and every chart says which it used.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 10),
                Text(
                  'A percentile answers one narrow question: out of 100 '
                  'children of the same age and sex in that reference group, '
                  'roughly how many would be shorter or lighter? The 40th '
                  'percentile means about 40 would be.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 10),
                Text(
                  growthPercentileDisclaimer,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
                const SizedBox(height: 10),
                Text(
                  'Charts need a date of birth and a sex in the profile, and '
                  'each reference only covers certain ages: WHO from birth to '
                  '19 years, CDC from 2 to 20.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            title: 'Your weekly schedule',
            leading: const Icon(Icons.event_repeat_outlined),
            child: Text(
              'If your dose or reminder time is the same every injection day, '
              'there is nothing to set up. If they differ, Settings then '
              'Schedule & Reminders lets you give each day of the week its own '
              'dose and its own reminder time. Whatever you set there is what '
              'the app suggests when you log an injection on that day.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            title: 'Privacy',
            leading: const Icon(Icons.lock_outline),
            child: Text(
              'Everything you enter stays on this device. It never gets sent to '
              'a server or shared with anyone. Just remember to export a backup '
              'now and then, and before you switch phones.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            title: 'Important',
            leading: const Icon(Icons.info_outline),
            child: Text(
              AppConstants.supportDisclaimer,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: Text(
              '${AppConstants.appName} · v${AppConstants.appVersion}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendRow(BuildContext context, Color color, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 12,
            height: 12,
            margin: const EdgeInsets.only(top: 3),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
