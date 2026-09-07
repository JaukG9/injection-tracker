import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/constants/app_constants.dart';

/// One thing that changed, and where to go and try it.
class WhatsNewItem {
  const WhatsNewItem({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;
}

/// The notes for the current version. Kept short on purpose: three things, one
/// sentence each. Replace the list wholesale when [AppConstants.appVersion]
/// changes, and existing users see the new notes once.
const List<WhatsNewItem> whatsNewItems = [
  WhatsNewItem(
    icon: Icons.event_repeat_outlined,
    title: 'A schedule that fits your week',
    body: 'If your dose or reminder time changes from day to day, you can now '
        'set each day separately. Settings, then Weekly schedule. If every day '
        'is the same, nothing changes for you.',
  ),
  WhatsNewItem(
    icon: Icons.edit_outlined,
    title: 'Fix a measurement without deleting it',
    body: 'Tap any height or weight entry in the Growth tab to correct the '
        'numbers, the notes, or the date. Charts and statistics update straight '
        'away.',
  ),
  WhatsNewItem(
    icon: Icons.insights_outlined,
    title: 'Height percentiles and growth charts',
    body: 'See where a measurement sits on the official WHO or CDC growth '
        'charts, with the trend over time. Add a date of birth and sex to the '
        'profile to switch it on.',
  ),
];

/// Shows the update notes once per version.
///
/// Returning users get a short read of what changed; brand new users never see
/// it, because onboarding stamps the current version as already seen. The sheet
/// is dismissible and marks itself read either way, so it can never nag.
class WhatsNewSheet extends ConsumerWidget {
  const WhatsNewSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome,
                    color: theme.colorScheme.primary, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    "What's new",
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  'v${AppConstants.appVersion}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Everything you already had is exactly where you left it.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 20),
            for (final item in whatsNewItems) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(item.icon,
                        size: 20,
                        color: theme.colorScheme.onPrimaryContainer),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.title,
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(item.body, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
            ],
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Got it'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the notes if this install has not seen the current version yet.
///
/// Marks the version as seen before showing, so a crash or a swipe-away cannot
/// leave the sheet queued to reappear on every launch.
Future<void> maybeShowWhatsNew(BuildContext context, WidgetRef ref) async {
  final meta = ref.read(appMetaProvider).value;
  if (meta == null) return;
  if (!meta.onboardingComplete) return;
  if (meta.lastSeenVersion == AppConstants.appVersion) return;

  await ref
      .read(settingsRepositoryProvider)
      .setLastSeenVersion(AppConstants.appVersion);
  if (!context.mounted) return;
  await showWhatsNew(context);
}

/// Opens the notes on demand, from Help & About.
Future<void> showWhatsNew(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const WhatsNewSheet(),
  );
}
