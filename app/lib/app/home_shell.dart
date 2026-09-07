import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/whats_new/presentation/whats_new_sheet.dart';
import 'providers.dart';

/// Direction of the next shell tab transition. Set by [HomeShell] the moment a
/// tab is tapped — `true` when moving to a tab to the *left* of the current one
/// — and read by the router's shared-axis page transition so tapping left vs.
/// right animates in opposite directions.
final ValueNotifier<bool> tabNavReverse = ValueNotifier<bool>(false);

/// Top-level navigation shell. Shows a bottom [NavigationBar] on phones and a
/// [NavigationRail] on wider screens (tablet/desktop), per the responsive plan.
///
/// This is also where the "What's new" notes are offered after an update. The
/// shell is the first thing a returning user lands on and it is never built
/// during onboarding or behind the app lock, so the notes cannot interrupt
/// either of those.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  /// Guards against a second sheet while the first is still open, since build
  /// runs again whenever settings change.
  bool _checkedWhatsNew = false;

  void _maybeShowWhatsNew() {
    if (_checkedWhatsNew) return;
    final meta = ref.read(appMetaProvider).value;
    // Settings load asynchronously; a later build will try again.
    if (meta == null) return;
    _checkedWhatsNew = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      maybeShowWhatsNew(context, ref);
    });
  }

  static const _destinations = [
    _Dest('/dashboard', Icons.home_outlined, Icons.home, 'Home'),
    _Dest('/calendar', Icons.calendar_month_outlined, Icons.calendar_month,
        'Calendar'),
    _Dest('/history', Icons.history_outlined, Icons.history, 'History'),
    _Dest('/growth', Icons.trending_up_outlined, Icons.trending_up, 'Growth'),
    _Dest('/settings', Icons.settings_outlined, Icons.settings, 'Settings'),
  ];

  int _indexFor(BuildContext context) {
    final loc = GoRouterState.of(context).matchedLocation;
    final i = _destinations.indexWhere((d) => loc.startsWith(d.path));
    return i < 0 ? 0 : i;
  }

  void _onTap(BuildContext context, int i) {
    // Reverse the transition when the tapped tab sits left of the current one.
    tabNavReverse.value = i < _indexFor(context);
    context.go(_destinations[i].path);
  }

  @override
  Widget build(BuildContext context) {
    // Watch so this rebuilds once settings arrive.
    ref.watch(appMetaProvider);
    _maybeShowWhatsNew();

    final index = _indexFor(context);
    final wide = MediaQuery.sizeOf(context).width >= 600;

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: index,
              onDestinationSelected: (i) => _onTap(context, i),
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final d in _destinations)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: Text(d.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: widget.child),
          ],
        ),
      );
    }

    return Scaffold(
      body: widget.child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => _onTap(context, i),
        destinations: [
          for (final d in _destinations)
            NavigationDestination(
              icon: Icon(d.icon),
              selectedIcon: Icon(d.selectedIcon),
              label: d.label,
            ),
        ],
      ),
    );
  }
}

class _Dest {
  const _Dest(this.path, this.icon, this.selectedIcon, this.label);
  final String path;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}
